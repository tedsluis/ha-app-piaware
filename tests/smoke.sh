#!/usr/bin/env bash
# Smoke test without hardware. Usage: tests/smoke.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

step "architecture"
case "${ARCH}" in
    amd64) want=x86_64 ;;
    arm64) want=aarch64 ;;
    *) echo "usage: $0 <image> <amd64|arm64>" >&2; exit 2 ;;
esac
got="$(in_image 'uname -m')"
[[ "${got}" == "${want}" ]] || fail "uname -m is ${got}, expected ${want}"

step "dump1090-fa --version"
out="$(in_image 'dump1090-fa --version')"
[[ "${out}" == *"dump1090-fa "* && "${out}" == *"ENABLE_RTLSDR"* ]] \
    || fail "unexpected output: ${out}"
grep -o 'dump1090-fa [0-9.]*' <<<"${out}" | head -n 1

step "piaware -v"
out="$(in_image 'piaware -v')"
[[ "${out}" =~ ^[0-9]+\.[0-9]+ ]] || fail "unexpected output: ${out}"
echo "piaware ${out}"

step "fa-mlat-client and faup1090 start"
in_image '/usr/lib/piaware/helpers/fa-mlat-client --help >/dev/null && /usr/lib/piaware/helpers/faup1090 --help >/dev/null' \
    || fail "a piaware helper does not start"

step "rtl_test (no stick expected)"
out="$(in_image 'timeout 10 rtl_test -t || true')"
[[ "${out}" == *"No supported devices found"* ]] || fail "unexpected output: ${out}"

step "librtlsdr detaches the kernel driver"
in_image 'grep -q libusb_detach_kernel_driver /usr/lib/*/librtlsdr.so.*' \
    || fail "librtlsdr was built without DETACH_KERNEL_DRIVER"

step "no init scripts that piaware could call"
out="$(in_image 'ls /etc/init.d/ | grep -E "^(dump1090|skyaware978|piaware)" || true')"
[[ -z "${out}" ]] || fail "found init scripts: ${out}"

step "the aircraft database: from Mictronics alone, with its licence, and the map can read it"
out="$(in_image "cat /usr/local/share/tar1090/html/db-*/SOURCE-AND-LICENCE.txt; ls -d /usr/share/dump1090-fa/bladerf 2>&1 || true")"
[[ "${out}" == *"Mictronics/aircraft-database commit "* && "${out}" == *"Open Data Commons Attribution License"* \
    && "${out}" == *"Nothing was added from any other source"* ]] \
    || fail "the aircraft database has no file with its sources: ${out}"
[[ "${out}" == *"No such file"* ]] || fail "the bladeRF bitstream is still in the image"
# The page asks for <first hex digit>.js and follows "children"; done here for
# one address of each first digit that the database knows
# shellcheck disable=SC2016  # expanded inside the container
out="$(in_image '
    cd /usr/local/share/tar1090/html/db-* || exit 1
    head -n 1 LICENSE
    total=0
    for digit in 0 1 2 3 4 5 6 7 8 9 A B C D E F; do
        [[ -s "${digit}.js" ]] || { echo "missing ${digit}.js"; continue; }
        file="${digit}"
        while child="$(gzip -dc "${file}.js" | jq -r ".children // [] | .[0] // empty")" && [[ -n "${child}" ]] \
            && [[ "$(gzip -dc "${file}.js" | jq "del(.children) | length")" == "0" ]]; do
            file="${child}"
        done
        gzip -dc "${file}.js" | jq -e "del(.children) | to_entries | (length == 0) or (.[0].value | length == 4)" >/dev/null \
            || echo "wrong records in ${file}.js"
    done
    for file in [0-9A-F]*.js; do
        total=$(( total + $(gzip -dc "${file}" | jq "del(.children) | length") ))
    done
    echo "aircraft=${total}"
    gzip -dc 4.js 48.js 2>/dev/null | jq -s -c "add | del(.children) | to_entries | map(select(.value[0] != null and (.value[0] | startswith(\"PH-\")))) | length > 100"
    for file in icao_aircraft_types2 operators regIcao ranges airport-coords; do
        gzip -dc "${file}.js" | jq -e "type == \"object\"" >/dev/null || echo "wrong file ${file}.js"
    done
    gzip -dc icao_aircraft_types2.js | jq -c ".B738"')"
