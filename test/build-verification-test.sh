#!/usr/bin/env bash
#
# Verifies that the Dockerfile refuses to build from an Electrum release that
# does not match the expected SHA-512 checksum or is not signed by one of the
# keys in contrib/pubkeys/.
#
# Only the `base` stage (download + verification) is built.
#
# Usage: test/build-verification-test.sh <electrum-version> <electrum-checksum-sha512>
#
# Requires: docker (with BuildKit), gpg
set -euo pipefail

usage="usage: $0 <electrum-version> <electrum-checksum-sha512>"
version="${1:?$usage}"
checksum="${2:?$usage}"

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

fail() {
  echo "not ok - $*" >&2
  exit 1
}
pass() {
  echo "ok - $*"
}

build_base() {
  # usage: build_base <context> <checksum> <gpg-verify>; output in ${work_dir}/build.log
  # `type=cacheonly` runs the build without exporting an image, so no untagged
  # images are left behind.
  docker build --no-cache --progress=plain --target base --output type=cacheonly \
    --file "${project_dir}/Dockerfile" \
    --build-arg ELECTRUM_VERSION="${version}" \
    --build-arg ELECTRUM_CHECKSUM_SHA512="$2" \
    --build-arg ELECTRUM_GPG_VERIFY="$3" \
    "$1" > "${work_dir}/build.log" 2>&1
}

# Match the echoed success messages in the build output only, not the RUN
# instruction (which contains the same text) that BuildKit prints beforehand.
checksum_ok='^#[0-9]+ [0-9.]+ \*+ SHA 512 Checksum OK'
signature_ok='^#[0-9]+ [0-9.]+ \*+ GPG Signature OK'

# --- positive control: correct checksum and trusted keys ---------------------
# Makes sure the negative cases below fail for the right reason (and not e.g.
# because the release could not be downloaded).
build_base "${project_dir}" "${checksum}" true \
  || { cat "${work_dir}/build.log" >&2; fail "build with valid checksum and signature failed"; }
grep --quiet --extended-regexp "${checksum_ok}" "${work_dir}/build.log" || fail "checksum was not verified"
grep --quiet --extended-regexp "${signature_ok}" "${work_dir}/build.log" || fail "signature was not verified"
pass "build succeeds with valid checksum and signature"

# --- wrong checksum ----------------------------------------------------------
wrong_checksum="$(printf '0%.0s' $(seq 1 128))"
if build_base "${project_dir}" "${wrong_checksum}" false; then
  fail "build must fail for a wrong checksum"
fi
grep --quiet --extended-regexp "${checksum_ok}" "${work_dir}/build.log" && fail "wrong checksum was reported as OK"
grep --quiet "Electrum-${version}.tar.gz.*saved" "${work_dir}/build.log" \
  || { cat "${work_dir}/build.log" >&2; fail "release was not downloaded, test is inconclusive"; }
pass "build fails for a wrong checksum"

# --- untrusted signing keys --------------------------------------------------
# Build context whose contrib/pubkeys/ only contains a freshly generated key
# that has never signed an Electrum release.
context="${work_dir}/context"
mkdir -p "${context}/contrib/pubkeys"
export GNUPGHOME="${work_dir}/gnupg"
mkdir -m 700 "${GNUPGHOME}"
gpg --batch --quiet --passphrase '' \
  --quick-generate-key "Untrusted Test Key <untrusted@example.invalid>" ed25519 sign never
gpg --batch --armor --export > "${context}/contrib/pubkeys/untrusted.asc"

if build_base "${context}" "${checksum}" true; then
  fail "build must fail for a release that is not signed by a trusted key"
fi
grep --quiet --extended-regexp "${checksum_ok}" "${work_dir}/build.log" \
  || { cat "${work_dir}/build.log" >&2; fail "build failed before signature verification, test is inconclusive"; }
grep --quiet --extended-regexp "${signature_ok}" "${work_dir}/build.log" && fail "untrusted signature was reported as OK"
grep --quiet "gpg: Can't check signature: No public key" "${work_dir}/build.log" \
  || { cat "${work_dir}/build.log" >&2; fail "build did not fail because of the signature, test is inconclusive"; }
pass "build fails for a release not signed by a trusted key"

echo "All build verification tests passed."
