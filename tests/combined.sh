#!/usr/bin/env bash
# The map of all receivers: the map decoder combines this receiver with the
# extra sources, piaware keeps seeing this receiver only, and tar1090 shows the
# result. Without hardware. Usage: tests/combined.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

OWN="${RUN_ID}-own"
OTHER="${RUN_ID}-other"
OWN_IP=172.30.32.31
OTHER_IP=172.30.32.32
CLIENT_IP=172.30.32.20
BASE="http://${APP_IP}:8081"

cleanup_sources() {
    "${ENGINE}" rm -f "${OWN}" "${OTHER}" >/dev/null 2>&1 || true
    cleanup
}
trap cleanup_sources EXIT

start_other() {
    start_beast_source "${OTHER}" "${OTHER_IP}" \
        "30005=adsb:${FRAME_POSITION}" "30105=mlat:${FRAME_VELOCITY}"
}

# read_beast <seconds>: what a client of the Beast output of the receiving
# decoder gets in that time, as hexadecimal text. It is the stream piaware reads.
read_beast() {
    app_exec bash -c "exec 3<>/dev/tcp/127.0.0.1/30005; timeout $1 cat <&3 | od -An -v -tx1 | tr -d ' \n'"
}

start_network
start_mock_supervisor
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"

step "start with one receiver and one extra source"
start_beast_source "${OWN}" "${OWN_IP}" "30005=adsb:${FRAME_IDENT}"
start_other
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "external", "external_host": "${OWN_IP}",
 "extra_sources": [{"host": "${OTHER_IP}", "port": 30005, "mlat_port": 30105}]}
JSON
start_app
wait_for_log "Starting the map decoder" 90
wait_for_log "Map: adding the aircraft of ${OTHER_IP}:30005" 30
wait_for_log "Map: adding the MLAT results of ${OTHER_IP}:30105" 30
wait_for_log "Starting tar1090" 30
wait_for_log "Starting the web server" 30

step "the map decoder shows all receivers, the receiving decoder only its own"
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d 4840d6 485020" 90
wait_for_aircraft "${BASE}/data/aircraft.json" "4840d6" 30
body="$(http_body "${CLIENT_IP}" "${BASE}/combined/data/aircraft.json")"
jq -e '.aircraft[] | select(.hex == "485020") | (.mlat | length) > 0' <<<"${body}" >/dev/null \
    || fail "the MLAT results of the extra source are not marked as MLAT: ${body}"
jq -e '[.aircraft[] | select(.hex != "485020") | (.mlat | length)] | add == 0' <<<"${body}" >/dev/null \
    || fail "ADS-B data is marked as MLAT: ${body}"
body="$(http_body "${CLIENT_IP}" "${BASE}/combined/data/receiver.json")"
jq -e '.version and .lat and .lon' <<<"${body}" >/dev/null || fail "combined receiver.json: ${body}"

step "/components shows every stream by its place in the options, connected"
wait_for_component '[.streams[] | [.from, .source, .data, .to, .status]]
    == [["external_receiver", null, "aircraft", "decoder", "connected"],
        ["this_receiver", null, "aircraft", "map_decoder", "connected"],
        ["extra_source", 1, "aircraft", "map_decoder", "connected"],
        ["extra_source", 1, "mlat", "map_decoder", "connected"]]' 60
wait_for_component '.map_decoder.status == "ok" and .map_decoder.aircraft >= 3 and .history.status == "ok"' 60
body="$(http_body "${CLIENT_IP}" "${BASE}/components")"
[[ "${body}" != *"${OTHER_IP}"* && "${body}" != *"${OWN_IP}"* ]] || fail "/components names the address of a receiver: ${body}"

step "nothing can feed from the map decoder"
# Every listening TCP socket of the container: local address and port. The
# list is the one in DOCS.md ("Network"); piaware opens 30105 and 30106 only
# once its MLAT client runs, which needs FlightAware.
got="$(listening tcp)"
want="00000000:8080 00000000:8081 00000000:30002 00000000:30003 00000000:30004 00000000:30005 00000000:30104 0100007F:31004 "
[[ "${got}" == "${want}" ]] || fail "listening sockets are '${got}', expected '${want}'"
# The same ports of the receiving decoder on IPv6, where the container has it,
# and nothing else: no web server, no map decoder
for socket in $(listening tcp6); do
    case "${socket##*:}" in
        30002 | 30003 | 30004 | 30005 | 30104) ;;
        *) fail "an unexpected socket listens on IPv6: ${socket}" ;;
    esac
