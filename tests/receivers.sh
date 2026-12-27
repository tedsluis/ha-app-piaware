#!/usr/bin/env bash
# The pages of the extra receivers: the web server passes receiver/<n>/ on to
# the web pages of extra source <n>, behind ingress only, and never sends the
# login of the visitor along. Without hardware and without internet.
# Usage: tests/receivers.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

OWN="${RUN_ID}-own"
WEB="${RUN_ID}-web"
OWN_IP=172.30.32.31
WEB_IP=172.30.32.41
GONE_IP=172.30.32.99
CLIENT_IP=172.30.32.20
INGRESS="http://${APP_IP}:8080"
DIRECT="http://${APP_IP}:8081"
SECRET="session-0123456789abcdef"

cleanup_receivers() {
    "${ENGINE}" rm -f "${OWN}" "${WEB}" >/dev/null 2>&1 || true
    cleanup
}
trap cleanup_receivers EXIT

# seconds <command...>: how long the command takes
seconds() {
    local start="${SECONDS}"
    "$@" >/dev/null
    echo $((SECONDS - start))
}

start_network
start_mock_supervisor
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"
start_beast_source "${OWN}" "${OWN_IP}" "30005=adsb:${FRAME_IDENT}"
start_web_receiver "${WEB}" "${WEB_IP}" 8000 roof.test

step "start with five extra sources"
# 1 an address, a name with HTML in it   2 no web_port   3 a host name and a path
# 4 nobody at that address               5 a host name that does not exist
# 6 the receiver of the app itself       7 the same as 1 and 2
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "external", "external_host": "${OWN_IP}",
 "extra_sources": [
  {"host": "${WEB_IP}", "name": "Roof <b>&\"x", "web_port": 8000},
  {"host": "${WEB_IP}", "name": "No pages"},
  {"host": "roof.test", "web_port": 8000, "web_path": "/skyaware/"},
  {"host": "${GONE_IP}", "name": "Gone", "web_port": 8000},
  {"host": "nowhere.invalid", "web_port": 8000},
  {"host": "${OWN_IP}", "name": "Own"}, {"host": "${WEB_IP}", "name": "Twice"}]}
JSON
start_app
wait_for_log "Starting the web server" 120
wait_for_log "Map: ${OWN_IP}:30005 is the receiver of this app; it is not added a second time" 30
wait_for_log "Map: ${WEB_IP}:30005 is in the list more than once; it is added once" 5
wait_for_log "Receiver pages: ${WEB_IP}:8000 is shown under receiver/1/" 5
wait_for_log "Receiver pages: roof.test:8000 is shown under receiver/3/" 5
wait_for_log "Receiver pages: the address of nowhere.invalid is not found" 5
for _ in $(seq 1 30); do
    [[ "$(http_code "${INGRESS_IP}" "${INGRESS}/")" == "200" ]] && break
    sleep 1
done

step "the list for the start page"
body="$(http_body "${INGRESS_IP}" "${INGRESS}/receivers.json")"
want='[{"id":1,"name":"Roof <b>&\"x","map":"receiver/1/","graphs":"receiver/1/graphs1090/"},{"id":3,"name":"Receiver 4","map":"receiver/3/skyaware/","graphs":"receiver/3/graphs1090/"},{"id":4,"name":"Gone","map":"receiver/4/","graphs":"receiver/4/graphs1090/"}]'
[[ "${body}" == "${want}" ]] || fail "receivers.json is '${body}'"
body="$(http_body "${INGRESS_IP}" "${INGRESS}/")"
[[ "${body}" == *'fetch("receivers.json"'* && "${body}" == *"link.textContent = text"* ]] \
    || fail "the start page does not read the list, or does not set the name as text"

step "the pages of the other receiver, behind ingress"
check_page() {
    local body
    body="$(http_body "${INGRESS_IP}" "${INGRESS}$1")"
    [[ "${body}" == *"$2"* ]] || fail "$1 gives '${body}', expected '$2'"
}
check_page /receiver/1/ "MAP PAGE"
check_page /receiver/1/graphs1090/ "GRAPHS PAGE"
check_page "/receiver/1/?icao=4840d6" "MAP PAGE"
check_page /receiver/3/skyaware/ "SKYAWARE PAGE"
check_page /receiver/3/graphs1090/ "GRAPHS PAGE"
for item in "/receiver/1/nothing:404" "/receiver/2/:404" "/receiver/5/:404" "/receiver/9/:404" "/receiver/:404"; do
    code="$(http_code "${INGRESS_IP}" "${INGRESS}${item%:*}")"
    [[ "${code}" == "${item##*:}" ]] || fail "${item%:*} gives ${code}, expected ${item##*:}"
done
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/graphs1090/" -I)"
[[ "${code}" == "200" ]] || fail "HEAD on the graphs page gives ${code}"
grep -q '^GET /graphs1090/ ' "${WORK}/web-${WEB}/requests.log" \
    || fail "the other receiver did not get the path without the prefix"
! grep -q 'receiver/' "${WORK}/web-${WEB}/requests.log" || fail "the prefix reached the other receiver"

