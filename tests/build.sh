#!/usr/bin/env bash
# Build the image for one architecture and run all tests.
# Usage: tests/build.sh [amd64|arm64]
# TESTS_OFFLINE=1 skips the check for package updates, the only step that
# needs the internet after the build.
set -euo pipefail

cd "$(dirname "$0")/.."

ENGINE="${CONTAINER_ENGINE:-podman}"
ARCH="${1:-amd64}"
case "${ARCH}" in
    amd64) BUILD_ARCH=amd64 ;;
    arm64) BUILD_ARCH=aarch64 ;;
    *) echo "usage: $0 [amd64|arm64]" >&2; exit 2 ;;
esac
VERSION="$(sed -n 's/^version: *"\(.*\)"/\1/p' piaware/config.yaml)"
IMAGE="localhost/piaware:${VERSION}-${ARCH}"

echo "==> build ${IMAGE}"
# The same build arguments and labels the Supervisor passes for a local build
"${ENGINE}" build --format docker --platform "linux/${ARCH}" \
    --build-arg "BUILD_ARCH=${BUILD_ARCH}" --build-arg "BUILD_VERSION=${VERSION}" \
    --build-arg "APT_DAY=$(date -u +%F)" \
    --label "io.hass.version=${VERSION}" --label "io.hass.arch=${BUILD_ARCH}" \
    --label "io.hass.type=app" \
    -t "${IMAGE}" piaware

tests/options.sh "${IMAGE}" "${ARCH}"
tests/smoke.sh "${IMAGE}" "${ARCH}"
tests/persistence.sh "${IMAGE}" "${ARCH}"
tests/services.sh "${IMAGE}" "${ARCH}"
tests/combined.sh "${IMAGE}" "${ARCH}"
tests/graphs.sh "${IMAGE}" "${ARCH}"
tests/receivers.sh "${IMAGE}" "${ARCH}"
# Last, and the only step that needs the internet: no package update is waiting
if [[ -z "${TESTS_OFFLINE:-}" ]]; then
    echo "==> package updates"
    tests/updates.sh "${IMAGE}" "${ARCH}"
fi
