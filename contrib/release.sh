#!/usr/bin/env bash
#
# Prepares a release: creates the branch `release/v<version>` from master and
# commits the [Unreleased] changelog entries moved into a new version section
# as `chore(release): v<version>`. Nothing is pushed.
#
# Once the release pull request is merged, the release is published by pushing
# a signed tag of the merged commit: the publish workflow then tests and
# publishes the image and creates the GitHub release.
#
# Usage: contrib/release.sh [--dry-run] [version]
#
#   version    defaults to ELECTRUM_VERSION from .env; use e.g. 4.8.4.1 for a
#              release that only changes the image
#   --dry-run  only print the changelog changes and release notes
set -euo pipefail

project_dir="$(cd "$(dirname "$0")/.." && pwd)"
cd "${project_dir}"

dry_run=false
if [ "${1:-}" = "--dry-run" ]; then
  dry_run=true
  shift
fi

base_branch="master"
remote="origin"
repo_url="https://github.com/theborakompanioni/docker-electrum-daemon"
changelog="changelog.md"

fail() {
  echo "error: $*" >&2
  exit 1
}

version="${1:-$(sed -n 's/^ELECTRUM_VERSION=//p' .env)}"
[ -n "${version}" ] || fail "no version given and ELECTRUM_VERSION not found in .env"
release_branch="release/v${version}"
release_date="$(date +%Y-%m-%d)"

# --- preconditions -----------------------------------------------------------
# a dry run only previews the changelog, so it works on any branch and tree
if [ "${dry_run}" != "true" ]; then
  [ -z "$(git status --porcelain)" ] || fail "working tree is not clean"
  branch="$(git rev-parse --abbrev-ref HEAD)"
  [ "${branch}" = "${base_branch}" ] || fail "releases are prepared from '${base_branch}', not '${branch}'"
  git fetch --quiet "${remote}" "${base_branch}" --tags
  [ "$(git rev-parse HEAD)" = "$(git rev-parse "${remote}/${base_branch}")" ] \
    || fail "'${base_branch}' is not in sync with '${remote}/${base_branch}'"
fi
if git rev-parse --quiet --verify "refs/tags/${version}" > /dev/null; then
  fail "tag '${version}' already exists"
fi
if git rev-parse --quiet --verify "refs/heads/${release_branch}" > /dev/null; then
  fail "branch '${release_branch}' already exists"
fi
if grep --quiet --fixed-strings "## [${version}]" "${changelog}"; then
  fail "${changelog} already has a section for version '${version}'"
fi

unreleased="$(contrib/changelog-section.sh Unreleased "${changelog}")" \
  || fail "${changelog} has no [Unreleased] section"
[ -n "${unreleased}" ] || fail "nothing to release: the [Unreleased] section of ${changelog} is empty"

previous_version="$(sed -n 's/^## \[\([^]]*\)\] - .*/\1/p' "${changelog}" | head -n 1)"
[ -n "${previous_version}" ] || fail "could not determine the previous version from ${changelog}"

# --- changelog ---------------------------------------------------------------
new_changelog="$(mktemp)"
trap 'rm -f "${new_changelog}"' EXIT

awk -v version="${version}" -v date="${release_date}" -v previous="${previous_version}" -v url="${repo_url}" '
  $0 == "## [Unreleased]" {
    print; print ""; print "## [" version "] - " date
    heading_done = 1; skip_blank = 1; next
  }
  skip_blank { skip_blank = 0; if ($0 ~ /^[[:space:]]*$/) next }
  /^\[Unreleased\]: / {
    print "[Unreleased]: " url "/compare/" version "...HEAD"
    print "[" version "]: " url "/compare/" previous "..." version
    links_done = 1; next
  }
  { print }
  END { if (!heading_done || !links_done) exit 1 }
' "${changelog}" > "${new_changelog}" \
  || fail "could not update ${changelog}: [Unreleased] heading or link not found"

if [ "${dry_run}" = "true" ]; then
  echo "Release ${version} (previous: ${previous_version}, date: ${release_date})"
  echo
  echo "--- changes to ${changelog} ---"
  diff -u "${changelog}" "${new_changelog}" || :
  echo
  echo "--- release notes ---"
  contrib/changelog-section.sh "${version}" "${new_changelog}"
  echo
  echo "Dry run: nothing was changed."
  exit 0
fi

# --- branch and commit ---------------------------------------------------------
git switch --quiet --create "${release_branch}"
cat "${new_changelog}" > "${changelog}"
if ! contrib/verify-release.sh "${version}" > /dev/null; then
  git checkout --quiet -- "${changelog}"
  git switch --quiet "${base_branch}"
  git branch --quiet --delete "${release_branch}"
  fail "release verification failed, nothing was changed"
fi
git commit --quiet --message "chore(release): v${version}" -- "${changelog}"

cat << EOF
Created branch ${release_branch} with the release commit:

$(git log -1 --format='  %h %s')

Review it, then push it and open the release pull request:

  git push --set-upstream ${remote} ${release_branch}
  ${repo_url}/compare/${base_branch}...${release_branch}?expand=1

Once the pull request is merged, publish the release with a signed tag:

  git switch ${base_branch} && git pull --ff-only ${remote} ${base_branch}
  git tag --sign ${version} --message v${version}
  git push ${remote} ${version}
EOF
