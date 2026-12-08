#!/usr/bin/env bash
#
# Smoke tests for a built electrum-daemon image.
#
# Usage: test/smoke-test.sh <image> <expected-electrum-version>
#
# For every supported network this verifies that the entrypoint's dry run
# succeeds, the daemon starts and reports the right network, ELECTRUM_* /
# ELECTRUM_CONFIG_* env vars end up in the electrum config, the JSON-RPC
# interface enforces authentication, and the container shuts down gracefully.
#
# The daemon is pointed at an unreachable server (127.0.0.1:1) so the tests
# never talk to real Electrum servers.
#
# Environment:
#   NETWORKS         space separated list of networks to test
#   STARTUP_TIMEOUT  seconds to wait for the daemon to answer (default: 90)
#   DOCKER_PLATFORM  platform to run the image with, e.g. linux/arm64
set -euo pipefail

usage="usage: $0 <image> <expected-electrum-version>"
image="${1:?$usage}"
expected_version="${2:?$usage}"
networks="${NETWORKS:-mainnet testnet testnet4 regtest simnet signet}"
startup_timeout="${STARTUP_TIMEOUT:-90}"

name_prefix="electrum-smoke-test-$$"
rpc_user="smoke"
# contains a space and a glob character to cover quoting in the entrypoint
rpc_password="smoke secret*"
rpc_port="7000"
config_server="127.0.0.1:1:s"
# contains whitespace and a glob character to cover quoting in the entrypoint
config_node_alias="smoke  test node*"
default_password_warning="ELECTRUM_RPCPASSWORD is set to the publicly known default"

run_args=()
if [ -n "${DOCKER_PLATFORM:-}" ]; then
  run_args+=(--platform "${DOCKER_PLATFORM}")
fi

containers=()
cleanup() {
  for c in ${containers[@]+"${containers[@]}"}; do
    docker rm --force "${c}" > /dev/null 2>&1 || :
  done
}
trap cleanup EXIT

fail() {
  echo "not ok - $*" >&2
  exit 1
}
pass() {
  echo "ok - $*"
}

dump_logs() {
  echo "--- logs of container $1 ---" >&2
  docker logs --tail 30 "$1" >&2 2>&1 || :
}

docker_run() {
  docker run ${run_args[@]+"${run_args[@]}"} "$@"
}

rpc_request() {
  # usage: rpc_request <url> [curl args...]; prints the response body
  local url="$1"; shift
  curl --silent --max-time 10 "$@" \
    --data '{"jsonrpc":"2.0","id":1,"method":"version","params":{}}' "${url}"
}

http_status() {
  # usage: http_status <url> [curl args...]; prints the status, 000 on connection errors
  local url="$1"; shift
  rpc_request "${url}" --output /dev/null --write-out '%{http_code}' "$@" || :
}

# --- installed version ------------------------------------------------------
actual_version="$(docker_run --rm --entrypoint electrum "${image}" version --offline)" \
  || fail "could not determine the installed electrum version"
[ "${actual_version}" = "${expected_version}" ] \
  || fail "electrum version: expected '${expected_version}', got '${actual_version}'"
pass "installed electrum version is ${actual_version}"

# --- entrypoint input validation --------------------------------------------
if docker_run --rm --env ELECTRUM_NETWORK=invalid --env DRY_RUN=true "${image}" > /dev/null 2>&1; then
  fail "entrypoint must fail for an unknown ELECTRUM_NETWORK"
fi
pass "entrypoint fails for an unknown network"

for var in ELECTRUM_RPCUSER ELECTRUM_RPCPASSWORD; do
  if docker_run --rm --env ELECTRUM_NETWORK=regtest --env DRY_RUN=true --env "${var}=" "${image}" > /dev/null 2>&1; then
    fail "entrypoint must fail for an empty ${var}"
  fi
done
pass "entrypoint fails for empty credentials"

output="$(docker_run --rm --env ELECTRUM_NETWORK=regtest --env DRY_RUN=true "${image}" 2>&1)" \
  || fail "dry run with default password exited non-zero"
grep --quiet "${default_password_warning}" <<< "${output}" \
  || fail "entrypoint does not warn about the default password"
output="$(docker_run --rm --env ELECTRUM_NETWORK=regtest --env DRY_RUN=true --env ELECTRUM_RPCPASSWORD=custom "${image}" 2>&1)" \
  || fail "dry run with custom password exited non-zero"
grep --quiet "${default_password_warning}" <<< "${output}" \
  && fail "entrypoint warns about the default password although a custom one is set"
pass "entrypoint warns about the default password only"

