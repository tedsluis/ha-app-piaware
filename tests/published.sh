#!/usr/bin/env bash
# Test an image that was just pushed to the registry, fetched by its digest:
# what is tested is exactly what users get.
#   - the smoke test;
#   - no package with a waiting update (tests/updates.sh);
#   - the layers of this Dockerfile are made in the last day, not taken from a
#     cache.
# Usage: tests/published.sh <image without tag> <version> <amd64|aarch64>
set -euo pipefail

cd "$(dirname "$0")/.."

NAME="$1"
VERSION="$2"
case "$3" in
    amd64) ARCH=amd64 ;;
    aarch64 | arm64) ARCH=arm64 ;;
    *) echo "usage: $0 <image> <version> <amd64|aarch64>" >&2; exit 2 ;;
esac
ENGINE="${CONTAINER_ENGINE:-podman}"
MAX_AGE="${MAX_LAYER_AGE:-86400}"

digest="$(skopeo inspect --override-arch "${ARCH}" --format '{{.Digest}}' "docker://${NAME}:${VERSION}")"
[[ "${digest}" =~ ^sha256:[0-9a-f]{64}$ ]] || { echo "no digest for ${NAME}:${VERSION}" >&2; exit 1; }
IMAGE="${NAME}@${digest}"
echo "==> ${IMAGE}"
"${ENGINE}" pull -q --platform "linux/${ARCH}" "${IMAGE}" >/dev/null

echo "==> the version in the image"
found="$("${ENGINE}" run --rm --network none --platform "linux/${ARCH}" --entrypoint /bin/cat "${IMAGE}" /etc/piaware-app/version)"
[[ "${found}" == "${VERSION}" ]] || { echo "the image says version '${found}', expected ${VERSION}" >&2; exit 1; }

echo "==> the layers are new"
# Every step of this Dockerfile from the package update on; the layers of the
# base image before it are older by nature
now="$(date -u +%s)"
steps=0
seen=0
while IFS=$'\t' read -r created command; do
    if [[ "${command}" == *"packages as of"* ]]; then
        seen=1
    fi
    [[ "${seen}" == 1 ]] || continue
    steps=$((steps + 1))
    age=$((now - $(date -u -d "${created}" +%s)))
    if ((age > MAX_AGE || age < -3600)); then
        echo "a layer is $((age / 3600)) hours old: ${command:0:100}" >&2
        exit 1
    fi
done < <(skopeo inspect --config "docker://${IMAGE}" \
    | jq -r '.history[] | [.created, (.created_by // "")] | @tsv')
[[ "${seen}" == 1 && "${steps}" -ge 10 ]] || { echo "the package update is not in the history of the image (${steps} steps)" >&2; exit 1; }
echo "    ${steps} steps, none older than $((MAX_AGE / 3600)) hours"

tests/smoke.sh "${IMAGE}" "${ARCH}"
tests/updates.sh "${IMAGE}" "${ARCH}"
echo "published image passed (${ARCH})"
