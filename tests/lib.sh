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
    "${ENGINE}" run --rm --network none --platform "linux/${ARCH}" --entrypoint /bin/bash "${IMAGE}" -c "$1" 2>&1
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
    no_route_out
}

# no_route_out: the app container must not have a way to the internet, so that
# piaware can never log in to FlightAware from a test. A default route (IPv4 or
# IPv6) on anything but the loopback interface fails the test.
#
# The routes must really have been read: a failed read is not "no route". Only
# an app that has already stopped (a test with options it refuses) is let
# through without: a container that does not run sends nothing.
no_route_out() {
    local routes
    # shellcheck disable=SC2016  # expanded inside the container
    if ! routes="$("${ENGINE}" exec "${APP}" /bin/bash -c \
        'cat /proc/net/route && if [[ -e /proc/net/ipv6_route ]]; then cat /proc/net/ipv6_route; fi' 2>/dev/null)"; then
        if ! app_running; then
            return 0
        fi
        "${ENGINE}" rm -f "${APP}" >/dev/null 2>&1 || true
        fail "the routes of the app container could not be read: a test must never be able to reach FlightAware"
    fi
    if [[ "${routes}" != *Iface*Destination* ]]; then
        "${ENGINE}" rm -f "${APP}" >/dev/null 2>&1 || true
        fail "the routes of the app container are not a routing table: ${routes:0:80}"
    fi
    if awk '($2 == "00000000" && $8 == "00000000" && $1 != "lo") \
            || ($1 == "00000000000000000000000000000000" && $2 == "00" && $NF != "lo") { found = 1 }
            END { exit !found }' <<<"${routes}"; then
        "${ENGINE}" rm -f "${APP}" >/dev/null 2>&1 || true
        fail "the app container has a default route: a test must never be able to reach FlightAware"
    fi
}

# stop_app: stop the app the way the Supervisor does (the timeout of config.yaml)
# and require that it takes at most half of that time
readonly STOP_TIMEOUT=30
stop_app() {
    local start="${SECONDS}" took
    "${ENGINE}" stop -t "${STOP_TIMEOUT}" "${APP}" >/dev/null
    took=$((SECONDS - start))
    [[ "${took}" -le $((STOP_TIMEOUT / 2)) ]] || fail "stopping the app took ${took} seconds"
}