for net in ${networks}; do
  # --- dry run --------------------------------------------------------------
  docker_run --rm --env ELECTRUM_NETWORK="${net}" --env DRY_RUN=true "${image}" > /dev/null 2>&1 \
    || fail "[${net}] dry run exited non-zero"
  pass "[${net}] dry run"

  # --- daemon starts --------------------------------------------------------
  name="${name_prefix}-${net}"
  containers+=("${name}")
  # ELECTRUM_CONFIG_PROXY_USER="-" comes first: electrum reads a value of "-"
  # from stdin, which must not swallow the config entries that follow it.
  docker_run --detach --name "${name}" \
    --publish "127.0.0.1::${rpc_port}" \
    --env ELECTRUM_CONFIG_PROXY_USER=- \
    --env ELECTRUM_NETWORK="${net}" \
    --env ELECTRUM_RPCUSER="${rpc_user}" \
    --env ELECTRUM_RPCPASSWORD="${rpc_password}" \
    --env ELECTRUM_RPCPORT="${rpc_port}" \
    --env ELECTRUM_CONFIG_ONESERVER=true \
    --env ELECTRUM_CONFIG_SERVER="${config_server}" \
    --env ELECTRUM_CONFIG_AUTO_CONNECT=false \
    --env ELECTRUM_CONFIG_LIGHTNING_NODE_ALIAS="${config_node_alias}" \
    "${image}" > /dev/null

  # STARTUP_TIMEOUT is a deadline: each probe is bounded by the remaining time,
  # as electrum waits up to 60s for a daemon that accepts but does not answer
  info=""
  deadline=$((SECONDS + startup_timeout))
  while [ "${SECONDS}" -lt "${deadline}" ]; do
    remaining=$((deadline - SECONDS))
    if info="$(docker exec "${name}" timeout "${remaining}" electrum "--${net}" getinfo 2> /dev/null)"; then
      break
    fi
    info=""
    if [ "$(docker inspect --format '{{.State.Running}}' "${name}")" != "true" ]; then
      dump_logs "${name}"
      fail "[${net}] container exited before the daemon became ready"
    fi
    sleep 1
  done
  if [ -z "${info}" ]; then
    dump_logs "${name}"
    fail "[${net}] daemon not ready after ${startup_timeout}s"
  fi
  pass "[${net}] daemon is running"

  grep --quiet "\"network\": \"${net}\"" <<< "${info}" \
    || fail "[${net}] getinfo reports wrong network: ${info}"
  pass "[${net}] getinfo reports network '${net}'"

  # --- config from env ------------------------------------------------------
  # includes the defaults set via ENV in the Dockerfile
  for kv in "rpcuser=${rpc_user}" "rpcport=${rpc_port}" "rpchost=0.0.0.0" \
            "server=${config_server}" "oneserver=true" "auto_connect=false" \
            "lightning_node_alias=${config_node_alias}" "proxy_user=" \
            "check_updates=false" "log_to_file=false" "use_exchange_rate=false" \
            "dont_show_testnet_warning=true"; do
    key="${kv%%=*}"
    expected="${kv#*=}"
    actual="$(docker exec "${name}" electrum "--${net}" getconfig "${key}")" \
      || fail "[${net}] could not read config '${key}'"
    [ "${actual}" = "${expected}" ] \
      || fail "[${net}] config '${key}': expected '${expected}', got '${actual}'"
  done
  pass "[${net}] config is applied from environment variables"

  # --- JSON-RPC -------------------------------------------------------------
  rpc_address="$(docker port "${name}" "${rpc_port}" | head -n 1)"
  [ -n "${rpc_address}" ] || fail "[${net}] RPC port ${rpc_port} is not published"
  rpc_url="http://${rpc_address}"

  response="$(rpc_request "${rpc_url}" --fail --user "${rpc_user}:${rpc_password}")" \
    || fail "[${net}] JSON-RPC request with valid credentials failed"
  grep --quiet "\"result\": \"${expected_version}\"" <<< "${response}" \
    || fail "[${net}] unexpected JSON-RPC response: ${response}"
  pass "[${net}] JSON-RPC answers with valid credentials"

  status="$(http_status "${rpc_url}" --user "${rpc_user}:wrong-password")"
  [ "${status}" = "403" ] || fail "[${net}] JSON-RPC with wrong password: expected HTTP 403, got ${status}"
  status="$(http_status "${rpc_url}" --user "wrong-user:${rpc_password}")"
  [ "${status}" = "403" ] || fail "[${net}] JSON-RPC with wrong user: expected HTTP 403, got ${status}"
  status="$(http_status "${rpc_url}")"
  [ "${status}" = "401" ] || fail "[${net}] JSON-RPC without credentials: expected HTTP 401, got ${status}"
  pass "[${net}] JSON-RPC rejects missing and wrong credentials"

  # --- graceful shutdown ----------------------------------------------------
  docker stop -t 30 "${name}" > /dev/null || fail "[${net}] could not stop container"
  exit_code="$(docker inspect --format '{{.State.ExitCode}}' "${name}")"
  if [ "${exit_code}" != "0" ]; then
    dump_logs "${name}"
    fail "[${net}] container exited with code ${exit_code} on SIGTERM"
  fi
  grep --quiet "Successfully stopped electrum." <<< "$(docker logs "${name}" 2>&1)" \
    || { dump_logs "${name}"; fail "[${net}] daemon was not stopped gracefully"; }
  pass "[${net}] graceful shutdown on SIGTERM"

  docker rm "${name}" > /dev/null
done

echo "All smoke tests passed."
