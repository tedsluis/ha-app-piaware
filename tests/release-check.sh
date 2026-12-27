#!/usr/bin/env bash
# May this commit become main? Home Assistant offers the version in
# piaware/config.yaml on main to every installation, so:
#   - the version is the same as on main: nothing is released, fine;
#   - the version changed: the tag v<version> must point to this commit, and
#     the multi-arch image of that version must exist for both architectures.
# Usage: tests/release-check.sh <base commit> <head commit> <repository url>
# Needs git, skopeo and network access to GitHub and the registry.
set -euo pipefail

cd "$(dirname "$0")/.."

BASE="$1"
HEAD="$2"
REMOTE="$3"

version_at() {
    git show "$1:piaware/config.yaml" | sed -n 's/^version: *"\(.*\)"/\1/p'
}

git cat-file -e "${BASE}^{commit}" 2>/dev/null || git fetch --quiet --depth 1 "${REMOTE}" "${BASE}"
git cat-file -e "${HEAD}^{commit}" 2>/dev/null || git fetch --quiet --depth 1 "${REMOTE}" "${HEAD}"
old="$(version_at "${BASE}")"
new="$(version_at "${HEAD}")"
image="$(git show "${HEAD}:piaware/config.yaml" | sed -n 's/^image: *//p' | tr -d '"')"
[[ -n "${new}" && -n "${image}" ]] || { echo "release-check: no version or image in config.yaml" >&2; exit 1; }

if [[ "${old}" == "${new}" ]]; then
    echo "release-check: the version stays ${new}; nothing is released"
    exit 0
fi
echo "release-check: the version goes from ${old} to ${new}"

# The tag, and for an annotated tag the commit it points to
refs="$(git ls-remote "${REMOTE}" "refs/tags/v${new}" "refs/tags/v${new}^{}")"
tagged="$(awk 'END { print $1 }' <<<"${refs}")"
if [[ -z "${tagged}" ]]; then
    echo "release-check: there is no tag v${new} yet. Push it on ${HEAD:0:7}, wait for the workflow Build, then run this check again." >&2
    exit 1
fi
if [[ "${tagged}" != "${HEAD}" ]]; then
    echo "release-check: tag v${new} is on ${tagged:0:7}, but this pull request ends at ${HEAD:0:7}. The image was not built from this commit; a tag is never moved, so use the next version." >&2
    exit 1
fi

for arch in amd64 arm64; do
    if ! digest="$(skopeo inspect --override-arch "${arch}" --format '{{.Digest}}' "docker://${image}:${new}" 2>/dev/null)"; then
        echo "release-check: ${image}:${new} does not exist for ${arch} yet. Wait for the workflow Build of tag v${new}, then run this check again." >&2
        exit 1
    fi
    echo "release-check: ${image}:${new} ${arch} ${digest}"
done
echo "release-check: version ${new} can go to main"