[[ "${out}" == "# ODC Attribution License (ODC-By)"* ]] || fail "the licence of the aircraft database is not in its folder: ${out}"
[[ "${out}" != *"missing "* && "${out}" != *"wrong "* ]] || fail "the aircraft database is not complete: ${out}"
count="$(sed -n 's/^aircraft=//p' <<<"${out}")"
(( count > 400000 )) || fail "the aircraft database holds ${count} aircraft"
[[ "${out}" == *$'\ntrue\n'* ]] || fail "the aircraft database knows no Dutch registrations: ${out}"
[[ "${out}" == *'"L2J","M"]'* ]] || fail "the type list does not know the Boeing 737-800: ${out}"
echo "${count} aircraft"

step "licences and sources are in the image"
# shellcheck disable=SC2016  # expanded inside the container
out="$(in_image '
    for file in /usr/share/doc/piaware-app/SOURCES.txt /usr/share/doc/piaware-app/LICENSE \
        /usr/local/share/tar1090/LICENSE \
        /usr/local/share/graphs1090/LICENSE /usr/share/doc/piaware/copyright \
        /usr/share/doc/dump1090-fa/copyright /usr/share/doc/lighttpd/copyright \
        /usr/share/doc/collectd-core/copyright /usr/share/doc/rrdtool/copyright \
        /usr/share/doc/socat/copyright /usr/share/doc/rtl-sdr/copyright \
        /usr/share/doc/fonts-dejavu-core/copyright /usr/share/doc/procps/copyright; do
        [[ -s "${file}" ]] || echo "missing ${file}"
    done
    for package in $(dpkg-query -W -f "\${Package}\n"); do
        [[ -s "/usr/share/doc/${package}/copyright" ]] || echo "no-copyright ${package}"
    done
    grep -c "commit [0-9a-f]\{40\}$" /usr/share/doc/piaware-app/SOURCES.txt
    tail -n 1 /usr/share/skyaware/html/script.js /usr/share/skyaware/html/index.html \
        /usr/local/share/tar1090/html/index.html \
        | grep -c "Modified for the Home Assistant app .* ([0-9]\{4\}-[0-9]\{2\}-[0-9]\{2\}): "
    ls /etc/apt/sources.list.d/ | grep -i flightaware || true')"
[[ "${out}" != *"missing "* ]] || fail "a licence or the list of sources is missing: ${out}"
[[ "${out}" != *"no-copyright "* ]] || fail "a package without a copyright file: ${out}"
[[ "$(tail -n 2 <<<"${out}" | tr '\n' ' ')" == "9 3 " ]] \
    || fail "the list of sources must name nine commits, three changed files must say so, no package source of FlightAware: ${out}"

step "the same packages on both architectures"
# One list for amd64 and arm64: tests/fixtures/packages.txt. Update it with
#   podman run --rm --entrypoint dpkg-query <image> -W -f '${Package}\n' | sort -u
# shellcheck disable=SC2016  # expanded inside the container
out="$(in_image 'dpkg-query -W -f "\${Package}\n" | sort -u' | diff "$(dirname "$0")/fixtures/packages.txt" - || true)"
[[ -z "${out}" ]] || fail "the packages differ from tests/fixtures/packages.txt (< expected, > found): ${out}"

step "the log filter hides feeder IDs and positions"
out="$(in_image "printf '%s\n' 'my feeder ID is ${TEST_FEEDER_ID}' \
    'logged in to FlightAware as user guest' \
    'Starting multilateration client: fa-mlat-client --udp-transport 192.0.2.7:8036:123456789' \
    'mlat-client(308): Using UDP transport to 192.0.2.7 port 8036' \
    'Starting faup1090: /usr/lib/piaware/helpers/faup1090 --stdout --lat ${TEST_LAT} --lon ${TEST_LON}' \
    'gpsd reported location: ${TEST_LAT}, ${TEST_LON}, 7m' \
    'Autodetected receiver location: ${TEST_LAT}0, ${TEST_LON}0 at 7m AMSL' \
    'an ordinary line' | /usr/local/lib/piaware-app/log-filter")"
