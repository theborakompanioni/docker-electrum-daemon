#!/usr/bin/env bash
#
# Updates ELECTRUM_VERSION and ELECTRUM_CHECKSUM_SHA512 in .env to the latest
# (or the given) Electrum release and adds a changelog entry.
#
# The release is only accepted if its GPG signature verifies against the keys
# in contrib/pubkeys/, the same check the Dockerfile performs.
#
# Usage: contrib/update-electrum.sh [version]
#
# Prints the new version on stdout if .env was updated and nothing if it is
# already up to date or the release files are not published yet.
#
# Requires: git, curl, gpg, sha512sum (or shasum)
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "${project_dir}"

electrum_repo="https://github.com/spesmilo/electrum.git"
download_url="https://download.electrum.org"

fail() {
  echo "error: $*" >&2
  exit 1
}
info() {
  echo "$*" >&2
}

sha512() {
  if command -v sha512sum > /dev/null; then
    sha512sum "$1" | cut -d ' ' -f 1
  else
    shasum -a 512 "$1" | cut -d ' ' -f 1
  fi
}

current="$(sed -n 's/^ELECTRUM_VERSION=//p' .env)"
[ -n "${current}" ] || fail "ELECTRUM_VERSION not found in .env"

if [ $# -gt 0 ]; then
  version="$1"
else
  # latest stable release (tags like 4.8.4, no betas or release candidates)
  version="$(git ls-remote --tags --refs "${electrum_repo}" \
    | sed -n 's|.*refs/tags/\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\)$|\1|p' \
    | sort -V | tail -n 1)"
  [ -n "${version}" ] || fail "could not determine the latest Electrum release"
  newest="$(printf '%s\n%s\n' "${current}" "${version}" | sort -V | tail -n 1)"
  if [ "${newest}" = "${current}" ]; then
    info "Electrum ${current} is up to date (latest release: ${version})."
    exit 0
  fi
fi
if [ "${version}" = "${current}" ]; then
  info "Electrum ${current} is up to date."
  exit 0
fi

# --- download and verify -------------------------------------------------------
work_dir="$(mktemp -d)"
trap 'rm -rf "${work_dir}"' EXIT

tarball="Electrum-${version}.tar.gz"
for file in "${tarball}" "${tarball}.asc"; do
  status="$(curl --silent --show-error --location --output "${work_dir}/${file}" \
    --write-out '%{http_code}' "${download_url}/${version}/${file}")" \
    || fail "could not download ${file}"
  case "${status}" in
    200) ;;
    404)
      # tags are usually pushed before the release files are uploaded
      info "Electrum ${version} is tagged, but ${file} is not published yet."
      exit 0
      ;;
    *) fail "could not download ${file}: HTTP ${status}" ;;
  esac
done

export GNUPGHOME="${work_dir}/gnupg"
mkdir -m 700 "${GNUPGHOME}"
for key in contrib/pubkeys/*.asc; do
  gpg --batch --quiet --import "${key}" 2> /dev/null || info "warning: could not import ${key}"
done
gpg --batch --verify "${work_dir}/${tarball}.asc" "${work_dir}/${tarball}" 2> "${work_dir}/gpg.log" \
  || { cat "${work_dir}/gpg.log" >&2; fail "GPG signature of ${tarball} could not be verified"; }
grep 'Good signature from' "${work_dir}/gpg.log" >&2 || :

checksum="$(sha512 "${work_dir}/${tarball}")"

# --- update files --------------------------------------------------------------
sed -e "s/^ELECTRUM_VERSION=.*/ELECTRUM_VERSION=${version}/" \
    -e "s/^ELECTRUM_CHECKSUM_SHA512=.*/ELECTRUM_CHECKSUM_SHA512=${checksum}/" \
    .env > "${work_dir}/env"
cat "${work_dir}/env" > .env

# Replace an existing "Update electrum" entry in the [Unreleased] section, or
# add one at the top of its "### Changed" list (created if missing).
entry="- Update electrum to v${version}"
awk -v entry="${entry}" '
  /^## \[/ { in_unreleased = ($0 == "## [Unreleased]") }
  in_unreleased && /^- Update electrum to v/ {
    if (!done) { lines[++n] = entry; unreleased[n] = 1 }
    done = 1; next
  }
  { lines[++n] = $0; unreleased[n] = in_unreleased }
  END {
    if (!done) {
      for (i = 1; i <= n; i++) if (unreleased[i] && lines[i] == "### Changed") { changed = i; break }
      if (!changed) for (i = 1; i <= n; i++) if (lines[i] == "## [Unreleased]") { header = i; break }
      if (!changed && !header) exit 1
    }
    for (i = 1; i <= n; i++) {
      print lines[i]
      if (done) continue
      if (i == changed) print entry
      if (i == header) { print ""; print "### Changed"; print entry }
    }
  }
' changelog.md > "${work_dir}/changelog.md" || fail "could not find the [Unreleased] section in changelog.md"
cat "${work_dir}/changelog.md" > changelog.md

info "Updated Electrum ${current} -> ${version} (sha512 ${checksum})."
echo "${version}"
