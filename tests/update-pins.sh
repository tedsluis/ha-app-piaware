#!/usr/bin/env bash
# Keeps the pinned sources in piaware/Dockerfile consistent.
#
# Renovate updates the version and commit of piaware_builder, piaware, dump1090
# and dump978. This script does the rest:
#   - it reads from piaware_builder which tcllauncher and mlat-client it builds
#     and pins those versions;
#   - it sets every *_COMMIT to the commit behind its tag.
#
# Usage: tests/update-pins.sh            rewrite the Dockerfile
#        tests/update-pins.sh --check    only report; exit 1 when it would change
# Needs git and network access to github.com.
set -euo pipefail

cd "$(dirname "$0")/.."
FILE=piaware/Dockerfile
MODE="${1:-}"

value() { sed -n "s/^ARG $1=//p" "${FILE}" | head -n 1; }

# The commit behind a tag; for an annotated tag the commit it points to
tag_commit() {
    local refs
    refs="$(git ls-remote "https://github.com/$1.git" "refs/tags/v$2" "refs/tags/v$2^{}")"
    [[ -n "${refs}" ]] || { echo "update-pins: $1 has no tag v$2" >&2; exit 1; }
    awk 'END { print $1 }' <<<"${refs}"
}

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
cp "${FILE}" "${work}/Dockerfile"

set_arg() { sed -i "s|^ARG $1=.*|ARG $1=$2|" "${work}/Dockerfile"; }

builder_version="$(value PIAWARE_BUILDER_VERSION)"
builder_commit="$(tag_commit flightaware/piaware_builder "${builder_version}")"
[[ "${builder_commit}" =~ ^[0-9a-f]{40}$ ]] || { echo "update-pins: no commit for piaware_builder v${builder_version}" >&2; exit 1; }
script="$(curl -sSLf "https://raw.githubusercontent.com/flightaware/piaware_builder/${builder_commit}/sensible-build.sh")"
builder_uses() {
    sed -n "s|^shallow_clone https://github.com/[^ ]*/$1\.git v\([^ ]*\) .*|\1|p" <<<"${script}" | head -n 1
}

set_arg PIAWARE_BUILDER_COMMIT "${builder_commit}"
for entry in "PIAWARE flightaware/piaware" "DUMP1090 flightaware/dump1090" "DUMP978 flightaware/dump978" \
    "TCLLAUNCHER flightaware/tcllauncher" "MLAT_CLIENT mutability/mlat-client"; do
    read -r name repository <<<"${entry}"
    version="$(builder_uses "${repository##*/}")"
    [[ -n "${version}" ]] || { echo "update-pins: piaware_builder ${builder_version} names no ${repository}" >&2; exit 1; }
    case "${name}" in
        TCLLAUNCHER | MLAT_CLIENT) ;;
        *)
            # These follow Renovate; piaware_builder has to agree
            if [[ "${version}" != "$(value "${name}_VERSION")" ]]; then
                echo "update-pins: ${name}_VERSION is $(value "${name}_VERSION"), but piaware_builder ${builder_version} builds ${version}" >&2
                exit 1
            fi
            ;;
    esac
    # Not inside "$(...)" of a command: a failed lookup must stop the script
    commit="$(tag_commit "${repository}" "${version}")"
    [[ "${commit}" =~ ^[0-9a-f]{40}$ ]] || { echo "update-pins: no commit for ${repository} v${version}" >&2; exit 1; }
    set_arg "${name}_VERSION" "${version}"
    set_arg "${name}_COMMIT" "${commit}"
done

if cmp -s "${FILE}" "${work}/Dockerfile"; then
    echo "update-pins: ${FILE} is up to date"
elif [[ "${MODE}" == "--check" ]]; then
    diff -u "${FILE}" "${work}/Dockerfile" || true
    echo "update-pins: ${FILE} is out of date; run tests/update-pins.sh" >&2
    exit 1
else
    diff -u "${FILE}" "${work}/Dockerfile" || true
    cp "${work}/Dockerfile" "${FILE}"
    echo "update-pins: ${FILE} updated"
fi
