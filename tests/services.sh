#!/usr/bin/env bash
# Behaviour of the services that the smoke test does not reach: the RTL-SDR
# branch of the decoder, a decoder that cannot start, the order of the
# position sources and the real log lines of piaware passing the filter.
# Usage: tests/services.sh <image> <amd64|arm64>
# TESTS_LONG=1 adds the ten minutes without a stick.
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

EXTERNAL='"receiver_type": "external", "external_host": "192.0.2.1"'

OTHER="${RUN_ID}-other"
OTHER_IP=172.30.32.32
CLIENT_IP=172.30.32.20
BASE="http://${APP_IP}:8081"
cleanup_sources() {
    "${ENGINE}" rm -f "${OTHER}" >/dev/null 2>&1 || true
    cleanup
}
trap cleanup_sources EXIT

# /data/piaware belongs to the piaware user of the container after the first
# start, so the test writes there from inside the user namespace of the engine
data_write() {
    "${ENGINE}" unshare tee "${DATA}/$1" >/dev/null
}

start_network
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"

step "RTL-SDR mode without a stick: the app keeps running and keeps trying"
start_beast_source "${OTHER}" "${OTHER_IP}" "30005=adsb:${FRAME_POSITION}"
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "rtlsdr", "latitude": 12.3456, "longitude": -65.4321,
 "extra_sources": [{"host": "${OTHER_IP}"}]}
JSON
start_app
started=${SECONDS}
wait_for_log "Starting dump1090-fa with the RTL-SDR stick" 90
wait_for_log "rtlsdr: no supported devices found." 30
wait_for_log "dump1090-fa exited with code 1 (failure 1), next attempt in 5 seconds" 30
# The pause between the attempts grows
wait_for_log "(failure 2), next attempt in 10 seconds" 30
wait_for_log "(failure 3), next attempt in 20 seconds" 40
app_running || fail "the app stopped because the stick is missing"
logged "Receiver position taken from the options" || fail "position not taken from the options"

step "without a decoder /health says so, the container stays healthy and the other receivers stay on the map"
body="$(http_body "${CLIENT_IP}" "${BASE}/health")"
[[ "$(http_code "${CLIENT_IP}" "${BASE}/health")" == "503" ]] || fail "/health is not 503 without a decoder"
jq -e '.status == "no_decoder" and .aircraft_json_age == -1 and .messages_last1min == null' <<<"${body}" >/dev/null \
    || fail "/health without a decoder: ${body}"
wait_for_component '.decoder.status == "no_decoder" and .decoder.aircraft_json_age == -1
    and .map_decoder.status == "ok"' 60
# A restart of the app does not bring a stick back
app_exec /usr/local/bin/healthcheck >/dev/null || fail "the HEALTHCHECK command fails while the app waits for the stick"
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d" 60
for path in / /tar1090/ /skyaware/ /graphs1090/ /combined/data/receiver.json; do
    [[ "$(http_code "${CLIENT_IP}" "${BASE}${path}")" == "200" ]] || fail "8081${path} without a decoder"
done
no_secrets_in_log

if [[ "${TESTS_LONG:-0}" == "1" ]]; then
    step "still so after ten minutes, with an attempt every five minutes"
    sleep $((600 - (SECONDS - started)))
    app_running || fail "the app stopped within ten minutes without a stick"
    logged "(failure 7). The decoder does not start" || fail "no line that the decoder does not start"
    attempts="$(log_count "Starting dump1090-fa with the RTL-SDR stick")"
    [[ "${attempts}" -ge 7 && "${attempts}" -le 9 ]] || fail "${attempts} attempts in ten minutes"
    [[ "$(http_body "${CLIENT_IP}" "${BASE}/health" | jq -r '.status')" == "no_decoder" ]] || fail "/health after ten minutes"
    app_exec /usr/local/bin/healthcheck >/dev/null || fail "the HEALTHCHECK command fails after ten minutes"
    wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d" 30 15
fi

step "a stop does not wait for the pause of the decoder"
stop_app
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")"
[[ "${code}" == "0" ]] || fail "exit code ${code} after a stop without a stick"
"${ENGINE}" rm -f "${OTHER}" >/dev/null

step "a decoder that runs but hears nothing is recognised"
# The service looks once a minute; here its judgement on four sets of statistics
# shellcheck disable=SC2016  # the script below must expand inside the container
out="$(in_image '
    now="$(date +%s)"
    stats() { echo "{\"last15min\": {\"start\": $((now - $1)), \"end\": ${now}, \"messages\": $2}}" > /tmp/stats.json; }
    stats 900 0; /usr/local/lib/piaware-app/monitor check /tmp/stats.json
    stats 900 12; /usr/local/lib/piaware-app/monitor check /tmp/stats.json
    stats 300 0; /usr/local/lib/piaware-app/monitor check /tmp/stats.json
    stats 900 0; touch -d "10 minutes ago" /tmp/stats.json; /usr/local/lib/piaware-app/monitor check /tmp/stats.json
    /usr/local/lib/piaware-app/monitor check /tmp/none.json' | tr '\n' ' ')"
