#!/usr/bin/env bash
# Checks on a real installation what the other tests cannot reach: the AppArmor
# profiles and the RTL-SDR stick.
#
# Run it as root on the Home Assistant host, where the Docker socket is: for
# example in the "Advanced SSH & Web Terminal" app with protection mode off, or
# pipe it in from another machine:
#     ssh <host> 'sudo bash -s' < tests/device.sh
#     ssh <host> 'sudo bash -s -- --deny' < tests/device.sh
#
# Without arguments it only reads. With --deny it also starts a throw-away
# container (no network, removed afterwards) inside the decoder profile and
# tries what the decoder must not be able to do.
# Usage: tests/device.sh [--deny] [slug]      default slug: 367a24ff_piaware
# The checks are text that "check" evaluates later, so shellcheck cannot see
# which variables and functions they use
# shellcheck disable=SC2016,SC2034,SC2329
set -uo pipefail

DENY=0
if [[ "${1:-}" == "--deny" ]]; then
    DENY=1
    shift
fi
SLUG="${1:-367a24ff_piaware}"
APP="app_${SLUG}"
failed=0

ok() { echo "  ok    $1"; }
bad() { echo "  FAIL  $1"; failed=1; }
check() { if eval "$2" >/dev/null 2>&1; then ok "$1"; else bad "$1"; fi; }
in_app() { docker exec "${APP}" "$@"; }

echo "== container ${APP}"
check "the container runs" '[[ "$(docker inspect -f "{{.State.Running}}" "${APP}")" == "true" ]]'
check "it runs under its own AppArmor profile" \
    '[[ "$(docker inspect -f "{{.AppArmorProfile}}" "${APP}")" == "${SLUG}" ]]'
check "it is not privileged" '[[ "$(docker inspect -f "{{.HostConfig.Privileged}}" "${APP}")" == "false" ]]'
check "no port is published on the host" \
    '[[ -z "$(docker inspect -f "{{range \$p, \$b := .NetworkSettings.Ports}}{{if \$b}}{{\$p}} {{end}}{{end}}" "${APP}")" ]]'

echo "== processes"
# name uid capabilities no-new-privileges profile, for each service process
table="$(in_app bash -c '
    for d in /proc/[0-9]*; do
        line="$(tr "\0" " " < "$d/cmdline" 2>/dev/null)"
        case "${line}" in
            /usr/bin/dump1090-fa*/tmp/combined*) name=mapdecoder ;;
            /usr/bin/dump1090-fa*) name=decoder ;;
            /usr/bin/piaware*) name=piaware ;;
            /usr/sbin/lighttpd*) name=lighttpd ;;
            /usr/sbin/collectd*) name=collectd ;;
            *piaware-app/relay-service\ map*) name=maprelays ;;
            *piaware-app/monitor*) name=monitor ;;
            *piaware-app/graphs-save*) name=graphssave ;;
            *) continue ;;
        esac
        echo "${name} $(awk "/^Uid:/{print \$2}" "$d/status") $(awk "/^CapEff:/{print \$2}" "$d/status")" \
            "$(awk "/^NoNewPrivs:/{print \$2}" "$d/status") $(cat "$d/attr/current")"
    done')"
row() { awk -v name="$1" '$1 == name' <<<"${table}" | head -n 1; }
receiver="$(in_app jq -r '.receiver_type // "rtlsdr"' /data/options.json)"
check "the decoder is in the child profile, enforced" '[[ "$(row decoder)" == *" ${SLUG}//decoder (enforce)" ]]'
check "the decoder has no capabilities" '[[ "$(row decoder | cut -d" " -f3)" == "0000000000000000" ]]'
check "the decoder is not root, with a stick or without" '[[ -n "$(row decoder)" && "$(row decoder | cut -d" " -f2)" != "0" ]]'
check "the decoder cannot gain privileges" '[[ "$(row decoder | cut -d" " -f4)" == "1" ]]'
check "the map decoder is in the child profile, enforced" \
    '[[ "$(row mapdecoder)" == *" ${SLUG}//decoder (enforce)" ]]'
check "the map decoder is not root and has no capabilities" \
    '[[ "$(row mapdecoder | cut -d" " -f2)" != "0" && "$(row mapdecoder | cut -d" " -f3)" == "0000000000000000" ]]'
check "the map decoder listens on 127.0.0.1 only" \
    '[[ "$(in_app grep -c -i "^ *[0-9]*: 0100007F:791C .* 0A " /proc/net/tcp)" == "1" && "$(in_app grep -c -i "^ *[0-9]*: 00000000:791C " /proc/net/tcp)" == "0" ]]'
