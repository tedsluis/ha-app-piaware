#!/usr/bin/env bash
# List the Debian packages in an image, without running it: the list of dpkg
# is copied out of a container that is created but never started.
# Usage: tests/packages.sh <image> <amd64|arm64>      (output: package version)
set -euo pipefail

IMAGE="$1"
ARCH="$2"
ENGINE="${CONTAINER_ENGINE:-podman}"

work="$(mktemp -d)"
container=""
cleanup() {
    [[ -z "${container}" ]] || "${ENGINE}" rm -f "${container}" >/dev/null 2>&1 || true
    rm -rf "${work}"
}
trap cleanup EXIT

"${ENGINE}" pull -q --platform "linux/${ARCH}" "${IMAGE}" >/dev/null
container="$("${ENGINE}" create --platform "linux/${ARCH}" "${IMAGE}")"
"${ENGINE}" cp "${container}:/var/lib/dpkg/status" "${work}/status"
awk '
    /^Package: / { package = $2 }
    /^Status: / { installed = ($0 ~ / installed$/) }
    /^Architecture: / { arch = $2 }
    /^Version: / { version = $2 }
    /^$/ { if (installed) print package ":" arch, version; installed = 0 }
    END { if (installed) print package ":" arch, version }
' "${work}/status" | sort
