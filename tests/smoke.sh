#!/usr/bin/env bash
# Smoke test without hardware. Usage: tests/smoke.sh <image> <amd64|arm64>
set -euo pipefail

ENGINE="${CONTAINER_ENGINE:-podman}"
IMAGE="$1"
ARCH="$2"
NAME="piaware-smoke-$$"
DATA="$(mktemp -d)"

cleanup() {
    "${ENGINE}" rm -f "${NAME}" >/dev/null 2>&1 || true
    rm -rf "${DATA}"
}
trap cleanup EXIT

fail() {
    echo "FAILED: $*" >&2
    "${ENGINE}" logs "${NAME}" 2>&1 | tail -n 40 >&2 || true
    exit 1
}

echo '{"log_level": "info"}' > "${DATA}/options.json"

echo "==> start ${IMAGE}"
"${ENGINE}" run -d --name "${NAME}" --platform "linux/${ARCH}" \
    -v "${DATA}:/data:z" "${IMAGE}" >/dev/null

logged() {
    local log
    log="$("${ENGINE}" logs "${NAME}" 2>&1)"
    [[ "${log}" == *"$1"* ]]
}

echo "==> wait for the service"
for _ in $(seq 1 30); do
    if logged "Hello from the PiAware app skeleton"; then
        break
    fi
    sleep 1
done
logged "Hello from the PiAware app skeleton" \
    || fail "the service did not log its start line"

[[ "$("${ENGINE}" inspect -f '{{.State.Running}}' "${NAME}")" == "true" ]] \
    || fail "the container is not running"

echo "==> architecture"
case "${ARCH}" in
    amd64) want=x86_64 ;;
    arm64) want=aarch64 ;;
esac
got="$("${ENGINE}" exec "${NAME}" uname -m)"
[[ "${got}" == "${want}" ]] || fail "uname -m is ${got}, expected ${want}"

echo "==> stop"
"${ENGINE}" stop -t 10 "${NAME}" >/dev/null
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${NAME}")"
[[ "${code}" == "0" ]] || fail "exit code ${code} after stop"

echo "smoke test passed (${ARCH})"