check "piaware is not root and has no capabilities" \
    '[[ "$(row piaware | cut -d" " -f2)" != "0" && "$(row piaware | cut -d" " -f3)" == "0000000000000000" ]]'
check "piaware is in the main profile, enforced" '[[ "$(row piaware)" == *" ${SLUG} (enforce)" ]]'
check "the web server is not root" '[[ "$(row lighttpd | cut -d" " -f2)" != "0" ]]'
for name in maprelays monitor graphssave; do
    check "${name} is not root and has no capabilities" \
        '[[ -n "$(row "${name}")" && "$(row "${name}" | cut -d" " -f2)" != "0" && "$(row "${name}" | cut -d" " -f3)" == "0000000000000000" ]]'
done
# Every process that is not root: no capability in use or in reach, and
# no-new-privileges
loose="$(in_app bash -c '
    for d in /proc/[0-9]*; do
        [[ "$(awk "/^Uid:/{print \$2}" "$d/status" 2>/dev/null)" =~ ^[1-9] ]] || continue
        if [[ "$(awk "/^CapEff:/{print \$2}" "$d/status")$(awk "/^CapBnd:/{print \$2}" "$d/status")" != "00000000000000000000000000000000" \
            || "$(awk "/^NoNewPrivs:/{print \$2}" "$d/status")" != "1" ]]; then
            tr "\0" " " < "$d/cmdline" | cut -c1-60; echo
        fi
    done' | grep . | sort -u || true)"
check "every service is without capabilities and cannot gain privileges${loose:+ (not: ${loose//$'\n'/; })}" '[[ -z "${loose}" ]]'
check "no program in the image has a setuid or setgid bit" \
    '[[ -z "$(in_app find / -xdev -type f -perm /6000 2>/dev/null)" ]]'
# The socket of the Supervisor gives administrator access to Home Assistant
# without a token. Only root may open it, and no service is root.
socket=/run/supervisor/api/supervisor.sock
if in_app test -S "${socket}"; then
    for user in dump1090 piaware www-data tar1090 graphs1090 nobody; do
        check "user ${user} cannot open the socket of the Supervisor" \
            '! in_app /usr/local/lib/piaware-app/as-user "${user}" curl -s -m 5 -o /dev/null --unix-socket "${socket}" http://supervisor/supervisor/ping'
    done
    check "the decoder, with the groups it runs with, cannot open the socket of the Supervisor" \
        '! in_app setpriv --reuid dump1090 --regid nogroup --groups "$(in_app bash -c "source /usr/local/lib/piaware-app/common.sh; usb_groups"),plugdev" curl -s -m 5 -o /dev/null --unix-socket "${socket}" http://supervisor/supervisor/ping'
else
    echo "  info  no socket of the Supervisor in this app"
fi
# Root outside the service manager (s6): nothing. Looked at twice: the health check of the container runs as root for a
# moment every half minute.
root_processes() {
    in_app bash -c '
        for d in /proc/[0-9]*; do
            [[ "$d" == "/proc/$$" ]] && continue
            [[ "$(awk "/^Uid:/{print \$2}" "$d/status" 2>/dev/null)" == "0" ]] || continue
            [[ "$(awk "/^PPid:/{print \$2}" "$d/status" 2>/dev/null)" == "$$" ]] && continue
            line="$(tr "\0" " " < "$d/cmdline" 2>/dev/null)"
            case "${line}" in
                "" | s6-* | /package/admin/* | /command/*) ;;
                /usr/bin/dump1090-fa*/tmp/combined*) echo "${line%% *} (map decoder)" ;;
                /usr/bin/dump1090-fa*) echo "${line%% *} (decoder)" ;;
                *) echo "${line}" | cut -c1-80 ;;
            esac
        done' _ "${receiver}" | sort -u
}
first_look="$(root_processes)"
sleep 3
roots="$(comm -12 <(echo "${first_look}") <(root_processes) | grep . || true)"
check "nothing else runs as root outside the service manager${roots:+ (found: ${roots//$'\n'/; })}" '[[ -z "${roots}" ]]'
# Every listening port is one that DOCS.md names. Not counted: the name server
# of Docker, which listens on 127.0.0.11 inside every container.
allowed="8080 8081 30002 30003 30005 30104 30105 30106 31004"
[[ "${receiver}" == "rtlsdr" ]] || allowed+=" 30004"
ports="$(in_app bash -c 'for f in tcp tcp6; do while read -r _ local _ state _; do
    [[ "${state}" == "0A" && "${local%:*}" != "0B00007F" ]] && echo "$((16#${local##*:}))"; done < "/proc/net/$f"; done | sort -un | tr "\n" " "')"