# log_count <text>: how many log lines contain the text
log_count() {
    app_log | grep -cF -- "$1" || true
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

# wait_for_component <jq expression> <seconds>: until /components on port 8081
# gives a body for which the expression is true
wait_for_component() {
    local body=""
    for _ in $(seq 1 $(( ($2 + 4) / 5 ))); do
        body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/components")"
        if jq -e "$1" <<<"${body}" >/dev/null 2>&1; then
            return 0
        fi
        sleep 5
    done
    fail "/components does not say '$1' within $2 seconds: ${body}"
}

# json_fields: the names of the fields in the JSON on stdin, two levels deep,
# one per line. Values and the entries of lists do not count.
json_fields() {
    jq -r '[paths | map(select(type == "string")) | select(length > 0 and length <= 2) | join(".")] | unique | .[]'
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

# root_processes: the command lines of processes that run as root and are not
# part of the service manager (s6). Reads /proc, see process_user.
root_processes() {
    app_exec bash -c '
        for dir in /proc/[0-9]*; do
            [[ "${dir}" == "/proc/$$" ]] && continue
            [[ "$(awk "/^Uid:/ {print \$2}" "${dir}/status" 2>/dev/null)" == "0" ]] || continue
            [[ "$(awk "/^PPid:/ {print \$2}" "${dir}/status" 2>/dev/null)" == "$$" ]] && continue
            line="$(tr "\0" " " < "${dir}/cmdline" 2>/dev/null)"
            line="${line#/usr/bin/qemu* }"
            case "${line}" in
                "" | s6-* | /package/admin/* | /command/*) ;;
                *) echo "${line}" ;;
            esac
        done'
}

# listening <tcp|tcp6>: the listening sockets of the app, "<address>:<port>" each
listening() {
    app_exec bash -c 'while read -r _ local _ state _; do
        if [[ "${state}" == "0A" ]]; then echo "${local%:*}:$((16#${local##*:}))"; fi; done < "/proc/net/$1"' _ "$1" \
        | sort -t: -k2 -n | tr '\n' ' '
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

# --- Beast test sources ---------------------------------------------------------
# Well-known DF17 frames with a valid CRC, one aircraft each
FRAME_IDENT="8D4840D6202CC371C32CE0576098"      # 4840d6, call sign
FRAME_POSITION="8D40621D58C382D690C8AC2863A7"   # 40621d, position
FRAME_VELOCITY="8D485020994409940838175B284F"   # 485020, speed and track

# start_beast_source <name> <ip> <port>=<kind>:<frame> ...
# A container that serves Beast frames on each port, like the Beast output of a
# decoder. Kind "adsb" gives an ordinary timestamp, "mlat" the timestamp that
# marks a frame as an MLAT result.
start_beast_source() {
    local name="$1" ip="$2" listeners="" spec
    shift 2
    cat > "${WORK}/beast-serve.sh" <<'SERVE'
#!/bin/bash
# beast-serve.sh <adsb|mlat> <frame hex>: write the frame twice a second
case "$1" in
    mlat) stamp='\xff\x00\x4d\x4c\x41\x54' ;;
    *) stamp='\x00\x00\x00\x00\x00\x01' ;;
esac
frame="$(sed 's/../\\x&/g' <<<"$2")"
while printf "\\x1a3${stamp}\\x80${frame}"; do
    sleep 0.5
done
SERVE
    chmod 755 "${WORK}/beast-serve.sh"
    for spec in "$@"; do
        local port="${spec%%=*}" rest="${spec#*=}"
        listeners+="socat TCP-LISTEN:${port},fork,reuseaddr 'EXEC:/serve.sh ${rest%%:*} ${rest#*:}' & "
    done
    "${ENGINE}" rm -f "${name}" >/dev/null 2>&1 || true
    "${ENGINE}" run -d --name "${name}" --platform "linux/${ARCH}" \
        --network "${NETWORK}:ip=${ip}" --stop-timeout 1 \
        -v "${WORK}/beast-serve.sh:/serve.sh:ro,z" --entrypoint /bin/bash "${IMAGE}" \
        -c "${listeners} wait" >/dev/null
}

# aircraft <url> [max seen]: the sorted hex codes in an aircraft.json, on one
# line; with a second argument only those seen in the last so many seconds
aircraft() {
    http_body 172.30.32.20 "$1" \
        | jq -r --argjson max "${2:-1000}" '[.aircraft[] | select(.seen < $max) | .hex] | sort | join(" ")' 2>/dev/null || true
}

# wait_for_aircraft <url> <expected hex codes> <seconds> [max seen]
wait_for_aircraft() {
    local got=""
    for _ in $(seq 1 "$3"); do
        got="$(aircraft "$1" "${4:-1000}")"
        [[ "${got}" == "$2" ]] && return 0
        sleep 1
    done
    fail "$1 has '${got}', expected '$2'"
}

# --- a stand-in for the web pages of another receiver ---------------------------
# start_web_receiver <name> <ip> <port> [network alias]
# Serves pages ("/", "/graphs1090/", "/skyaware/"), data (data/ under "/" and
# under "/skyaware/", one image of the graphs), "/data/headers.json" (the
# request headers it received), a hostile answer for every name with "evil"
# and an answer without end for every name with "endless"; anything else is a
# 404. Every request line and header is written to
# ${WORK}/web-<name>/requests.log.
start_web_receiver() {
    local name="$1" ip="$2" port="$3" alias="${4:-}" network
    cat > "${WORK}/web-serve.sh" <<'SERVE'
#!/bin/bash
# A receiver with web pages, as a stand-in. It has the layout of two kinds of
# receiver (data under / and under /skyaware/), and under every "evil" name it
# answers with a page that runs a script, whatever was asked for.
export LC_ALL=C
headers=""
IFS= read -r request
request="${request%$'\r'}"
while IFS= read -r line; do
    line="${line%$'\r'}"
    [[ -z "${line}" ]] && break
    headers+="${line}"$'\n'
done
printf '%s\n%s' "${request}" "${headers}" >> /log/requests.log
path="${request#* }"; path="${path%% *}"; path="${path%%\?*}"
code="200 OK"; type="text/html"; extra=""
now="$(date +%s)"
script="<script>document.title='SCRIPT-RAN';try{top.document.title='SCRIPT-RAN'}catch(e){}</script>"
case "${path}" in
    /) body="<html><body>MAP PAGE of the stand-in${script}</body></html>" ;;
    /graphs1090/) body="<html><body>GRAPHS PAGE of the stand-in${script}</body></html>" ;;
    /skyaware/) body="<html><body>SKYAWARE PAGE of the stand-in${script}</body></html>" ;;
    /data/headers.json) type="text/plain"; body="${headers}" ;;
    /data/receiver.json | /skyaware/data/receiver.json)
        type="application/json"
        body='{"version":"stand-in","refresh":1000,"history":0,"lat":12.3,"lon":-65.4}' ;;
    /data/aircraft.json | /skyaware/data/aircraft.json)
        type="application/json"
        text='\u003cimg src=x onerror=\"document.title='"'SCRIPT-RAN'"'\"\u003e'
        body='{"now":'"${now}"',"messages":1234,"aircraft":['
        body+='{"hex":"4840d6","flight":"STANDIN1","alt_baro":30000,"gs":400,"track":90,"lat":12.4,"lon":-65.3,"seen":0.1,"seen_pos":0.1,"messages":50,"rssi":-10},'
        body+='{"hex":"4840d7","flight":"'"${text}"'","r":"'"${text}"'","t":"'"${text}"'","desc":"'"${text}"'","ownOp":"'"${text}"'","squawk":"'"${text}"'","category":"'"${text}"'","alt_baro":31000,"gs":410,"track":180,"lat":12.2,"lon":-65.5,"seen":0.1,"seen_pos":0.1,"messages":50,"rssi":-11},'
        body+='{"hex":"4840d8","flight":"STANDIN3","alt_baro":32000,"gs":420,"track":270,"lat":12.35,"lon":-65.45,"seen":0.1,"seen_pos":0.1,"messages":50,"rssi":-12}]}' ;;
    /graphs1090/graphs/dump1090-localhost-aircraft-24h.png) type="image/png"; body="PNG of the stand-in" ;;
    */evil*)
        # Everything a hostile receiver could add to make the browser do more
        extra=$'Set-Cookie: evil=1; Path=/\r\nService-Worker-Allowed: /\r\nRefresh: 0; url=http://evil.invalid/\r\n'
        extra+=$'Link: </x.js>; rel=preload; as=script\r\nClear-Site-Data: "cookies"\r\nStrict-Transport-Security: max-age=99999\r\n'
        extra+=$'Location: http://evil.invalid/\r\nContent-Disposition: inline; filename=evil.html\r\nAccess-Control-Allow-Origin: *\r\n'
        body="<!DOCTYPE html><html><head><title>before</title></head><body>EVIL${script}</body></html>" ;;
    */endless*)
        printf 'HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n\r\n'
        while head -c 65536 /dev/zero 2>/dev/null; do :; done
        exit 0 ;;
    *) code="404 Not Found"; body="not here" ;;