[[ "${out}" == "silent ok unknown unknown unknown " ]] || fail "the judgement of the monitor: ${out}"

step "position: the options win, and Home Assistant is not asked"
start_mock_supervisor
echo "{${EXTERNAL}, \"latitude\": 1.5, \"longitude\": 2.5}" > "${DATA}/options.json"
start_app
wait_for_log "Receiver position taken from the options" 90
wait_for_log "Starting the web server" 60
[[ ! -e "${MOCK_DIR}/requests.log" ]] || fail "Home Assistant was asked although the options have a position"
"${ENGINE}" rm -f "${MOCK}" >/dev/null

step "position: asked over the socket of the Supervisor, which no service user can open"
start_mock_socket
echo "{${EXTERNAL}}" > "${DATA}/options.json"
EXTRA_RUN_ARGS=(-v "${MOCK_DIR}/socket:/run/supervisor/api:z")
start_app
wait_for_log "Receiver position taken from Home Assistant" 90
wait_for_log "Starting the web server" 60
grep -q '^GET /core/api/config ' "${MOCK_DIR}/requests.log" || fail "the socket was not asked for the location"
! grep -qi '^authorization:' "${MOCK_DIR}/requests.log" || fail "the token was sent over the socket"
app_exec curl -s -m 5 -o /dev/null --unix-socket /run/supervisor/api/supervisor.sock http://supervisor/core/api/config \
    || fail "root cannot use the stand-in socket: the next check would prove nothing"
for user in dump1090 piaware www-data tar1090 graphs1090 nobody; do
    ! app_exec /usr/local/lib/piaware-app/as-user "${user}" curl -s -m 5 -o /dev/null \
        --unix-socket /run/supervisor/api/supervisor.sock http://supervisor/core/api/config \
        || fail "user ${user} can use the socket of the Supervisor"
done
loose="$(loose_processes)"
[[ -z "${loose}" ]] || fail "a service has a capability or may gain privileges: ${loose}"
EXTRA_RUN_ARGS=()
"${ENGINE}" rm -f "${MOCK}" >/dev/null
rm -rf "${MOCK_DIR}/requests.log"

step "position: no socket and no token, the log says that Home Assistant cannot be asked"
EXTRA_RUN_ARGS=(-e SUPERVISOR_TOKEN=)
start_app
wait_for_log "Home Assistant cannot be asked for its location: there is no Supervisor socket and no token" 90
wait_for_log "No receiver position known" 30
wait_for_log "Starting the web server" 60
EXTRA_RUN_ARGS=()

step "position: Home Assistant unreachable, the location from FlightAware is used"
echo "{${EXTERNAL}}" > "${DATA}/options.json"
printf 'PIAWARE_LAT="%s"\nPIAWARE_LON="%s"\n' "${TEST_LAT}" "${TEST_LON}" | data_write piaware/location.env
start_app
wait_for_log "Could not read the location from Home Assistant" 90
wait_for_log "Receiver position taken from the location set on FlightAware" 30
wait_for_log "Starting the web server" 60
no_secrets_in_log

step "what piaware stores belongs to piaware, a second name for another file does not"
# The location file above was written by root; a hard link could hand a file
# of root to piaware
[[ "$(app_exec stat -c '%U' /data/piaware/location.env)" == "piaware" ]] \
    || fail "location.env belongs to $(app_exec stat -c '%U' /data/piaware/location.env)"
"${ENGINE}" unshare ln "${DATA}/options.json" "${DATA}/piaware/second-name"
start_app
wait_for_log "Starting the web server" 90
[[ "$(app_exec stat -c '%U' /data/options.json)" == "root" ]] \
    || fail "options.json belongs to $(app_exec stat -c '%U' /data/options.json) after a start with a hard link"
"${ENGINE}" unshare rm -f "${DATA}/piaware/second-name"

step "position: a location file with anything but numbers is ignored"
# shellcheck disable=SC2016  # the text must reach the file unexpanded
printf 'PIAWARE_LAT="$(touch /tmp/injected)"\nPIAWARE_LON="1; touch /tmp/injected"\n' | data_write piaware/location.env
start_app
wait_for_log "No receiver position known" 90
wait_for_log "Starting the web server" 60
app_exec test ! -e /tmp/injected || fail "the location file was executed"
"${ENGINE}" unshare rm -f "${DATA}/piaware/location.env"

step "json_location_accuracy 0: receiver.json has no position"
echo "{${EXTERNAL}, \"latitude\": 1.5, \"longitude\": 2.5, \"json_location_accuracy\": 0}" > "${DATA}/options.json"
start_app
wait_for_log "Starting the web server" 90
sleep 5
body="$(http_body 172.30.32.20 "http://${APP_IP}:8081/data/receiver.json")"
jq -e 'has("version") and (has("lat") | not) and (has("lon") | not)' <<<"${body}" >/dev/null \
    || fail "receiver.json with accuracy 0: ${body}"

