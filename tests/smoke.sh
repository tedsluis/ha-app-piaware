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

# in_image <command>: run a shell command in a throw-away container
in_image() {
    "${ENGINE}" run --rm --platform "linux/${ARCH}" --entrypoint /bin/bash "${IMAGE}" -c "$1" 2>&1
}

logged() {
    local log
    log="$("${ENGINE}" logs "${NAME}" 2>&1)"
    [[ "${log}" == *"$1"* ]]
}

wait_for_log() {
    for _ in $(seq 1 "$2"); do
        if logged "$1"; then
            return 0
        fi
        sleep 1
    done
    fail "no log line containing '$1' within $2 seconds"
}

echo "==> architecture"
case "${ARCH}" in
    amd64) want=x86_64 ;;
    arm64) want=aarch64 ;;
    *) echo "usage: $0 <image> <amd64|arm64>" >&2; exit 2 ;;
esac
got="$(in_image 'uname -m')"
[[ "${got}" == "${want}" ]] || fail "uname -m is ${got}, expected ${want}"

echo "==> dump1090-fa --version"
out="$(in_image 'dump1090-fa --version')"
[[ "${out}" == *"dump1090-fa "* && "${out}" == *"ENABLE_RTLSDR"* ]] \
    || fail "unexpected output: ${out}"
grep -o 'dump1090-fa [0-9.]*' <<<"${out}" | head -n 1

echo "==> piaware -v"
out="$(in_image 'piaware -v')"
[[ "${out}" =~ ^[0-9]+\.[0-9]+ ]] || fail "unexpected output: ${out}"
echo "piaware ${out}"

echo "==> fa-mlat-client and faup1090 start"
in_image '/usr/lib/piaware/helpers/fa-mlat-client --help >/dev/null && /usr/lib/piaware/helpers/faup1090 --help >/dev/null' \
    || fail "a piaware helper does not start"

echo "==> rtl_test (no stick expected)"
out="$(in_image 'timeout 10 rtl_test -t || true')"
[[ "${out}" == *"No supported devices found"* ]] || fail "unexpected output: ${out}"

echo "==> librtlsdr detaches the kernel driver"
in_image 'grep -q libusb_detach_kernel_driver /usr/lib/*/librtlsdr.so.*' \
    || fail "librtlsdr was built without DETACH_KERNEL_DRIVER"

echo "==> no init scripts that piaware could call"
out="$(in_image 'ls /etc/init.d/ | grep -E "^(dump1090|skyaware978|piaware)" || true')"
[[ -z "${out}" ]] || fail "found init scripts: ${out}"

echo "==> piaware updates are off by default"
out="$(in_image 'piaware-config -showall 2>&1 | grep -E "^#?allow-(auto|manual)-updates" || true')"
[[ "$(grep -c ' no ' <<<"${out}")" == "2" ]] || fail "unexpected: ${out}"

echo "==> start with an external receiver that does not exist"
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "external", "external_host": "192.0.2.1", "external_port": 30005,
 "gain": "autogain", "ppm": 0, "log_level": "info"}
JSON
"${ENGINE}" run -d --name "${NAME}" --platform "linux/${ARCH}" \
    --tmpfs /tmp -v "${DATA}:/data:z" "${IMAGE}" >/dev/null
wait_for_log "Starting dump1090-fa without a receiver" 60
wait_for_log "No Beast data from 192.0.2.1:30005" 60
sleep 5
[[ "$("${ENGINE}" inspect -f '{{.State.Running}}' "${NAME}")" == "true" ]] \
    || fail "the container is not running"

echo "==> aircraft.json is written and the health check passes"
"${ENGINE}" exec "${NAME}" /usr/local/bin/healthcheck || fail "health check failed"
"${ENGINE}" exec "${NAME}" jq -e '.aircraft | type == "array"' /tmp/dump1090-fa/aircraft.json \
    >/dev/null || fail "aircraft.json is not valid"

echo "==> the decoder runs as an unprivileged user and listens on the Beast port"
# Read the uid from /proc: under qemu the process name is that of the emulator
out="$("${ENGINE}" exec "${NAME}" bash -c '
    want="$(id -u dump1090)"
    for dir in /proc/[0-9]*; do
        if tr "\0" " " < "${dir}/cmdline" 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/bin/dump1090-fa "; then
            uid="$(awk "/^Uid:/ {print \$2}" "${dir}/status")"
            [[ "${uid}" == "${want}" ]] && echo ok || echo "uid ${uid}"
            exit 0
        fi
    done
    echo "not found"')"
[[ "${out}" == "ok" ]] || fail "dump1090-fa does not run as user dump1090: ${out}"
"${ENGINE}" exec "${NAME}" bash -c 'exec 3<>/dev/tcp/127.0.0.1/30005' \
    || fail "nothing listens on port 30005"

echo "==> stop"
"${ENGINE}" stop -t 15 "${NAME}" >/dev/null
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${NAME}")"
[[ "${code}" == "0" ]] || fail "exit code ${code} after stop"

echo "==> an invalid receiver_type stops the container with an error"
"${ENGINE}" rm -f "${NAME}" >/dev/null
echo '{"receiver_type": "nonsense"}' > "${DATA}/options.json"
"${ENGINE}" run -d --name "${NAME}" --platform "linux/${ARCH}" \
    --tmpfs /tmp -v "${DATA}:/data:z" "${IMAGE}" >/dev/null
wait_for_log "Unknown receiver_type 'nonsense'" 60
for _ in $(seq 1 30); do
    [[ "$("${ENGINE}" inspect -f '{{.State.Running}}' "${NAME}")" == "false" ]] && break
    sleep 1
done
[[ "$("${ENGINE}" inspect -f '{{.State.Running}}' "${NAME}")" == "false" ]] \
    || fail "the container keeps running with an invalid receiver_type"

echo "smoke test passed (${ARCH})"