done
out="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
    --entrypoint /bin/bash "${IMAGE}" -c "(exec 3<>/dev/tcp/${APP_IP}/31004) 2>/dev/null && echo open || echo closed")"
[[ "${out}" == "closed" ]] || fail "the input of the map decoder is reachable from the network"
# piaware reads this receiver, and delivers its MLAT results to both decoders
out="$(app_exec piaware-config -showall 2>&1)"
grep -Eq '^receiver-host +localhost ' <<<"${out}" || fail "piaware does not read localhost"
grep -Eq '^receiver-port +30005 ' <<<"${out}" || fail "piaware does not read port 30005"
grep -Eq '^mlat-results-format +"beast,connect,localhost:30104 beast,connect,localhost:31004 beast,listen,30105 ext_basestation,listen,30106" ' <<<"${out}" \
    || fail "mlat-results-format: $(grep mlat-results-format <<<"${out}")"
# After a minute of combined data the receiving decoder still has only its own
sleep 20
[[ "$(aircraft "${BASE}/data/aircraft.json")" == "4840d6" ]] \
    || fail "data of the extra source reached the receiving decoder: $(aircraft "${BASE}/data/aircraft.json")"

step "the stream that piaware reads carries this receiver only"
stream="$(read_beast 6)"
[[ "${stream}" == *"${FRAME_IDENT,,}"* ]] || fail "the Beast output does not carry the aircraft of this receiver"
[[ "${stream}" != *"${FRAME_POSITION,,}"* && "${stream}" != *"${FRAME_VELOCITY,,}"* ]] \
    || fail "data of an extra source is in the Beast output that piaware reads"

step "every new service runs as the intended user"
[[ "$(process_user '/usr/bin/dump1090-fa .*--net-bi-port 31004')" == "dump1090" ]] \
    || fail "map decoder: $(process_user '/usr/bin/dump1090-fa .*--net-bi-port 31004')"
[[ "$(process_user '/bin/bash /usr/local/share/tar1090/tar1090.sh')" == "tar1090" ]] \
    || fail "tar1090: $(process_user '/bin/bash /usr/local/share/tar1090/tar1090.sh')"
[[ "$(process_user '(/usr/bin/)?socat -d -d -u -T 150 TCP:127.0.0.1:30005,connect-timeout=10,keepalive')" == "nobody" ]] \
    || fail "relay: $(process_user '(/usr/bin/)?socat -d -d -u -T 150 TCP:127.0.0.1:30005,connect-timeout=10,keepalive')"
[[ "$(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/relay-service map')" == "nobody" ]] \
    || fail "the relays of the map run as $(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/relay-service map')"
out="$(root_processes)"
[[ -z "${out}" ]] || fail "a process outside the service manager runs as root: ${out}"

step "the pages: start page, tar1090 and SkyAware"
body="$(http_body "${CLIENT_IP}" "${BASE}/")"
[[ "${body}" == *'href="tar1090/"'* && "${body}" == *'href="skyaware/"'* ]] || fail "the start page has no links to the maps"
[[ "${body}" != *'href="/'* && "${body}" != *'src="/'* ]] || fail "the start page has an absolute path"
body="$(http_body "${CLIENT_IP}" "${BASE}/tar1090/")"
[[ "${body}" == *"<title>tar1090</title>"* ]] || fail "/tar1090/ is not tar1090"
[[ "${body}" == *'name="referrer" content="strict-origin-when-cross-origin"'* ]] || fail "tar1090 has no referrer policy for the map tiles"
body="$(http_body "${CLIENT_IP}" "${BASE}/skyaware/")"
[[ "${body}" == *"SkyAware"* ]] || fail "/skyaware/ is not SkyAware"
for path in /tar1090/script.js /tar1090/config.js /tar1090/data/aircraft.json /tar1090/data/receiver.json \
    /tar1090/chunks/chunks.json /skyaware/script.js /skyaware/data/aircraft.json /skyaware/data/receiver.json \
    /combined/data/aircraft.json; do
    code="$(http_code "${CLIENT_IP}" "${BASE}${path}")"
    [[ "${code}" == "200" ]] || fail "8081${path} gives ${code}"