ports_documented() {
    local port
    [[ -n "${ports}" ]] || return 1
    for port in ${ports}; do
        [[ " ${allowed} " == *" ${port} "* ]] || return 1
    done
}
check "only documented ports listen (${ports% })" ports_documented

echo "== reception (${receiver})"
log="$(docker logs "${APP}" 2>&1)"
if [[ "${receiver}" == "rtlsdr" ]]; then
    check "the log shows that the stick was opened" 'grep -q "rtlsdr: using device" <<<"${log}"'
    check "the log has no USB error" '! grep -Eq "usb_claim_interface error|no supported devices" <<<"$(tail -n 200 <<<"${log}")"'
fi
check "/health answers ok" '[[ "$(in_app curl -s -m 5 localhost:8081/health | jq -r .status)" == "ok" ]]'
check "/health counts the messages of the last minute" \
    '[[ "$(in_app curl -s -m 5 localhost:8081/health | jq -r ".messages_last1min | type")" == "number" ]]'
check "the health check of the container passes" 'in_app /usr/local/bin/healthcheck'
components="$(in_app curl -s -m 5 localhost:8081/components)"
check "/components: the decoder, the map decoder and the history of the map are ok" \
    'jq -e ".decoder.status == \"ok\" and .map_decoder.status == \"ok\" and .history.status == \"ok\"" <<<"${components}"'
check "/components: every stream is connected ($(jq -r '.streams | length' <<<"${components}" 2>/dev/null))" \
    'jq -e "(.streams | length) >= 1 and ([.streams[].status] | unique) == [\"connected\"]" <<<"${components}"'
check "/components: the graphs are ok and their last save did not fail" \
    'jq -e ".graphs.status == \"ok\" and .graphs.last_save != \"failed\"" <<<"${components}"'
first="$(in_app curl -s -m 5 localhost:8081/data/aircraft.json | jq -r .messages)"
sleep 10
second="$(in_app curl -s -m 5 localhost:8081/data/aircraft.json | jq -r .messages)"
check "messages are coming in (${first} -> ${second} in 10 seconds)" '[[ "${second}" -gt "${first}" ]]'
status="$(in_app curl -s -m 5 localhost:8081/status.json)"
check "piaware is connected to FlightAware" '[[ "$(jq -r .piaware.status <<<"${status}")" == "green" ]]'
check "the radio is green" '[[ "$(jq -r .radio.status <<<"${status}")" == "green" ]]'
check "the map shows at least the aircraft of this receiver" \
    '[[ "$(in_app curl -s -m 5 localhost:8081/combined/data/aircraft.json | jq ".aircraft | length")" -ge "$(in_app curl -s -m 5 localhost:8081/data/aircraft.json | jq "[.aircraft[] | select(.seen < 15)] | length")" ]]'
check "tar1090 writes its history" '[[ -n "$(in_app find /tmp/tar1090 -name "chunk_*.gz" -mmin -5 | head -n 1)" ]]'
check "collectd is not root, has no capabilities and is in the main profile" \
    '[[ "$(row collectd | cut -d" " -f2)" != "0" && "$(row collectd | cut -d" " -f3)" == "0000000000000000" && "$(row collectd)" == *" ${SLUG} (enforce)" ]]'
check "the statistics are stored (at least 30 rrd files)" \
    '[[ "$(in_app find /tmp/collectd/localhost -name "*.rrd" | wc -l)" -ge 30 ]]'
check "a graph was drawn in the last ten minutes" \
    '[[ -n "$(in_app find /tmp/graphs1090 -name "*-2h.png" -mmin -10 | head -n 1)" ]]'
check "the temperature of the system is recorded" \
    'in_app test -s /tmp/collectd/localhost/table-localhost/gauge-cpu_temp.rrd'