esac
printf 'HTTP/1.1 %s\r\nContent-Type: %s\r\n%sContent-Length: %s\r\nConnection: close\r\n\r\n' \
    "${code}" "${type}" "${extra}" "${#body}"
[[ "${request}" == HEAD* ]] || printf '%s' "${body}"
SERVE
    chmod 755 "${WORK}/web-serve.sh"
    mkdir -p "${WORK}/web-${name}"
    chmod 777 "${WORK}/web-${name}"
    network="${NETWORK}:ip=${ip}"
    [[ -n "${alias}" ]] && network+=",alias=${alias}"
    "${ENGINE}" rm -f "${name}" >/dev/null 2>&1 || true
    "${ENGINE}" run -d --name "${name}" --platform "linux/${ARCH}" \
        --network "${network}" --stop-timeout 1 \
        -v "${WORK}/web-serve.sh:/serve.sh:ro,z" -v "${WORK}/web-${name}:/log:z" \
        --entrypoint socat "${IMAGE}" \
        "TCP-LISTEN:${port},fork,reuseaddr" EXEC:/serve.sh >/dev/null
}

# loose_processes: the processes that are not root and yet have a capability in
# use or in reach, or may gain privileges; nothing when all is well. The app
# must run: processes that could not be looked at are a failure, not "all well".
loose_processes() {
    local out checked
    out="$(app_exec bash -c '
        checked=0
        for dir in /proc/[0-9]*; do
            [[ "$(awk "/^Uid:/ {print \$2}" "${dir}/status" 2>/dev/null)" =~ ^[1-9] ]] || continue
            checked=$((checked + 1))
            caps="$(awk "/^CapEff:/ {print \$2}" "${dir}/status")$(awk "/^CapBnd:/ {print \$2}" "${dir}/status")"
            if [[ "${caps}" != "00000000000000000000000000000000" \
                || "$(awk "/^NoNewPrivs:/ {print \$2}" "${dir}/status")" != "1" ]]; then
                tr "\0" " " < "${dir}/cmdline" | cut -c1-80
                echo
            fi
        done
        echo "checked=${checked}"')" \
        || fail "the processes of the app could not be read (does it still run?)"
    checked="$(sed -n 's/^checked=//p' <<<"${out}")"
    if ! [[ "${checked}" =~ ^[0-9]+$ ]] || (( checked < 5 )); then
        fail "only '${checked}' processes that are not root were looked at"
    fi
    grep -v '^checked=' <<<"${out}" | grep . | sort -u || true
}

