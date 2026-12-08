#!/bin/sh
set -e

# network switch
if [ "${ELECTRUM_NETWORK}" = "mainnet" ]; then
  FLAGS='--mainnet'
elif [ "${ELECTRUM_NETWORK}" = "testnet4" ]; then
  FLAGS='--testnet4'
elif [ "${ELECTRUM_NETWORK}" = "testnet" ]; then
  FLAGS='--testnet'
elif [ "${ELECTRUM_NETWORK}" = "regtest" ]; then
  FLAGS='--regtest'
elif [ "${ELECTRUM_NETWORK}" = "simnet" ]; then
  FLAGS='--simnet'
elif [ "${ELECTRUM_NETWORK}" = "signet" ]; then
  FLAGS='--signet'
fi

trap_sigterm() {
  echo "Stopping electrum..."
  electrum "${FLAGS}" stop
  echo "Successfully stopped electrum."
  exit 0
}

# enable graceful shutdown
trap 'trap_sigterm' HUP INT QUIT TERM

# fail early on empty credentials, otherwise electrum silently falls back to
# a generated username and password and every client is rejected
: "${ELECTRUM_RPCUSER:?ELECTRUM_RPCUSER must not be empty}"
: "${ELECTRUM_RPCPASSWORD:?ELECTRUM_RPCPASSWORD must not be empty}"

if [ "${ELECTRUM_RPCPASSWORD}" = "electrumz" ]; then
  echo "WARNING: ELECTRUM_RPCPASSWORD is set to the publicly known default 'electrumz'." \
    "Set your own password, especially if the RPC port is reachable from other hosts." >&2
fi

# stop daemon if running (removes lingering lockfile for daemon)
electrum "${FLAGS}" stop > /dev/null || :

# setup config
echo "electrum --offline ${FLAGS} setconfig rpcuser ${ELECTRUM_RPCUSER}"
electrum --offline "${FLAGS}" setconfig rpcuser "${ELECTRUM_RPCUSER}"

echo "electrum --offline ${FLAGS} setconfig rpcpassword *****"
electrum --offline "${FLAGS}" setconfig rpcpassword "${ELECTRUM_RPCPASSWORD}"

echo "electrum --offline ${FLAGS} setconfig rpchost 0.0.0.0"
electrum --offline "${FLAGS}" setconfig rpchost 0.0.0.0

echo "electrum --offline ${FLAGS} setconfig rpcport ${ELECTRUM_RPCPORT}"
electrum --offline "${FLAGS}" setconfig rpcport "${ELECTRUM_RPCPORT}"

# read line by line, so that values containing whitespace stay intact
env | grep '^ELECTRUM_CONFIG_' | while IFS= read -r var; do
  var_name=$(echo "${var}" | cut -d= -f1)
  var_value=$(echo "${var}" | cut -d= -f2-)
  stripped_var=$(echo "${var_name}" | sed 's/^ELECTRUM_CONFIG_//')
  lowercase_var=$(echo "${stripped_var}" | tr '[:upper:]' '[:lower:]')
  echo "electrum --offline ${FLAGS} setconfig ${lowercase_var} ${var_value}"
  # stdin is redirected, as electrum reads values of "-", "?" and ":" from it,
  # which would otherwise consume the remaining lines of this loop
  electrum --offline "${FLAGS}" setconfig "${lowercase_var}" "${var_value}" < /dev/null
done

# XXX: check load wallet or create

# run application (not as daemon, as we want the logs)
electrum "${FLAGS}" daemon -v &
ELECTRUM_PID=${!}

if [ "${DRY_RUN}" = "true" ]; then
  :
else
  # wait forever
  while true; do
    tail -f /dev/null & wait ${ELECTRUM_PID}
  done
fi