done
[[ "$(aircraft "${BASE}/skyaware/data/aircraft.json")" == "4840d6" ]] || fail "SkyAware does not show this receiver only"
[[ "$(aircraft "${BASE}/tar1090/data/aircraft.json")" == "40621d 4840d6 485020" ]] || fail "tar1090 does not show all receivers"
for path in /tar1090/data/ /tar1090/chunks/ /combined/data/ /skyaware/data/; do
    [[ "$(http_code "${CLIENT_IP}" "${BASE}${path}")" == "403" ]] || fail "directory listing of ${path} is not refused"
done
[[ "$(http_code "${CLIENT_IP}" "${BASE}/tar1090/data/aircraft.json" -d x)" == "403" ]] || fail "POST is not refused"

step "the history of tar1090 holds all receivers"
headers="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
    --entrypoint curl "${IMAGE}" -s -m 10 -o /dev/null -D - "${BASE}/tar1090/chunks/current_small.gz" | tr -d '\r')"
grep -qi '^content-encoding: gzip$' <<<"${headers}" || fail "history without Content-Encoding gzip: ${headers}"
grep -qi '^content-type: application/json$' <<<"${headers}" || fail "history is not served as JSON: ${headers}"
found=""
for _ in $(seq 1 30); do
    body="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
        --entrypoint curl "${IMAGE}" -s -m 10 --compressed "${BASE}/tar1090/chunks/current_small.gz" \
        "${BASE}/tar1090/chunks/current_large.gz" || true)"
    if [[ "${body}" == *'"4840d6"'* && "${body}" == *'"40621d"'* && "${body}" == *'"485020"'* ]]; then
        found=yes
        break
    fi
    sleep 2
done
[[ -n "${found}" ]] || fail "the history of tar1090 does not hold all three aircraft: ${body}"

