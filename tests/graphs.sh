#!/usr/bin/env bash
# The graphs: collectd stores the statistics of the receiving decoder, graphs1090
# draws them, and the database survives a restart and a new container. Without
# hardware. Usage: tests/graphs.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

OWN="${RUN_ID}-own"
OWN_IP=172.30.32.31
CLIENT_IP=172.30.32.20
BASE="http://${APP_IP}:8081"
GRAPH="graphs1090/graphs/dump1090-localhost-aircraft-2h.png"

cleanup_sources() {
    "${ENGINE}" rm -f "${OWN}" >/dev/null 2>&1 || true
    cleanup
}
trap cleanup_sources EXIT

# wait_until <seconds> <description> <command...>
wait_until() {
    local deadline=$((SECONDS + $1)) what="$2"
    shift 2
    until "$@" >/dev/null 2>&1; do
        ((SECONDS < deadline)) || fail "timed out waiting for: ${what}"
        sleep 5
    done
}
rrd_count() { app_exec find /tmp/collectd/localhost -name '*.rrd' | wc -l; }
has_rrd() { app_exec test -s /tmp/collectd/localhost/dump1090-localhost/dump1090_aircraft-recent.rrd; }
graph_drawn() { [[ "$(http_code "${CLIENT_IP}" "${BASE}/${GRAPH}")" == "200" ]]; }
# last_value: the most recent number of aircraft that collectd stored
last_value() {
    app_exec rrdtool lastupdate /tmp/collectd/localhost/dump1090-localhost/dump1090_aircraft-recent.rrd \
        | awk 'END { print $2 + 0 }'
}
stored_aircraft() { [[ "$(last_value)" -ge 1 ]]; }
# in_history: a finished minute of the last quarter of an hour holds an aircraft
in_history() {
    app_exec rrdtool fetch /tmp/collectd/localhost/dump1090-localhost/dump1090_aircraft-recent.rrd MAX -s -900 \
        | awk '$2 ~ /^[0-9]/ && $2 + 0 > 0 { found = 1 } END { exit !found }'
}

start_network
start_mock_supervisor
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"
start_beast_source "${OWN}" "${OWN_IP}" "30005=adsb:${FRAME_IDENT}"
echo "{\"receiver_type\": \"external\", \"external_host\": \"${OWN_IP}\"}" > "${DATA}/options.json"

step "first start: empty graphs, statistics are collected"
start_app
wait_for_log "Starting collectd" 90
wait_for_log "Graphs: no stored statistics, starting with empty graphs" 60
wait_for_log "Starting graphs1090" 60
wait_until 240 "the database of the aircraft counts" has_rrd
wait_until 240 "collectd stores an aircraft of the receiving decoder" stored_aircraft
[[ "$(rrd_count)" -ge 30 ]] || fail "only $(rrd_count) rrd files"