[[ "${out}" == *"my feeder ID is 0a1b2c3d-... (hidden)"* ]] || fail "feeder ID not masked: ${out}"
[[ "${out}" == *"/data/piaware/feeder_id"* ]] || fail "no hint where to find the feeder ID"
[[ "${out}" == *"--udp-transport (hidden)"* && "${out}" == *"Using UDP transport to (hidden)"* \
    && "${out}" != *"192.0.2.7"* ]] \
    || fail "MLAT server address or key not masked: ${out}"
out2="$(in_image "printf '%s\n' 'logged in to FlightAware as user someone' | /usr/local/lib/piaware-app/log-filter")"
[[ "${out2}" != *"not claimed"* ]] || fail "claim hint printed for a claimed feeder"
[[ "${out}" == *"Autodetected receiver location: (hidden)"* ]] || fail "the position a decoder prints is not masked: ${out}"
[[ "${out}" == *"an ordinary line"* ]] || fail "an ordinary line was changed"
[[ "${out}" != *"${TEST_FEEDER_ID}"* && "${out}" != *"12.34"* && "${out}" != *"65.43"* ]] \
    || fail "the filter leaks: ${out}"

step "start with an external receiver that does not exist"
start_network
start_mock_supervisor
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "external", "external_host": "192.0.2.1", "external_port": 30005,
 "gain": "autogain", "ppm": 0, "allow_mlat": true, "mlat_results": true,
 "json_location_accuracy": 1, "log_level": "info"}
JSON
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"
start_app
wait_for_log "Starting dump1090-fa without a receiver" 90
wait_for_log "No Beast data from 192.0.2.1:30005" 90
wait_for_log "Starting piaware" 30
wait_for_log "Starting the web server" 30
sleep 10
app_running || fail "the container is not running"

step "position taken from Home Assistant, with the token"
logged "Receiver position taken from Home Assistant" || fail "position not taken from Home Assistant"
grep -q "^GET /core/api/config " "${MOCK_DIR}/requests.log" || fail "unexpected request to the Supervisor"
grep -q "^Authorization: Bearer test-token$" "${MOCK_DIR}/requests.log" || fail "token not sent"
[[ "$(grep -c '^GET ' "${MOCK_DIR}/requests.log")" == "1" ]] || fail "more than one request to Core"

step "feeder ID from /data, piaware configuration"
logged "Using feeder ID 0a1b2c3d-... stored in /data" || fail "stored feeder ID not reported"
out="$(app_exec piaware-config -showall 2>&1)"
for want in "receiver-type +other" "receiver-host +localhost" "receiver-port +30005" \
    "allow-auto-updates +no" "allow-manual-updates +no" "allow-mlat +yes" "mlat-results +yes"; do
    grep -Eq "^${want} " <<<"${out}" || fail "piaware-config: '${want}' not set"
done

step "every service runs as the intended user"
[[ "$(process_user '/usr/bin/dump1090-fa ')" == "dump1090" ]] || fail "dump1090-fa: $(process_user '/usr/bin/dump1090-fa ')"
[[ "$(process_user '/usr/bin/piaware ')" == "piaware" ]] || fail "piaware: $(process_user '/usr/bin/piaware ')"
[[ "$(process_user '/usr/sbin/lighttpd ')" == "www-data" ]] || fail "lighttpd: $(process_user '/usr/sbin/lighttpd ')"
for pattern in '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/relay-service beast' \
    '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/relay-service map' \
    '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/monitor'; do
    [[ "$(process_user "${pattern}")" == "nobody" ]] || fail "${pattern##*/} runs as $(process_user "${pattern}")"
done
[[ "$(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save')" == "graphs1090" ]] \
    || fail "graphs-save runs as $(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save')"
out="$(root_processes)"
[[ -z "${out}" ]] || fail "a process outside the service manager runs as root: ${out}"

step "the Supervisor token is gone once the services run"
out="$(app_exec bash -c 'ls /run/s6/container_environment/ | grep -E "TOKEN" || true')"
[[ -z "${out}" ]] || fail "token still in the service environment: ${out}"
out="$(app_exec bash -c '
    for dir in /proc/[0-9]*; do
        [[ "${dir}" == "/proc/$$" ]] && continue
        line="$(tr "\0" " " < "${dir}/cmdline" 2>/dev/null)"
        case "${line}" in
            *dump1090-fa\ *|*/usr/bin/piaware\ *|*lighttpd\ *|*faup1090*|*socat*|*tar1090.sh*)
                if tr "\0" "\n" < "${dir}/environ" 2>/dev/null | grep -q "^SUPERVISOR_TOKEN="; then
                    echo "${line%% *}"
                fi ;;
        esac
    done')"
