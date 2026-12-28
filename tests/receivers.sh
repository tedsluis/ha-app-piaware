#!/usr/bin/env bash
# The pages of the extra receivers: under receiver/<n>/ the app shows its own
# map and graphs page with the data of extra source <n>. Only data is passed
# on, behind ingress only; no page and no script of the other receiver reaches
# the browser, and the login of the visitor never goes along.
# Without hardware and without internet. With a headless browser on the
# machine (and podman) the pages are opened for real; TESTS_BROWSER=required
# makes a missing browser an error.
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
GATE="${RUN_ID}-gate"
BROWSER="$(find_browser)"

cleanup_receivers() {
    "${ENGINE}" rm -f "${OWN}" "${WEB}" "${GATE}" >/dev/null 2>&1 || true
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

step "start with seven extra sources"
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
wait_for_log "Receiver pages: the data of ${WEB_IP}:8000 is shown under receiver/1/" 5
wait_for_log "Receiver pages: the data of roof.test:8000 is shown under receiver/3/" 5
wait_for_log "Receiver pages: the address of nowhere.invalid is not found" 5
for _ in $(seq 1 30); do
    [[ "$(http_code "${INGRESS_IP}" "${INGRESS}/")" == "200" ]] && break
    sleep 1
done

# header <url> [curl options]: the status line and the headers of the answer
header() {
    local url="$1"
    shift
    "${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
        --entrypoint curl "${IMAGE}" -s -m 10 -o /dev/null -D - "$@" "${url}" | tr -d '\r'
}
requests() { cat "${WORK}/web-${WEB}/requests.log" 2>/dev/null || true; }

step "the list for the start page"
body="$(http_body "${INGRESS_IP}" "${INGRESS}/receivers.json")"
want='[{"id":1,"name":"Roof <b>&\"x","map":"receiver/1/tar1090/","graphs":"receiver/1/graphs1090/"},{"id":3,"name":"Receiver 4","map":"receiver/3/tar1090/","graphs":"receiver/3/graphs1090/"},{"id":4,"name":"Gone","map":"receiver/4/tar1090/","graphs":"receiver/4/graphs1090/"}]'
[[ "${body}" == "${want}" ]] || fail "receivers.json is '${body}'"
body="$(http_body "${INGRESS_IP}" "${INGRESS}/")"
[[ "${body}" == *'fetch("receivers.json"'* && "${body}" == *"link.textContent = text"* ]] \
    || fail "the start page does not read the list, or does not set the name as text"

step "the pages are those of the app, the data is that of the other receiver"
check_page() {
    local body
    body="$(http_body "${INGRESS_IP}" "${INGRESS}$1")"
    [[ "${body}" == *"$2"* ]] || fail "$1 gives '${body:0:300}', expected '$2'"
    [[ "${body}" != *"of the stand-in"* || "$2" == *"of the stand-in"* ]] || fail "$1 is a page of the other receiver"
}
check_page /receiver/1/tar1090/ "<title>tar1090"
check_page "/receiver/1/tar1090/?icao=4840d6" "<title>tar1090"
check_page /receiver/1/graphs1090/ "graphs.js"
check_page /receiver/3/tar1090/ "<title>tar1090"
check_page /receiver/1/tar1090/data/aircraft.json "STANDIN1"
check_page /receiver/3/tar1090/data/aircraft.json "STANDIN1"
check_page /receiver/1/graphs1090/graphs/dump1090-localhost-aircraft-24h.png "PNG of the stand-in"
grep -q '^GET /data/aircraft.json ' <<<"$(requests)" || fail "the other receiver did not get /data/aircraft.json"
grep -q '^GET /skyaware/data/aircraft.json ' <<<"$(requests)" || fail "'web_path' is not used for the data"
! grep -q 'receiver/' <<<"$(requests)" || fail "the prefix reached the other receiver"
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/graphs1090/graphs/dump1090-localhost-aircraft-24h.png" -I)"
[[ "${code}" == "200" ]] || fail "HEAD on an image of the graphs gives ${code}"
# The files of the map of the app itself, also under the path of a receiver
# shellcheck disable=SC2016  # expanded inside the container
db="$(in_image 'basename "$(ls -d /usr/local/share/tar1090/html/db-*)"')"
headers="$(header "${INGRESS}/receiver/1/tar1090/${db}/icao_aircraft_types2.js")"
grep -qi '^content-encoding: gzip$' <<<"${headers}" || fail "the aircraft database under receiver/1/ is not sent as gzip: ${headers}"

step "nothing but data is passed on"
before="$(requests | grep -c '^GET ' || true)"
for path in /receiver/1/ /receiver/1/index.html /receiver/1/skyaware/ /receiver/3/skyaware/ /receiver/1/graphs1090/nothing \
    /receiver/1/graphs1090/graphs/ /receiver/1/graphs1090/graphs/a/b.png /receiver/1/graphs1090/graphs/page.html \
    /receiver/1/tar1090/data/../../ /receiver/1/tar1090/data/..%2f..%2f /receiver/1/tar1090/data/%2e%2e/%2e%2e/ \
    /receiver/2/tar1090/ /receiver/5/tar1090/ /receiver/9/tar1090/ /receiver/; do
    code="$(http_code "${INGRESS_IP}" "${INGRESS}${path}" --path-as-is)"
    [[ "${code}" =~ ^40[034]$ ]] || fail "${path} gives ${code}"
done
! grep -q -E '^GET (/|/graphs1090/|/skyaware/|/index\.html) ' <<<"$(requests)" \
    || fail "a page of the other receiver was asked for: $(requests | grep '^GET ' | sort -u | tr '\n' ' ')"
[[ "$(requests | grep -c '^GET ' || true)" == "${before}" ]] \
    || fail "a request outside data/, chunks/ and the images reached the other receiver: $(requests | grep '^GET ' | tail -n 3)"

step "an answer of the other receiver cannot be a page, set a cookie or send the browser elsewhere"
for item in "tar1090/data/evil.json:application/json" "tar1090/chunks/evil.gz:application/json" \
    "tar1090/data/evil.binCraft.zst:application/octet-stream" "tar1090/data/evil:application/octet-stream" \
    "tar1090/data/evil.html:application/octet-stream" "tar1090/data/evil.js:application/octet-stream" \
    "tar1090/data/evil.svg:application/octet-stream" "graphs1090/graphs/evil.png:image/png"; do
    headers="$(header "${INGRESS}/receiver/1/${item%:*}")"
    grep -q '^HTTP/1.1 200' <<<"${headers}" || fail "${item%:*} is not answered by the stand-in: ${headers}"
    [[ "$(grep -i '^content-type:' <<<"${headers}")" == "Content-Type: ${item##*:}" ]] \
        || fail "${item%:*} has $(grep -i '^content-type:' <<<"${headers}" | tr '\n' ' ')"
    grep -qi "^content-security-policy: sandbox; default-src 'none'\$" <<<"${headers}" || fail "${item%:*} has no sandbox: ${headers}"
    grep -qi '^x-content-type-options: nosniff$' <<<"${headers}" || fail "${item%:*} has no nosniff: ${headers}"
    ! grep -qi -E '^(set-cookie|service-worker-allowed|refresh|link|clear-site-data|strict-transport-security|location|content-disposition|access-control-[a-z-]+):' <<<"${headers}" \
        || fail "${item%:*} passes on a header of the other receiver: ${headers}"
done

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
    --entrypoint curl "${IMAGE}" -s -m 10 "${leak_headers[@]}" "${INGRESS}/receiver/1/tar1090/data/headers.json")"
