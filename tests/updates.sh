#!/usr/bin/env bash
# Does the image hold packages for which its package sources offer a newer
# version? A release must not; for a published image a weekly workflow asks.
#
# This is the one test that needs the internet: a throw-away container asks the
# package sources of the image (Debian, and on arm64 FlightAware) what they
# offer. Only bash and apt run in it; the app and piaware are never started.
#
# Usage: tests/updates.sh <image> <amd64|arm64>
# Exit 0: up to date. Exit 1: updates are waiting, listed on stdout.
# Exit 2: the sources could not be read.
set -euo pipefail

IMAGE="$1"
ARCH="$2"
ENGINE="${CONTAINER_ENGINE:-podman}"
errors="$(mktemp)"
trap 'rm -f "${errors}"' EXIT

# Fetch the image for this architecture first, so that the progress of a pull
# is not taken for output. An image that was built here has nothing to fetch.
if [[ "${IMAGE}" != localhost/* ]]; then
    "${ENGINE}" pull -q --platform "linux/${ARCH}" "${IMAGE}" >/dev/null
fi

# apt-get -s only simulates; nothing is installed
if ! out="$("${ENGINE}" run --rm --pull never --platform "linux/${ARCH}" --entrypoint /bin/bash "${IMAGE}" -c '
    apt-get update -qq 2>&1 | grep -E "^(E|W|Err):" >&2 && exit 2
    apt-get -s -o Debug::NoLocking=true upgrade | sed -n "s/^Inst //p"' 2>"${errors}")"; then
    echo "updates: the package sources could not be read" >&2
    echo "${out}" >&2
    cat "${errors}" >&2
    exit 2
fi

if [[ -n "${out}" ]]; then
    echo "Packages in ${IMAGE} (${ARCH}) with a newer version in the package sources:"
    echo "${out}"
    exit 1
fi
echo "no package updates waiting (${ARCH})"