[[ -z "${out}" ]] || fail "a service has the Supervisor token: ${out}"

step "only the needed input ports are open"
out="$(app_exec bash -c 'for p in 30001 30004 30104 30005; do (exec 3<>/dev/tcp/127.0.0.1/$p) 2>/dev/null && echo -n "$p "; done; true')"
[[ "${out}" == "30004 30104 30005 " ]] || fail "open ports with an external source: '${out}'"

step "endpoints on the internal port 8081"
for path in / /data/aircraft.json /data/receiver.json /health; do
    code="$(http_code 172.30.32.20 "http://${APP_IP}:8081${path}")"
    [[ "${code}" == "200" ]] || fail "8081${path} gives ${code}"
done
for _ in $(seq 1 60); do
    code="$(http_code 172.30.32.20 "http://${APP_IP}:8081/status.json")"
    [[ "${code}" == "200" ]] && break
    sleep 2
done
[[ "${code}" == "200" ]] || fail "8081/status.json gives ${code}"
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/health")"
[[ "$(jq -r '.status' <<<"${body}")" == "ok" ]] || fail "/health body: ${body}"
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/data/receiver.json")"
jq -e '.version and .lat and .lon' <<<"${body}" >/dev/null || fail "receiver.json: ${body}"
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/status.json")"
jq -e '.piaware and .radio' <<<"${body}" >/dev/null || fail "status.json: ${body}"
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/health")"
jq -e '.status == "ok" and .contract_version == 1 and (.app_version | test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' \
    <<<"${body}" >/dev/null || fail "health: ${body}"
# Information that never changes the status code: the messages of the last
# minute and the indicators of piaware (it cannot reach FlightAware here)
jq -e '(.messages_last1min == null or (.messages_last1min | type) == "number")
    and .piaware == "green" and .flightaware == "red"
    and (.mlat | test("^(green|amber|red|unknown)$")) and (.radio | test("^(green|amber|red|unknown)$"))' \
    <<<"${body}" >/dev/null || fail "health, the information fields: ${body}"