step "the log lines of piaware pass the filter of the real service"
# A stand-in for piaware that prints what piaware 11.1 prints (login.tcl,
# health.tcl, faup.tcl, mlat.tcl), started by the real run script
cat > "${WORK}/piaware-stub" <<STUB
#!/bin/bash
echo "my feeder ID is ${TEST_FEEDER_ID}"
echo "logged in to FlightAware as user guest"
echo "Starting faup1090: /usr/lib/piaware/helpers/faup1090 --net-bo-ipaddr localhost --net-bo-port 30005 --stdout --lat ${TEST_LAT} --lon ${TEST_LON}"
echo "Starting multilateration client: /usr/lib/piaware/helpers/fa-mlat-client --input-connect localhost:30005 --results beast,connect,localhost:30104 --udp-transport 192.0.2.7:8036:123456789"
echo "mlat-client(308): Using UDP transport to 192.0.2.7 port 8036"
echo "gpsd reported location: ${TEST_LAT}, ${TEST_LON}, 7m"
echo "feeder ID on stderr ${OTHER_FEEDER_ID}" >&2
echo "the stub is done"
exec sleep infinity
STUB
chmod 755 "${WORK}/piaware-stub"
echo "{${EXTERNAL}}" > "${DATA}/options.json"
EXTRA_RUN_ARGS=(-v "${WORK}/piaware-stub:/usr/bin/piaware:ro,z")
start_app
wait_for_log "the stub is done" 90
log="$(app_log)"
[[ "${log}" == *"my feeder ID is 0a1b2c3d-... (hidden)"* ]] || fail "feeder ID line not masked"
[[ "${log}" == *"feeder ID on stderr 9f8e7d6c-... (hidden)"* ]] || fail "stderr of piaware does not pass the filter"
[[ "${log}" == *"This feeder is not claimed yet"* ]] || fail "no claim hint for the guest login"
[[ "${log}" == *"--lat (hidden) --lon (hidden)"* ]] || fail "position arguments not masked"
[[ "${log}" == *"--udp-transport (hidden)"* && "${log}" == *"Using UDP transport to (hidden)"* ]] \
    || fail "MLAT server not masked"
[[ "${log}" == *"reported location: (hidden)"* ]] || fail "reported location not masked"
[[ "${log}" != *"192.0.2.7"* && "${log}" != *"123456789"* ]] || fail "the MLAT address or key is in the log"
no_secrets_in_log

step "the log of the decoders passes the filter too"
# A stand-in that prints what dump1090-fa prints when a source sends its position
cat > "${WORK}/decoder-stub" <<STUB
#!/bin/bash
echo "Autodetected receiver location: ${TEST_LAT}0, ${TEST_LON}0 at 7m AMSL"
echo "the decoder stub is done"
exec sleep infinity
STUB
chmod 755 "${WORK}/decoder-stub"
EXTRA_RUN_ARGS=(-v "${WORK}/decoder-stub:/usr/bin/dump1090-fa:ro,z")
start_app
wait_for_log "the decoder stub is done" 90
wait_for_log "Autodetected receiver location: (hidden)" 10
# The two decoders start one after the other; give the second its time
for _ in $(seq 1 30); do
    [[ "$(log_count "Autodetected receiver location: (hidden)")" == "2" ]] && break
    sleep 1
done
[[ "$(log_count "Autodetected receiver location: (hidden)")" == "2" ]] \
    || fail "not both decoders pass the filter: $(log_count "Autodetected receiver location: (hidden)") lines"
no_secrets_in_log
stop_app
EXTRA_RUN_ARGS=()

step "a login that FlightAware refuses is not repeated every few seconds, and a stop does not wait"
# piaware exits with 4 when the login is refused
cat > "${WORK}/piaware-refused" <<'STUB'
#!/bin/bash
echo "the stub starts"
exit 4
STUB
chmod 755 "${WORK}/piaware-refused"
EXTRA_RUN_ARGS=(-v "${WORK}/piaware-refused:/usr/bin/piaware:ro,z")
start_app
wait_for_log "FlightAware refused the login of piaware" 90
sleep 45
[[ "$(log_count "the stub starts")" == "1" ]] || fail "piaware was started $(log_count "the stub starts") times after a refused login"
app_running || fail "the app stopped after a refused login"
[[ "$(http_code 172.30.32.20 "http://${APP_IP}:8081/health")" == "200" ]] || fail "/health is not 200 after a refused login"
stop_app
EXTRA_RUN_ARGS=()

step "after another failure piaware is restarted after half a minute"
cat > "${WORK}/piaware-fails" <<'STUB'
#!/bin/bash
echo "the stub starts"
exit 1
STUB
chmod 755 "${WORK}/piaware-fails"
EXTRA_RUN_ARGS=(-v "${WORK}/piaware-fails:/usr/bin/piaware:ro,z")
start_app
wait_for_log "piaware exited with code 1, restarting in 30 seconds" 90
sleep 15
[[ "$(log_count "the stub starts")" == "1" ]] || fail "piaware was restarted within 15 seconds"
for _ in $(seq 1 40); do
    [[ "$(log_count "the stub starts")" -ge 2 ]] && break
    sleep 1
done
[[ "$(log_count "the stub starts")" -ge 2 ]] || fail "piaware was not restarted"
stop_app
EXTRA_RUN_ARGS=()

echo "service tests passed (${ARCH})"