step "the graphs are drawn and served"
wait_until 600 "the first graph" graph_drawn
size="$(http_body "${CLIENT_IP}" "${BASE}/${GRAPH}" | wc -c)"
[[ "${size}" -gt 5000 ]] || fail "the graph is only ${size} bytes"
[[ "$(http_code "${CLIENT_IP}" "${BASE}/graphs1090/")" == "200" ]] || fail "the page of the graphs"
[[ "$(http_code "${CLIENT_IP}" "${BASE}/graphs1090/graphs.js")" == "200" ]] || fail "the script of the page"
grep -q 'href="graphs1090/"' <<<"$(http_body "${CLIENT_IP}" "${BASE}/")" || fail "the start page has no link to the graphs"
[[ "$(http_code 172.30.32.2 "http://${APP_IP}:8080/${GRAPH}")" == "200" ]] || fail "the graph through ingress"

step "/components: the graphs are fresh, nothing was saved yet"
wait_for_component '.graphs.status == "ok" and .graphs.statistics_age >= 0 and .graphs.statistics_age < 300
    and .graphs.drawn_age >= 0 and .graphs.last_save == "none" and .graphs.last_save_time == null' 120

step "the services run as their own user, the database is private"
[[ "$(process_user '(/usr/bin/qemu[^ ]* )?/usr/sbin/collectd')" == "graphs1090" ]] || fail "collectd runs as $(process_user '(/usr/bin/qemu[^ ]* )?/usr/sbin/collectd')"
[[ "$(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save')" == "graphs1090" ]] \
    || fail "graphs-save runs as $(process_user '(/usr/bin/|/bin/)?bash /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save')"
[[ "$(process_user '(/usr/bin/qemu[^ ]* )?/bin/bash /usr/share/graphs1090/service-graphs1090.sh')" == "graphs1090" ]] || fail "graphs1090 runs as $(process_user '(/usr/bin/qemu[^ ]* )?/bin/bash /usr/share/graphs1090/service-graphs1090.sh')"
[[ "$(app_exec stat -c '%U %a' /data/graphs1090)" == "graphs1090 700" ]] || fail "/data/graphs1090: $(app_exec stat -c '%U %a' /data/graphs1090)"
app_exec /usr/local/lib/piaware-app/as-user graphs1090 test ! -r /data/piaware/feeder_id || fail "the user of the graphs can read the feeder ID"
app_exec /usr/local/lib/piaware-app/as-user graphs1090 test ! -w /usr/local/share/graphs1090/graphs1090.sh || fail "the scripts are writable"

step "the aircraft database of tar1090 is served compressed"
folder="$(http_body "${CLIENT_IP}" "${BASE}/tar1090/" | sed -n 's/.*let databaseFolder = "\(db-[0-9a-f]*\)".*/\1/p')"
[[ -n "${folder}" ]] || fail "the tar1090 page names no database folder"
headers="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
    --entrypoint /usr/bin/curl "${IMAGE}" -s -o /dev/null -D - "${BASE}/tar1090/${folder}/ranges.js")"
grep -qi '^HTTP/[0-9.]* 200' <<<"${headers}" || fail "the database file: ${headers}"
grep -qi '^content-encoding: gzip' <<<"${headers}" || fail "the database file is not marked as gzip: ${headers}"
"${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
    --entrypoint /usr/bin/curl "${IMAGE}" -s --compressed "${BASE}/tar1090/${folder}/ranges.js" | jq -e 'type == "object"' >/dev/null \
    || fail "the database file does not unpack to JSON"

step "a stop writes the database to /data, the next container continues with it"
wait_until 240 "a finished minute with an aircraft in the database" in_history
stop_app
[[ "$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")" == "0" ]] || fail "exit code after stop"
start_app
wait_for_log "Graphs: continuing with the statistics stored in /data/graphs1090" 120
[[ "$(app_exec stat -c '%U' /data/graphs1090/localhost.tar.gz)" == "graphs1090" ]] || fail "owner of the stored database"
wait_until 60 "the restored database" has_rrd
in_history || fail "the restored database lost the minutes of before the stop"
# The save of the stop is what /components shows after the start
wait_for_component '.graphs.last_save == "ok" and (.graphs.last_save_time | type) == "number"
    and (now - .graphs.last_save_time) < 600' 30
[[ "$(app_exec stat -c '%U %a' /run/piaware-app/components/graphs)" == "graphs1090 755" ]] \
    || fail "the folder with the result of the save: $(app_exec stat -c '%U %a' /run/piaware-app/components/graphs)"
[[ "$(app_exec stat -c '%U %a' /run/piaware-app/components/relay)" == "nobody 755" ]] \
    || fail "the folder with the state of the relays: $(app_exec stat -c '%U %a' /run/piaware-app/components/relay)"

step "a damaged stored database is not overwritten"
stop_app
app_data() { "${ENGINE}" run --rm --platform "linux/${ARCH}" --network none -v "${DATA}:/data:z" --entrypoint /bin/bash "${IMAGE}" -c "$1"; }
app_data 'head -c 100000 /dev/urandom > /data/graphs1090/localhost.tar.gz; rm -f /data/graphs1090/auto-backup-*'
before="$(app_data 'sha256sum < /data/graphs1090/localhost.tar.gz')"
start_app
wait_for_log "Graphs: the stored statistics in /data/graphs1090 cannot be read" 120
wait_for_log "Starting the web server" 60
sleep 20
app_running || fail "the app stopped because of the damaged database"
[[ "$(http_code "${CLIENT_IP}" "${BASE}/health")" == "200" ]] || fail "/health with a damaged database"
# collectd is failing here: the stop must not wait for its pause
started=${SECONDS}
stop_app
((SECONDS - started < 20)) || fail "the stop took $((SECONDS - started)) seconds with a failing collectd"
[[ "$("${ENGINE}" inspect -f '{{.State.ExitCode}}' "${APP}")" == "0" ]] || fail "exit code after a stop with a failing collectd"
[[ "$(app_data 'sha256sum < /data/graphs1090/localhost.tar.gz')" == "${before}" ]] || fail "the damaged database was overwritten"
logged "Graphs: nothing saved at this stop" || fail "the stop does not say that nothing was saved"

step "after three attempts the damaged database is set aside and the graphs start empty"
start_app
wait_for_log "cannot be read (attempt 1 of 3)" 120
wait_for_log "cannot be read (attempt 3 of 3)" 200
wait_for_log "Graphs: the stored statistics are set aside and the graphs start empty" 10
wait_for_log "Graphs: localhost.tar.gz is kept as localhost.tar.gz.unreadable-" 10
wait_for_log "Graphs: no stored statistics, starting with empty graphs" 30
wait_until 240 "the database of the aircraft counts, after the damaged one was set aside" has_rrd
kept="$(app_exec bash -c 'ls /data/graphs1090/localhost.tar.gz.unreadable-*')"
[[ "$(app_exec sha256sum "${kept}" | cut -d' ' -f1)" == "${before%% *}" ]] || fail "the file that was set aside is not the damaged database"
[[ "$(app_exec stat -c '%U' "${kept}")" == "graphs1090" ]] || fail "owner of the file that was set aside"
stop_app
# The stop wrote a new, readable database next to it
app_data 'tar -tzf /data/graphs1090/localhost.tar.gz >/dev/null' || fail "no readable database after the stop"

step "a last save that fails is said in the log"
# The real finish script of collectd with a stand-in for the writer of
# graphs1090 that fails the way it does on a full disk
# shellcheck disable=SC2016  # the script below must expand inside the container
out="$("${ENGINE}" run --rm --network none --platform "linux/${ARCH}" --tmpfs /tmp \
    --entrypoint /bin/bash "${IMAGE}" -c '
    printf "%s\n" "#!/bin/bash" "echo writing DB" "echo FATAL: writeback failed" "exit 1" \
        > /usr/local/share/graphs1090/writeback.sh
    /usr/bin/bashio /etc/s6-overlay/s6-rc.d/collectd/finish 0 0
    echo "exit $?"' 2>&1)"
[[ "${out}" == *"Graphs: the statistics could not be saved to /data/graphs1090: FATAL: writeback failed"* ]] \
    || fail "a failed last save is not in the log: ${out}"
[[ "${out}" == *"exit 0" ]] || fail "the finish script fails with a failed save: ${out}"

step "a stop of the hourly save waits for a write that is under way"
# The real script with a slow stand-in for the writer of graphs1090: a stop in
# the middle of a write must let it finish, so that two writers never overlap
# shellcheck disable=SC2016  # the script below must expand inside the container
out="$("${ENGINE}" run --rm --network none --platform "linux/${ARCH}" --tmpfs /tmp \
    -e GRAPHS_SAVE_EVERY=1 --entrypoint /bin/bash "${IMAGE}" -c '
    mkdir -p /tmp/graphs1090-cache /run/piaware-app/components/graphs
    printf "%s\n" "#!/bin/bash" "echo begin >> /tmp/writer.log" "sleep 4" "echo end >> /tmp/writer.log" \
        > /usr/local/share/graphs1090/writeback.sh
    /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save &
    pid=$!
    until grep -q begin /tmp/writer.log 2>/dev/null; do sleep 0.2; done
    kill -TERM "${pid}"
    wait "${pid}"
    echo "exit $? $(tr "\n" " " < /tmp/writer.log)$(cut -d" " -f1 /run/piaware-app/components/graphs/save)"' 2>&1 | tail -n 1)"
[[ "${out}" == "exit 0 begin end ok" ]] || fail "the stop did not wait for the write, or its result was not kept: ${out}"

step "an hourly save that fails is said in the log and in /components"
# shellcheck disable=SC2016  # the script below must expand inside the container
out="$("${ENGINE}" run --rm --network none --platform "linux/${ARCH}" --tmpfs /tmp \
    -e GRAPHS_SAVE_EVERY=1 --entrypoint /bin/bash "${IMAGE}" -c '
    mkdir -p /tmp/graphs1090-cache /run/piaware-app/components/graphs
    printf "%s\n" "#!/bin/bash" "echo FATAL: writeback failed" "exit 1" > /usr/local/share/graphs1090/writeback.sh
    /usr/bin/bashio /usr/local/lib/piaware-app/graphs-save &
    pid=$!
    for _ in $(seq 1 100); do [[ -s /run/piaware-app/components/graphs/save ]] && break; sleep 0.2; done
    sleep 1
    kill -TERM "${pid}"
    wait "${pid}"
    echo "exit $? $(cut -d" " -f1 /run/piaware-app/components/graphs/save)"' 2>&1)"
[[ "${out}" == *"Graphs: the statistics could not be saved to /data/graphs1090: FATAL: writeback failed"* ]] \
    || fail "a failed hourly save is not in the log: ${out}"
[[ "${out}" == *"exit 0 failed" ]] || fail "a failed hourly save is not kept for /components: ${out}"

step "nothing secret in the log"
no_secrets_in_log

echo "graphs tests passed (${ARCH})"