[[ "${body}" == *"Host:"* ]] || fail "data/headers.json gives '${body}'"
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
! grep -qi -E "${SECRET}|^cookie:|^authorization:" <<<"$(requests)" \
    || fail "a cookie or Authorization header reached the other receiver"

step "only behind ingress, and only for reading"
for item in "${DIRECT}/receiver/1/tar1090/:404" "${DIRECT}/receiver/1/tar1090/data/aircraft.json:404" \
    "${DIRECT}/receiver/1/graphs1090/:404" "${DIRECT}/receivers.json:404" "${DIRECT}/:200"; do
    code="$(http_code "${CLIENT_IP}" "${item%:*}")"
    [[ "${code}" == "${item##*:}" ]] || fail "${item%:*} gives ${code}, expected ${item##*:}"
done
code="$(http_code "${CLIENT_IP}" "${INGRESS}/receiver/1/tar1090/data/aircraft.json")"
[[ "${code}" == "403" ]] || fail "ingress from another address gives ${code} for the data of a receiver"
before="$(requests | wc -l)"
for method in POST PUT DELETE OPTIONS; do
    code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/data/aircraft.json" -X "${method}" -d x=1)"
    [[ "${code}" == "403" ]] || fail "${method} to the data of a receiver gives ${code}"
done
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/data/aircraft.json" \
    -H "Connection: Upgrade" -H "Upgrade: websocket" -H "Sec-WebSocket-Version: 13" -H "Sec-WebSocket-Key: dGVzdA==")"