step "/components tells the state of every part"
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/components")" == "200" ]] || fail "/components is not 200"
wait_for_component '.decoder.status == "ok" and .map_decoder.status == "ok" and .history.status == "ok"
    and (.map_decoder.aircraft | type) == "number" and .contract_version == 1
    and (.app_version | test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' 60
# The receiver of this test does not exist; the decoder itself feeds the map
wait_for_component '[.streams[] | [.from, .source, .data, .to, .status]]
    == [["external_receiver", null, "aircraft", "decoder", "disconnected"],
        ["this_receiver", null, "aircraft", "map_decoder", "connected"]]
    and ([.streams[] | .since | type] | unique) == ["number"]' 60
wait_for_component '.graphs.last_save == "none" and .graphs.last_save_time == null
    and (.graphs.status | test("^(ok|stale)$"))' 10
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/components")"
[[ "${body}" != *"192.0.2.1"* ]] || fail "/components names the address of a receiver: ${body}"
[[ "$(http_code "${INGRESS_IP}" "http://${APP_IP}:8080/components")" == "200" ]] || fail "/components through ingress"

body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/skyaware/")"
[[ "${body}" == *"SkyAware"* ]] || fail "the page on /skyaware/ is not SkyAware"
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/data/")" == "403" ]] || fail "directory listing is not refused"
code="$(http_code 172.30.32.20 "http://${APP_IP}:8081/data/aircraft.json" -d x)"
[[ "${code}" == "403" ]] || fail "POST gives ${code}, expected 403"

step "the fixtures of the contract have the fields this image gives"
# docs/CONTRACT.md points an integration to tests/fixtures; a field that is
# added, renamed or dropped must show up here. Compared: the names of the
# fields, two levels deep, of the fixtures that were made in a test container.
for pair in /data/aircraft.json=aircraft_empty.json /data/stats.json=stats_no_receiver.json \
    /status.json=status_offline.json /health=health.json /data/receiver.json=receiver.json \
    /components=components.json; do
    body="$(http_body 172.30.32.20 "http://${APP_IP}:8081${pair%%=*}")"
    out="$(diff <(json_fields < "$(dirname "$0")/fixtures/${pair##*=}") <(json_fields <<<"${body}") || true)"
    [[ -z "${out}" ]] || fail "${pair%%=*} differs from tests/fixtures/${pair##*=} (< fixture, > image): ${out}"
done

step "port 8081 never gives the ID of an unclaimed feeder"
out="$(in_image "mkdir -p /tmp/piaware && echo '{\"unclaimed_feeder_id\": \"${TEST_FEEDER_ID}\", \"piaware\": {\"status\": \"green\"}}' > /tmp/piaware/status.json && /usr/local/lib/piaware-app/status.cgi")"
[[ "${out}" == *"200 OK"* && "${out}" == *'"piaware"'* ]] || fail "status.cgi: ${out}"
[[ "${out}" != *"unclaimed_feeder_id"* && "${out}" != *"${TEST_FEEDER_ID}"* ]] || fail "status.cgi leaks the feeder ID"
out="$(in_image "/usr/local/lib/piaware-app/status.cgi")"
[[ "${out}" == *"404 Not Found"* ]] || fail "status.cgi without a status file: ${out}"
body="$(http_body "${INGRESS_IP}" "http://${APP_IP}:8080/status.json")"
jq -e '.piaware and .radio' <<<"${body}" >/dev/null || fail "status.json via ingress: ${body}"
# The same through the web server: a status file with the ID of an unclaimed
# feeder, fetched at once on both paths of port 8081 (piaware rewrites the file)
# piaware writes the file again every five seconds; a round in which it did so
# proves nothing and is repeated
for _ in 1 2 3 4 5 6; do
    out="$(app_exec bash -c "
        echo '{\"unclaimed_feeder_id\": \"${OTHER_FEEDER_ID}\", \"piaware\": {\"status\": \"green\"}}' > /tmp/piaware/status.json
        curl -s -m 5 http://127.0.0.1:8081/status.json; echo; curl -s -m 5 http://127.0.0.1:8081/skyaware/status.json; echo
        echo \"file: \$(cat /tmp/piaware/status.json)\"")"
    [[ "${out}" == *"file: "*"${OTHER_FEEDER_ID}"* ]] && break
    sleep 1.3
done
[[ "${out}" == *"file: "*"${OTHER_FEEDER_ID}"* ]] || fail "the status file was rewritten during the check: ${out}"
[[ "$(grep -c '"piaware"' <<<"${out%%file: *}")" == "2" ]] || fail "status.json on 8081: ${out}"
[[ "${out%%file: *}" != *"unclaimed_feeder_id"* && "${out%%file: *}" != *"${OTHER_FEEDER_ID}"* ]] \
    || fail "port 8081 gives the ID of an unclaimed feeder"

step "ingress port 8080 only for the ingress proxy"
[[ "$(http_code "${INGRESS_IP}" "http://${APP_IP}:8080/")" == "200" ]] || fail "ingress address is refused"
[[ "$(http_code "${INGRESS_IP}" "http://${APP_IP}:8080/data/aircraft.json")" == "200" ]] || fail "JSON via ingress"
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8080/")" == "403" ]] || fail "another address is not refused on 8080"

step "SkyAware uses relative paths only"
out="$(in_image "grep -c \"ajax('/\" /usr/share/skyaware/html/script.js || true")"
[[ "${out}" == "0" ]] || fail "script.js has ${out} absolute ajax paths"
out="$(in_image "grep -c 'name=\"referrer\" content=\"strict-origin-when-cross-origin\"' /usr/share/skyaware/html/index.html || true")"
[[ "${out}" == "1" ]] || fail "index.html has no referrer policy for the map tiles"

step "nothing secret in the log"
no_secrets_in_log

step "/health turns 503 when the decoder hangs, and recovers"
app_exec bash -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/bin/dump1090-fa " && kill -STOP "${d#/proc/}"; done; true'
sleep 66
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/health")" == "503" ]] || fail "/health is not 503 with a stopped decoder"
[[ "$(http_body 172.30.32.20 "http://${APP_IP}:8081/health" | jq -r '.status')" == "stale" ]] || fail "/health does not say 'stale'"
app_exec /usr/local/bin/healthcheck >/dev/null && fail "the HEALTHCHECK command still passes"
# /components says the same, and stays 200: nothing restarts the app on it
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/components")" == "200" ]] || fail "/components is not 200 with a stopped decoder"
wait_for_component '.decoder.status == "stale" and .decoder.aircraft_json_age >= 60' 10
app_exec bash -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/bin/dump1090-fa " && kill -CONT "${d#/proc/}"; done; true'
sleep 5
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/health")" == "200" ]] || fail "/health does not recover"