step "the same pages through ingress, and status.json for SkyAware"
for path in / /tar1090/ /tar1090/data/aircraft.json /tar1090/chunks/chunks.json /skyaware/ /skyaware/data/aircraft.json; do
    [[ "$(http_code "${INGRESS_IP}" "http://${APP_IP}:8080${path}")" == "200" ]] || fail "ingress ${path}"
    [[ "$(http_code "${CLIENT_IP}" "http://${APP_IP}:8080${path}")" == "403" ]] || fail "8080${path} is open to another address"
done
for _ in $(seq 1 60); do
    code="$(http_code "${CLIENT_IP}" "${BASE}/skyaware/status.json")"
    [[ "${code}" == "200" ]] && break
    sleep 2
done
[[ "${code}" == "200" ]] || fail "8081/skyaware/status.json gives ${code}"
body="$(http_body "${CLIENT_IP}" "${BASE}/skyaware/status.json")"
jq -e '.piaware and .radio and (has("unclaimed_feeder_id") | not)' <<<"${body}" >/dev/null || fail "skyaware/status.json: ${body}"
body="$(http_body "${INGRESS_IP}" "http://${APP_IP}:8080/skyaware/status.json")"
jq -e '.piaware and .radio' <<<"${body}" >/dev/null || fail "skyaware/status.json via ingress: ${body}"

step "an extra source that goes away is reported, and comes back by itself"
"${ENGINE}" rm -f "${OTHER}" >/dev/null
wait_for_log "Map: no data from ${OTHER_IP}:30005" 60
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "4840d6" 60 15
app_running || fail "the container stopped when the extra source went away"
[[ "$(http_code "${CLIENT_IP}" "${BASE}/health")" == "200" ]] || fail "/health is not 200 without the extra source"
# /health cannot tell, /components can
wait_for_component '[.streams[] | select(.from == "extra_source") | .status] == ["disconnected", "disconnected"]
    and [.streams[] | select(.from != "extra_source") | .status] == ["connected", "connected"]' 60
start_other
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d 4840d6 485020" 90 15
wait_for_component '[.streams[] | .status] | unique == ["connected"]' 60

step "a receiver that disappears without closing the connection is noticed within two minutes"
# As after a power cut: the packets are dropped, nothing closes the connection
"${ENGINE}" network disconnect "${NETWORK}" "${OWN}"
wait_for_log "No Beast data from ${OWN_IP}:30005" 110
wait_for_component '.streams[0].from == "external_receiver" and .streams[0].status == "disconnected"' 10
"${ENGINE}" network connect --ip "${OWN_IP}" "${NETWORK}" "${OWN}"
wait_for_aircraft "${BASE}/data/aircraft.json" "4840d6" 90 15

step "a receiver that stays connected but falls silent is dropped and tried again"
"${ENGINE}" exec "${OWN}" bash -c 'kill -STOP -1'
wait_for_log "No Beast data from ${OWN_IP}:30005 (connection closed)" 190
"${ENGINE}" exec "${OWN}" bash -c 'kill -CONT -1'
wait_for_aircraft "${BASE}/data/aircraft.json" "4840d6" 240 15

step "the map decoder is restarted after a crash, the app keeps running"
app_exec bash -c 'for d in /proc/[0-9]*; do tr "\0" " " < $d/cmdline 2>/dev/null | grep -Eq "^(/usr/bin/qemu[^ ]* )?/usr/bin/dump1090-fa .*--net-bi-port 31004" && kill -SEGV "${d#/proc/}"; done; true'
wait_for_log "The map decoder was killed by signal 11, restarting in 10 seconds" 20
[[ "$(http_code "${CLIENT_IP}" "${BASE}/health")" == "200" ]] || fail "/health is not 200 while the map decoder is down"
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d 4840d6 485020" 120 15
app_running || fail "the container stopped after a crash of the map decoder"

step "every other service says so when it is killed, and is started again"
# One line per service from finish_restart or its own finish script; the
# decoder, piaware, the web server and the map decoder have their own steps
while read -r service seconds name; do
    app_exec /command/s6-svc -k "/run/service/${service}"
    wait_for_log "${name} was killed by signal 9, restarting in ${seconds} seconds" 20
done <<'LIST'
beast-relay 10 The relay of the external receiver
map-feed 10 The relays of the map
tar1090 10 tar1090
graphs1090 10 graphs1090
graphs-save 10 graphs-save
collectd 60 collectd
monitor 60 The monitor
LIST
sleep 15
for service in beast-relay map-feed tar1090 graphs1090 graphs-save; do
    [[ "$(app_exec /command/s6-svstat -o up "/run/service/${service}")" == "true" ]] \
        || fail "${service} was not started again"
done
[[ "$(http_code "${CLIENT_IP}" "${BASE}/health")" == "200" ]] || fail "/health is not 200 after the restarts"
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "40621d 4840d6 485020" 120 15
app_running || fail "the container stopped after the restarts of its services"

step "nothing secret in the log"
no_secrets_in_log

step "without extra sources the map shows this receiver"
echo "{\"receiver_type\": \"external\", \"external_host\": \"${OWN_IP}\"}" > "${DATA}/options.json"
start_app
wait_for_log "Starting the web server" 90
wait_for_aircraft "${BASE}/combined/data/aircraft.json" "4840d6" 90
logged "Map: adding" && fail "an extra source was added without the option"

step "MLAT results that piaware delivers are not sent back to piaware"
# As piaware does on port 30104: a frame with the timestamp that marks an MLAT
# result. A second frame with an ordinary timestamp shows that this check sees
# what does come through.
cat > "${WORK}/inject.sh" <<INJECT
frame() { printf "\\x1a3\$1\\x80\$(sed 's/../\\\\x&/g' <<<"\$2")"; }
exec 3<>/dev/tcp/127.0.0.1/30104
for _ in \$(seq 1 60); do
    frame '\\xff\\x00\\x4d\\x4c\\x41\\x54' ${FRAME_VELOCITY} >&3
    frame '\\x00\\x00\\x00\\x00\\x00\\x01' ${FRAME_POSITION} >&3
    sleep 0.25
done
INJECT
"${ENGINE}" exec -i "${APP}" bash -s < "${WORK}/inject.sh" &
inject=$!
# Both arrive at the receiving decoder, the first one as MLAT
wait_for_aircraft "${BASE}/data/aircraft.json" "40621d 4840d6 485020" 12
body="$(http_body "${CLIENT_IP}" "${BASE}/data/aircraft.json")"
jq -e '.aircraft[] | select(.hex == "485020") | (.mlat | length) > 0' <<<"${body}" >/dev/null \
    || fail "the frame with the MLAT timestamp is not taken as MLAT: ${body}"
stream="$(read_beast 6)"
wait "${inject}" || true
[[ "${stream}" == *"${FRAME_IDENT,,}"* ]] || fail "the Beast output does not carry the aircraft of this receiver"
[[ "${stream}" == *"${FRAME_POSITION,,}"* ]] || fail "the frame with an ordinary timestamp did not come through: the check sees nothing"
[[ "${stream}" != *"${FRAME_VELOCITY,,}"* ]] || fail "an MLAT result is in the Beast output that piaware reads"

step "stop"
stop_app
code="$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")"
[[ "${code}" == "0" ]] || fail "exit code ${code} after stop"

echo "combined map tests passed (${ARCH})"