# A map and graphs per extra receiver, when configured. Asked the way the
# ingress proxy does: from the Supervisor, on port 8080.
pages="$(in_app jq -r '.[] | "\(.id)"' /run/piaware-app/receivers.json 2>/dev/null | tr '\n' ' ')"
check "the list of receiver pages is readable" 'in_app jq -e "type == \"array\"" /run/piaware-app/receivers.json'
app_ip="$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "${APP}")"
ingress() { docker exec hassio_supervisor curl -s -m 8 "$@"; }
for number in ${pages}; do
    base="http://${app_ip}:8080/receiver/${number}"
    check "receiver ${number}: the map is the page of this app" \
        '[[ "$(ingress "${base}/tar1090/")" == *"<title>tar1090"* ]]'
    check "receiver ${number}: its aircraft are passed on as JSON, marked not to be run" \
        '[[ "$(ingress -o /dev/null -D - "${base}/tar1090/data/receiver.json" | tr -d "\r" | grep -i -c -E "^(HTTP/1.1 200 OK|content-type: application/json|content-security-policy: sandbox; default-src .none.|x-content-type-options: nosniff)$")" == "4" ]]'
    check "receiver ${number}: nothing else of that receiver is passed on" \
        '[[ "$(ingress -o /dev/null -w "%{http_code}" "${base}/")$(ingress -o /dev/null -w "%{http_code}" "${base}/graphs1090/graphs/")" == "404404" ]]'
    check "receiver ${number}: not on port 8081" \
        '[[ "$(in_app curl -s -o /dev/null -m 5 -w "%{http_code}" "localhost:8081/receiver/${number}/tar1090/")" == "404" ]]'
done
echo "  info  receivers with a map of their own: ${pages:-none}"
echo "  info  graphs stored in /data: $(in_app bash -c 'du -sh /data/graphs1090 2>/dev/null | cut -f1')"
echo "  info  last save of the graphs: $(jq -r '.graphs | if .last_save_time == null then .last_save else .last_save + ", " + (now - .last_save_time | floor | tostring) + " seconds ago" end' <<<"${components}" 2>/dev/null)"
echo "  info  MLAT: $(jq -r '.mlat.status + " - " + .mlat.message' <<<"${status}")"

if [[ "${DENY}" == "1" ]]; then
    echo "== what the decoder profile refuses (throw-away container)"
    image="$(docker inspect -f '{{.Config.Image}}' "${APP}")"
    # Each line: the answer the profile must give, a name, a command
    # The JSON directory is made by the app before the decoder starts; here a
    # tmpfs stands in for it, because the profile does not allow running mkdir
    result="$(docker run --rm --network none --tmpfs /tmp/dump1090-fa --tmpfs /tmp/combined --tmpfs /tmp/tar1090 \
        --security-opt "apparmor=${SLUG}//decoder" \
        --entrypoint /bin/bash "${image}" -c '
        try() {
            if eval "$3" 2>/dev/null; then got=allowed; else got=denied; fi
            if [[ "${got}" == "$1" ]]; then echo "  ok    $2: ${got}"; else echo "  FAIL  $2: ${got}, expected $1"; fi
        }
        try denied  "write in /run"                 "echo x > /run/x"
        try denied  "write in /data"                "echo x > /data/x"
        try denied  "write in /tmp"                 "echo x > /tmp/x"
        try denied  "write in /usr/local/lib"       "echo x > /usr/local/lib/x"
        try denied  "write /etc/piaware.conf"       "echo x >> /etc/piaware.conf"
        try denied  "read /etc/piaware.conf"        "read -r l < /etc/piaware.conf"
        try denied  "read /etc/shadow"              "read -r l < /etc/shadow"
        try denied  "read /data/options.json"       "read -r l < /data/options.json"
        try denied  "read the environment of pid 1" "read -r l < /proc/1/environ"
        try denied  "run curl"                      "/usr/bin/curl --version"
        try denied  "run cat"                       "/usr/bin/cat /etc/passwd"
        try denied  "run piaware-config"            "/usr/bin/piaware-config -showall"
        try denied  "run mkdir"                     "/usr/bin/mkdir /tmp/dump1090-fa/d"
        try allowed "read /etc/passwd"              "read -r l < /etc/passwd"
        try denied  "write the tar1090 directory"   "echo x > /tmp/tar1090/x"
        try allowed "write its JSON directory"      "echo x > /tmp/dump1090-fa/x"
        try allowed "write the map JSON directory"  "echo x > /tmp/combined/x"
        ' 2>&1)"
    echo "${result}"
    grep -q "^  ok " <<<"${result}" || bad "the throw-away container gave no result"
    ! grep -q "FAIL" <<<"${result}" || failed=1
fi

echo
if [[ "${failed}" == "0" ]]; then
    echo "device test passed"
else
    echo "device test FAILED"
fi
exit "${failed}"
