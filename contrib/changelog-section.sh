#!/usr/bin/env bash
#
# Prints the body of a changelog section, without its heading and without
# leading or trailing blank lines.
#
# Usage: contrib/changelog-section.sh <version|Unreleased> [changelog]
#
# Exits non-zero if the section does not exist.
set -euo pipefail

version="${1:?usage: $0 <version|Unreleased> [changelog]}"
changelog="${2:-$(dirname "$0")/../changelog.md}"

awk -v heading="## [${version}]" '
  # a section ends at the next heading or at the link reference definitions
  found && (index($0, "## [") == 1 || /^\[[^]]+\]: /) { exit }
  found { lines[++n] = $0; next }
  index($0, heading) == 1 { found = 1 }
  END {
    if (!found) exit 1
    first = 1; while (first <= n && lines[first] ~ /^[[:space:]]*$/) first++
    last = n; while (last >= first && lines[last] ~ /^[[:space:]]*$/) last--
    for (i = first; i <= last; i++) print lines[i]
  }
' "${changelog}"
