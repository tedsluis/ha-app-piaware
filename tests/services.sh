#!/usr/bin/env bash
# Behaviour of the services that the smoke test does not reach: the RTL-SDR
# branch of the decoder, the stop after repeated failures, the order of the
# position sources and the real log lines of piaware passing the filter.
# Usage: tests/services.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

EXTERNAL='"receiver_type": "external", "external_host": "192.0.2.1"'

wait_for_exit() {
    for _ in $(seq 1 "$1"); do
        app_running || return 0
        sleep 1
    done
    fail "the container is still running after $1 seconds"
}

# /data/piaware belongs to the piaware user of the container after the first
# start, so the test writes there from inside the user namespace of the engine
data_write() {
    "${ENGINE}" unshare tee "${DATA}/$1" >/dev/null
}

start_network
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"

step "RTL-SDR mode without a stick: five attempts, then the app stops with an error"
echo '{"receiver_type": "rtlsdr", "latitude": 12.3456, "longitude": -65.4321}' > "${DATA}/options.json"
start_app
wait_for_log "Starting dump1090-fa with the RTL-SDR stick" 90
wait_for_log "rtlsdr: no supported devices found." 30
wait_for_log "(failure 1 of 5), restarting in 5 seconds" 30
wait_for_exit 90
logged "dump1090-fa exited with code 1 (failure 5); stopping the app" || fail "no message about the stop"
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")"
[[ "${code}" != "0" ]] || fail "exit code 0 after the decoder kept failing"
logged "Receiver position taken from the options" || fail "position not taken from the options"
no_secrets_in_log

step "position: the options win, and Home Assistant is not asked"
start_mock_supervisor
echo "{${EXTERNAL}, \"latitude\": 1.5, \"longitude\": 2.5}" > "${DATA}/options.json"
start_app
wait_for_log "Receiver position taken from the options" 90
wait_for_log "Starting the web server" 60
[[ ! -e "${MOCK_DIR}/requests.log" ]] || fail "Home Assistant was asked although the options have a position"
"${ENGINE}" rm -f "${MOCK}" >/dev/null

step "position: Home Assistant unreachable, the location from FlightAware is used"
echo "{${EXTERNAL}}" > "${DATA}/options.json"
printf 'PIAWARE_LAT="%s"\nPIAWARE_LON="%s"\n' "${TEST_LAT}" "${TEST_LON}" | data_write piaware/location.env
start_app
wait_for_log "Could not read the location from Home Assistant" 90
wait_for_log "Receiver position taken from the location set on FlightAware" 30
wait_for_log "Starting the web server" 60
no_secrets_in_log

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