step "a web server that hangs makes the container unhealthy; one that dies comes back"
app_exec /usr/local/bin/healthcheck >/dev/null || fail "the HEALTHCHECK command fails on a healthy app"
web_signal() {
    app_exec bash -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/sbin/lighttpd " && kill "-$1" "${d#/proc/}"; done; true' _ "$1"
}
web_signal STOP
app_exec /usr/local/bin/healthcheck >/dev/null && fail "the HEALTHCHECK command passes while the web server hangs"
web_signal CONT
app_exec /usr/local/bin/healthcheck >/dev/null || fail "the HEALTHCHECK command does not recover"
web_signal KILL
wait_for_log "The web server was killed by signal 9, restarting in 5 seconds" 20
sleep 12
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/health")" == "200" ]] || fail "the web server did not come back"

step "a crash by a signal is counted and reported"
app_exec bash -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/bin/dump1090-fa " && kill -SEGV "${d#/proc/}"; done; true'
wait_for_log "dump1090-fa was killed by signal 11 (failure 1), next attempt in 5 seconds" 20
sleep 12
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/health")" == "200" ]] || fail "the decoder did not come back after a crash"
app_running || fail "the container stopped after one crash"

step "no service can gain rights: no capabilities, no-new-privileges"
# While the app runs: after the stop there is no process left to look at
loose="$(loose_processes)"
[[ -z "${loose}" ]] || fail "a service has a capability or may gain privileges: ${loose}"

step "stop"
stop_app
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")"
[[ "${code}" == "0" ]] || fail "exit code ${code} after stop"

step "no setuid program in the image"
found="$(in_image 'find / -xdev -type f -perm /6000 2>/dev/null')"
[[ -z "${found}" ]] || fail "programs with a setuid or setgid bit: ${found}"

step "the decoder for a stick is an ordinary user with the groups of the USB device files"
# A stand-in for dump1090-fa that says who it is
cat > "${WORK}/whoami.sh" <<'WHO'
#!/bin/bash
echo "user=$(id -un) groups=$(id -G | tr ' ' '\n' | sort -n | paste -sd' ' -)"
echo "nnp=$(awk '/^NoNewPrivs:/ {print $2}' /proc/self/status) caps=$(awk '/^CapEff:/ {print $2}' /proc/self/status)$(awk '/^CapBnd:/ {print $2}' /proc/self/status)"
echo "passed=${DECODER_GROUPS:-nothing}"
WHO
chmod 755 "${WORK}/whoami.sh"
decoder_as() {
    "${ENGINE}" run --rm --network none --platform "linux/${ARCH}" -e "DECODER_GROUPS=$1" \
        -v "${WORK}/whoami.sh:/usr/bin/dump1090-fa:ro,z" \
        --entrypoint /usr/local/lib/piaware-app/run-decoder "${IMAGE}" "$2" 2>&1 | tr '\n' ' '
}
want="nnp=1 caps=00000000000000000000000000000000 passed=nothing "
out="$(decoder_as 0,44 rtlsdr)"
[[ "${out}" == "user=dump1090 groups=0 44 46 65534 ${want}" ]] || fail "the decoder with groups 0 and 44 is: ${out}"
out="$(decoder_as "" rtlsdr)"
[[ "${out}" == "user=dump1090 groups=46 65534 ${want}" ]] || fail "the decoder without USB device files is: ${out}"
out="$(decoder_as "0;id" rtlsdr)"
[[ "${out}" == "user=dump1090 groups=46 65534 ${want}" ]] || fail "the decoder with a wrong list of groups is: ${out}"
out="$(decoder_as 0 external)"
[[ "${out}" == "user=dump1090 groups=46 65534 ${want}" ]] || fail "the decoder without a stick is: ${out}"

echo "smoke test passed (${ARCH})"