[[ "${code}" != "101" ]] || fail "a WebSocket is passed on to the other receiver"
[[ "$(requests | grep -c -i '^upgrade:' || true)" == "0" ]] || fail "an Upgrade header reached the other receiver"
[[ "$(requests | grep -c -E '^(POST|PUT|DELETE|OPTIONS) ' || true)" == "0" ]] || fail "a request that is not for reading reached the other receiver"
[[ "$(requests | wc -l)" -ge "${before}" ]] || fail "the request log shrank"

step "every answer says that the browser must keep to the type, also on port 8081"
for url in "${DIRECT}/" "${DIRECT}/data/aircraft.json" "${DIRECT}/tar1090/" "${DIRECT}/health"; do
    headers="$("${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
        --entrypoint curl "${IMAGE}" -s -m 10 -o /dev/null -D - "${url}" | tr -d '\r')"
    grep -qi '^x-content-type-options: nosniff$' <<<"${headers}" || fail "${url} has no nosniff: ${headers}"
    grep -qi '^referrer-policy: no-referrer$' <<<"${headers}" || fail "${url} has no Referrer-Policy: ${headers}"
done

step "the web server does not follow a link out of a folder that a service writes"
app_exec bash -c 'ln -s /etc/passwd /tmp/dump1090-fa/link.json'
code="$(http_code "${CLIENT_IP}" "${DIRECT}/data/link.json")"
app_exec rm -f /tmp/dump1090-fa/link.json
[[ "${code}" =~ ^40[34]$ ]] || fail "a link to /etc/passwd in the data folder gives ${code}"

step "an answer without end is not stored"
used() { app_exec bash -c 'du -sk /tmp 2>/dev/null | cut -f1'; }
before="$(used)"
"${ENGINE}" run --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
    --entrypoint curl "${IMAGE}" -s -o /dev/null -m 8 --limit-rate 20k \
    "${INGRESS}/receiver/1/tar1090/data/endless.json" || true
after="$(used)"
[[ $((after - before)) -lt 20000 ]] || fail "/tmp grew by $((after - before)) kB during an endless answer"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/tar1090/")" == "200" ]] || fail "tar1090 fails after an endless answer"

step "a receiver that does not answer gives an error soon and holds nothing up"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/4/tar1090/")" == "200" ]] || fail "the page for an unreachable receiver is missing"
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/4/tar1090/data/aircraft.json")"
[[ "${code}" =~ ^50[234]$ ]] || fail "an unreachable receiver gives ${code}"
took="$(seconds http_code "${INGRESS_IP}" "${INGRESS}/receiver/4/tar1090/data/aircraft.json")"
[[ "${took}" -le 9 ]] || fail "an unreachable receiver takes ${took} seconds"
"${ENGINE}" run -d --rm --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
    --entrypoint curl "${IMAGE}" -s -o /dev/null -m 10 "${INGRESS}/receiver/4/tar1090/data/aircraft.json" >/dev/null
took="$(seconds http_code "${CLIENT_IP}" "${DIRECT}/data/aircraft.json")"
[[ "${took}" -le 3 ]] || fail "the app's own page takes ${took} seconds while a receiver does not answer"
sleep 10

step "in a browser: the map of the app shows the aircraft of the other receiver, and nothing of that receiver runs"
if [[ -z "${BROWSER}" ]]; then
    [[ "${TESTS_BROWSER:-}" != "required" ]] || fail "no headless browser found (google-chrome or chromium, with podman)"
    echo "    skipped: no headless browser on this machine"