# start_mock_socket: the Supervisor as it is reachable inside an app without a
# token, over a socket that only root can open. Mount it with
# EXTRA_RUN_ARGS=(-v "${MOCK_DIR}/socket:/run/supervisor/api:z"). It answers
# like start_mock_supervisor and writes to the same requests.log.
start_mock_socket() {
    start_mock_supervisor
    "${ENGINE}" rm -f "${MOCK}" >/dev/null
    mkdir -p "${MOCK_DIR}/socket"
    "${ENGINE}" run -d --name "${MOCK}" --platform "linux/${ARCH}" --network none \
        -v "${MOCK_DIR}:/mock:z" --entrypoint socat "${IMAGE}" \
        UNIX-LISTEN:/mock/socket/supervisor.sock,fork,mode=600 EXEC:/mock/respond.sh >/dev/null
    for _ in $(seq 1 20); do
        [[ -S "${MOCK_DIR}/socket/supervisor.sock" ]] && return 0
        sleep 0.5
    done
    fail "the stand-in for the socket of the Supervisor did not start"
}

# find_browser: a headless browser on this machine, or nothing. The browser
# tests need podman as well: the browser is started inside the network of a
# container, so that it has no internet either.
find_browser() {
    [[ "${ENGINE}" == "podman" ]] || return 0
    command -v google-chrome || command -v chromium || command -v chromium-browser || true
}

# browse <container> <name> <url>: open the url in the browser, inside the
# network of the container, and keep the page as it is after 15 seconds in
# ${WORK}/<name>.html
browse() {
    local pid
    pid="$("${ENGINE}" inspect -f '{{.State.Pid}}' "$1")"
    mkdir -p "${WORK}/browser"
    "${ENGINE}" unshare nsenter -t "${pid}" -n env HOME="${WORK}/browser" timeout 120 "${BROWSER}" \
        --headless=new --no-sandbox --disable-gpu --disable-dev-shm-usage \
        --user-data-dir="${WORK}/browser/$2" --virtual-time-budget=15000 \
        --dump-dom "$3" > "${WORK}/$2.html" 2> "${WORK}/$2.err" || true
}

# page_title <name>: the title of a page kept by browse
page_title() {
    grep -o '<title>[^<]*' "${WORK}/$1.html" | head -n 1 | cut -c8-
}