step "the login of the visitor and what Home Assistant adds do not go to the other receiver"
# Every header carries the marker; none of the values may arrive. The names
# are those the Supervisor, Core and a browser add to an ingress request.
leak_headers=()
for header in "Cookie: ingress_session=${SECRET}" "Authorization: Bearer ${SECRET}" \
    "Proxy-Authorization: Basic ${SECRET}" "X-Remote-User-Id: ${SECRET}" "X-Remote-User-Name: ${SECRET}" \
    "X-Remote-User-Display-Name: ${SECRET}" "X-Remote-User-Groups: ${SECRET}" \
    "X-Ingress-Path: /api/hassio_ingress/${SECRET}" "X-Forwarded-Prefix: /api/hassio_ingress/${SECRET}" \
    "X-Forwarded-Host: ${SECRET}.example" "X-Forwarded-For: 203.0.113.7" "X-Forwarded-Proto: https" \
    "X-Hass-Source: core.ingress" "Referer: https://${SECRET}.example/api/hassio_ingress/x/" \
    "Origin: https://${SECRET}.example" "Host: ${SECRET}.example:8123"; do
    leak_headers+=(-H "${header}")
done
body="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
    --entrypoint curl "${IMAGE}" -s -m 10 "${leak_headers[@]}" "${INGRESS}/receiver/1/headers")"
[[ "${body}" == *"Host:"* ]] || fail "/receiver/1/headers gives '${body}'"
! grep -qi -E "${SECRET}|203\.0\.113\.7|core\.ingress|^cookie:|^authorization:" <<<"${body}" \
    || fail "the other receiver saw: ${body}"
# Only these header names may arrive: those of the client itself and the three
# the web server of the app adds (they name the Supervisor and the app)
names="$(awk -F: 'NF > 1 { print tolower($1) }' <<<"${body}" | sort -u | tr '\n' ' ')"
for name in ${names}; do
    case "${name}" in
        host | user-agent | accept | connection | x-forwarded-for | x-host | x-forwarded-host | x-forwarded-proto) ;;
        *) fail "header '${name}' reached the other receiver: ${body}" ;;
    esac
done
grep -qi "^x-forwarded-for: ${INGRESS_IP}\$" <<<"${body//$'\r'/}" || fail "X-Forwarded-For is not the ingress proxy: ${body}"
! grep -qi -E "${SECRET}|^cookie:|^authorization:" "${WORK}/web-${WEB}/requests.log" \
    || fail "a cookie or Authorization header reached the other receiver"

step "only behind ingress, and only for reading"
for item in "${DIRECT}/receiver/1/:404" "${DIRECT}/receivers.json:404" "${DIRECT}/:200"; do
    code="$(http_code "${CLIENT_IP}" "${item%:*}")"
    [[ "${code}" == "${item##*:}" ]] || fail "${item%:*} gives ${code}, expected ${item##*:}"
done
code="$(http_code "${CLIENT_IP}" "${INGRESS}/receiver/1/")"
[[ "${code}" == "403" ]] || fail "ingress from another address gives ${code} for a receiver page"
before="$(wc -l < "${WORK}/web-${WEB}/requests.log")"
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/" -X POST -d x=1)"
[[ "${code}" == "403" ]] || fail "POST to a receiver page gives ${code}"
[[ "$(wc -l < "${WORK}/web-${WEB}/requests.log")" == "${before}" ]] || fail "a POST reached the other receiver"

step "a receiver that does not answer gives an error soon and holds nothing up"
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/4/")"
[[ "${code}" =~ ^50[234]$ ]] || fail "an unreachable receiver gives ${code}"
took="$(seconds http_code "${INGRESS_IP}" "${INGRESS}/receiver/4/")"
[[ "${took}" -le 9 ]] || fail "an unreachable receiver takes ${took} seconds"
"${ENGINE}" run -d --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
    --entrypoint curl "${IMAGE}" -s -o /dev/null -m 10 "${INGRESS}/receiver/4/" >/dev/null
took="$(seconds http_code "${CLIENT_IP}" "${DIRECT}/data/aircraft.json")"
[[ "${took}" -le 3 ]] || fail "the app's own page takes ${took} seconds while a receiver does not answer"
"${ENGINE}" stop -t 1 "${WEB}" >/dev/null
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/")"
[[ "${code}" =~ ^50[234]$ ]] || fail "a stopped receiver gives ${code}"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/tar1090/")" == "200" ]] || fail "tar1090 fails while a receiver is down"

step "the web server is still an ordinary user, nothing secret in the log"
[[ "$(process_user '/usr/sbin/lighttpd')" == "www-data" ]] || fail "lighttpd runs as $(process_user '/usr/sbin/lighttpd')"
! logged "${SECRET}" || fail "the log contains the session of the visitor"
no_secrets_in_log

step "without web_port nothing is passed on"
cat > "${DATA}/options.json" <<JSON
{"receiver_type": "external", "external_host": "${OWN_IP}",
 "extra_sources": [{"host": "${WEB_IP}", "name": "No pages"}]}
JSON
start_app
wait_for_log "Starting the web server" 120
for _ in $(seq 1 30); do
    [[ "$(http_code "${INGRESS_IP}" "${INGRESS}/")" == "200" ]] && break
    sleep 1
done
body="$(http_body "${INGRESS_IP}" "${INGRESS}/receivers.json")"
[[ "${body}" == "[]" ]] || fail "receivers.json without web_port is '${body}'"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/")" == "404" ]] || fail "receiver/1/ exists without web_port"
! logged "Receiver pages" || fail "the log mentions receiver pages without web_port"

echo "receiver page tests passed (${ARCH})"