else
    # The browser takes the place of the ingress proxy: the only address that
    # may use port 8080
    "${ENGINE}" run -d --name "${GATE}" --platform "linux/${ARCH}" --network "${NETWORK}:ip=${INGRESS_IP}" \
        --stop-timeout 1 --entrypoint sleep "${IMAGE}" infinity >/dev/null
    browse "${GATE}" map "${INGRESS}/receiver/1/tar1090/"
    [[ "$(page_title map)" == tar1090* ]] || fail "the map has the title '$(page_title map)'"
    total="$(grep -o 'id="dump1090_total_ac"[^<]*' "${WORK}/map.html" | sed 's/.*>//')"
    [[ "${total}" == "3" ]] || fail "the map shows '${total}' aircraft, expected the 3 of the stand-in"
    grep -q 'STANDIN1' "${WORK}/map.html" || fail "the map does not show the flight of the stand-in"
    # One aircraft has HTML with a script in every text field
    ! grep -q -i '<img src="x" onerror' "${WORK}/map.html" || fail "text of the other receiver became HTML in the map"
    for item in "data:tar1090/data/evil.json" "chunk:tar1090/chunks/evil.gz" "binary:tar1090/data/evil" \
        "html:tar1090/data/evil.html" "image:graphs1090/graphs/evil.png"; do
        browse "${GATE}" "evil-${item%%:*}" "${INGRESS}/receiver/1/${item#*:}"
        # An answer of the type "application/octet-stream" is offered as a
        # download and leaves an empty page
        [[ -s "${WORK}/evil-${item%%:*}.html" || "${item%%:*}" =~ ^(binary|html)$ ]] \
            || fail "the browser gave nothing for ${item#*:}"
        [[ "$(page_title "evil-${item%%:*}")" != *SCRIPT-RAN* ]] || fail "a script of the other receiver ran (${item#*:})"
    done
    # The same script does run when it is a page of its own: the check works
    "${ENGINE}" run -d --name "${GATE}-direct" --platform "linux/${ARCH}" --network "${NETWORK}:ip=${CLIENT_IP}" \
        --stop-timeout 1 --entrypoint sleep "${IMAGE}" infinity >/dev/null
    browse "${GATE}-direct" control "http://${WEB_IP}:8000/"
    "${ENGINE}" rm -f "${GATE}-direct" >/dev/null
    [[ "$(page_title control)" == *SCRIPT-RAN* ]] || fail "the control failed: the script of the stand-in does not run on its own page either"
    browse "${GATE}" start "${INGRESS}/"
    grep -q 'data-page="receiver-1"' "${WORK}/start.html" || fail "the start page has no tab for receiver 1"
    grep -q 'data-page="receiver-1-graphs"' "${WORK}/start.html" || fail "the start page has no graphs tab for receiver 1"
    ! grep -q 'data-page="receiver-4-graphs"' "${WORK}/start.html" || fail "a graphs tab for a receiver that does not answer"
    grep -q 'Roof &lt;b&gt;&amp;"x' "${WORK}/start.html" || fail "the name of the receiver is not shown as text"
    "${ENGINE}" rm -f "${GATE}" >/dev/null
fi

step "a stopped receiver gives an error, the pages of the app stay"
"${ENGINE}" stop -t 1 "${WEB}" >/dev/null
code="$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/data/aircraft.json")"
[[ "${code}" =~ ^50[234]$ ]] || fail "a stopped receiver gives ${code}"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/")" == "200" ]] || fail "the page of a stopped receiver is missing"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/tar1090/")" == "200" ]] || fail "tar1090 fails while a receiver is down"

step "an address of this machine, Home Assistant or the Supervisor gets no pages"
for address in 127.0.0.1 127.8.8.8 0.0.0.0 169.254.1.1 172.30.32.1 172.30.32.2 ::1 :: fe80::1 ::ffff:127.0.0.1; do
    [[ "$(in_image "source /usr/local/lib/piaware-app/common.sh; page_address '${address}' && echo yes || echo no")" == "no" ]] \
        || fail "${address} may be used for receiver pages"
done
for address in 192.168.1.20 172.30.33.5 10.0.0.1 2001:db8::1 fd00::1; do
    [[ "$(in_image "source /usr/local/lib/piaware-app/common.sh; page_address '${address}' && echo yes || echo no")" == "yes" ]] \
        || fail "${address} may not be used for receiver pages"
done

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
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/")" == "404" ]] || fail "receiver/1/tar1090/ exists without web_port"
[[ "$(http_code "${INGRESS_IP}" "${INGRESS}/receiver/1/tar1090/data/aircraft.json")" == "404" ]] || fail "data of receiver 1 is passed on without web_port"
! logged "Receiver pages" || fail "the log mentions receiver pages without web_port"

echo "receiver page tests passed (${ARCH})"
