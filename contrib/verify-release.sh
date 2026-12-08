#!/usr/bin/env bash
#
# Verifies that a version can be released from the current tree:
#  - the version is the Electrum version from .env, optionally followed by a
#    fourth number for image-only releases (e.g. 4.8.4 or 4.8.4.1)
#  - changelog.md has a non-empty section for the version
#
# Usage: contrib/verify-release.sh <version>
set -euo pipefail

version="${1:?usage: $0 <version>}"
project_dir="$(cd "$(dirname "$0")/.." && pwd)"

fail() {
  echo "error: $*" >&2
  exit 1
}

electrum_version="$(sed -n 's/^ELECTRUM_VERSION=//p' "${project_dir}/.env")"
[ -n "${electrum_version}" ] || fail "ELECTRUM_VERSION not found in .env"

if [ "${version}" != "${electrum_version}" ]; then
  case "${version}" in
    "${electrum_version}".*) suffix="${version#"${electrum_version}".}" ;;
    *) suffix="" ;;
  esac
  case "${suffix}" in
    '' | *[!0-9]*)
      fail "version '${version}' does not match ELECTRUM_VERSION '${electrum_version}'" \
        "(expected '${electrum_version}' or '${electrum_version}.<n>')"
      ;;
  esac
fi

notes="$("${project_dir}/contrib/changelog-section.sh" "${version}" "${project_dir}/changelog.md")" \
  || fail "changelog.md has no section for version '${version}'"
[ -n "${notes}" ] || fail "changelog section for version '${version}' is empty"

echo "Version ${version} is ready to be released."
