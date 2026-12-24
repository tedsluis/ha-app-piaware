#!/usr/bin/env bash
# shellcheck shell=bash
# Shared helpers for the tests. Source this file; it expects IMAGE and ARCH.
# shellcheck disable=SC2034  # the variables are used by the scripts that source this file

ENGINE="${CONTAINER_ENGINE:-podman}"
RUN_ID="pa$$"
NETWORK="${RUN_ID}-net"
APP="${RUN_ID}-app"
MOCK="${RUN_ID}-supervisor"
APP_IP=172.30.32.10
MOCK_IP=172.30.32.3
INGRESS_IP=172.30.32.2
WORK="$(mktemp -d)"
DATA="${WORK}/data"
MOCK_DIR="${WORK}/mock"

# Fictitious values, used to prove that they never show up in the log
TEST_FEEDER_ID="0a1b2c3d-1111-4222-8333-444455556666"
OTHER_FEEDER_ID="9f8e7d6c-aaaa-4bbb-8ccc-ddddeeeeffff"
TEST_LAT="12.3456"
TEST_LON="-65.4321"

# Extra arguments for the engine in start_app, for example a mount
EXTRA_RUN_ARGS=()

cleanup() {
    "${ENGINE}" rm -f "${APP}" "${MOCK}" >/dev/null 2>&1 || true
    "${ENGINE}" network rm -f "${NETWORK}" >/dev/null 2>&1 || true
    # Files in /data belong to users of the container
    "${ENGINE}" unshare rm -rf "${WORK}" 2>/dev/null || rm -rf "${WORK}"
}
trap cleanup EXIT

fail() {
    echo "FAILED: $*" >&2
    "${ENGINE}" logs "${APP}" 2>&1 | tail -n 40 >&2 || true
    exit 1
}

step() {
    echo "==> $*"
}

# in_image <command>: run a shell command in a throw-away container
in_image() {
    "${ENGINE}" run --rm --platform "linux/${ARCH}" --entrypoint /bin/bash "${IMAGE}" -c "$1" 2>&1
}

app_log() {
    "${ENGINE}" logs "${APP}" 2>&1
}

logged() {
    local log
    log="$(app_log)"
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

app_running() {
    [[ "$("${ENGINE}" inspect -f '{{.State.Running}}' "${APP}" 2>/dev/null)" == "true" ]]
}

app_exec() {
    "${ENGINE}" exec "${APP}" "$@"
}

# A network like the one of the Supervisor: same subnet, no internet. Without
# internet piaware cannot log in, so a test never creates a feeder at FlightAware.
start_network() {
    mkdir -p "${DATA}" "${MOCK_DIR}"
    "${ENGINE}" network create --internal --subnet 172.30.32.0/23 "${NETWORK}" >/dev/null
}

# A stand-in for the Supervisor that answers every request with a Core config
start_mock_supervisor() {
    cat > "${MOCK_DIR}/respond.sh" <<MOCK
#!/bin/bash
while IFS= read -r line; do
    line="\${line%\$'\\r'}"
    [[ -z "\${line}" ]] && break
    echo "\${line}" >> /mock/requests.log
done
body='{"latitude": ${TEST_LAT}, "longitude": ${TEST_LON}, "elevation": 7, "version": "2026.12.3"}'
printf 'HTTP/1.1 200 OK\\r\\nContent-Type: application/json\\r\\nContent-Length: %s\\r\\nConnection: close\\r\\n\\r\\n%s' "\${#body}" "\${body}"
MOCK
    chmod 755 "${MOCK_DIR}/respond.sh"
    "${ENGINE}" run -d --name "${MOCK}" --platform "linux/${ARCH}" \
        --network "${NETWORK}:ip=${MOCK_IP},alias=supervisor" \
        -v "${MOCK_DIR}:/mock:z" --entrypoint socat "${IMAGE}" \
        TCP-LISTEN:80,fork,reuseaddr EXEC:/mock/respond.sh >/dev/null
}

# start_app: start the app container with the current ${DATA}/options.json
# The app must work without the capabilities the Supervisor plans to drop.
start_app() {
    "${ENGINE}" rm -f "${APP}" >/dev/null 2>&1 || true
    "${ENGINE}" run -d --name "${APP}" --platform "linux/${ARCH}" \
        --network "${NETWORK}:ip=${APP_IP}" \
        -e SUPERVISOR_TOKEN=test-token \
        --cap-drop AUDIT_WRITE --cap-drop MKNOD --cap-drop NET_RAW --cap-drop SETFCAP \
        --tmpfs /tmp -v "${DATA}:/data:z" "${EXTRA_RUN_ARGS[@]}" "${IMAGE}" >/dev/null
}

# http_code <from-ip> <url> [curl options]: status code seen by a client on the network
http_code() {
    local ip="$1" url="$2"
    shift 2
    "${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${ip}" \
        --entrypoint curl "${IMAGE}" -s -o /dev/null -m 10 -w '%{http_code}' "$@" "${url}" || true
}

# http_body <from-ip> <url>
http_body() {
    "${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=$1" \
        --entrypoint curl "${IMAGE}" -s -m 10 "$2" || true
}

# process_user <pattern>: user name of the first process whose command line matches.
# Reads /proc, because under qemu the process name is that of the emulator.
process_user() {
    app_exec bash -c '
        for dir in /proc/[0-9]*; do
            if tr "\0" " " < "${dir}/cmdline" 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?$1"; then
                uid="$(awk "/^Uid:/ {print \$2}" "${dir}/status")"
                getent passwd "${uid}" | cut -d: -f1
                exit 0
            fi
        done
        echo "not found"' _ "$1"
}

# no_secrets_in_log: the log must not contain a full feeder ID or the position
no_secrets_in_log() {
    local log
    log="$(app_log)"
    for secret in "${TEST_FEEDER_ID}" "${OTHER_FEEDER_ID}" "${TEST_LAT}" "${TEST_LON#-}" "12.34" "65.43"; do
        if [[ "${log}" == *"${secret}"* ]]; then
            fail "the log contains '${secret}'"
        fi
    done
    if grep -Eq '[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}' <<<"${log}"; then
        fail "the log contains a full UUID"
    fi
}
