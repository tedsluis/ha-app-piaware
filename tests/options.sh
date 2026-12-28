#!/usr/bin/env bash
# Tests for the option validation, without hardware.
# Usage: tests/options.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

CASES="${WORK}/cases"
mkdir -p "${CASES}"

# case <ok|bad|skip> <name> <json> [expected text]
#   ok    accepted, and every extra source is used
#   bad   stops the app; the text is in the error
#   skip  accepted, but an extra source is left out: "<number> <reason>"
count=0
case_file() {
    count=$((count + 1))
    local file
    file="$(printf '%s/%02d-%s-%s' "${CASES}" "${count}" "$1" "$2")"
    printf '%s\n' "$3" > "${file}.json"
    printf '%s\n' "${4:-}" > "${file}.expect"
}

case_file ok defaults '{"receiver_type":"rtlsdr","gain":"autogain","ppm":0,"allow_mlat":true,"mlat_results":true,"json_location_accuracy":1,"log_level":"info"}'
case_file ok empty-object '{}'
case_file ok optional-null '{"feeder_id":null,"latitude":null,"longitude":null,"device_serial":null}'
case_file ok optional-empty '{"feeder_id":"","device_serial":"","external_host":""}'
case_file ok everything "{\"feeder_id\":\"${TEST_FEEDER_ID}\",\"latitude\":52.1,\"longitude\":4.3,\"receiver_type\":\"rtlsdr\",\"device_serial\":\"00000001\",\"gain\":\"40.2\",\"ppm\":-3,\"allow_mlat\":false,\"mlat_results\":false,\"json_location_accuracy\":2,\"log_level\":\"debug\"}"
case_file ok external '{"receiver_type":"external","external_host":"radio.example.org","external_port":30005}'
case_file ok external-ipv6 '{"receiver_type":"external","external_host":"2001:db8::1"}'
case_file bad external-host-with-port '{"receiver_type":"external","external_host":"192.0.2.1:30005"}' "'external_host'"
case_file bad external-host-colon '{"receiver_type":"external","external_host":"radio.example.org:1"}' "'external_host'"
case_file ok external-default-port '{"receiver_type":"external","external_host":"192.0.2.1"}'
case_file ok gain-max '{"gain":"max"}'
case_file ok extreme-position '{"latitude":-90,"longitude":180}'
case_file bad not-json 'this is not json' "not valid JSON"
case_file bad receiver-type '{"receiver_type":"nonsense"}' "'receiver_type'"
case_file bad external-no-host '{"receiver_type":"external"}' "'external_host' is empty"
case_file bad external-bad-host '{"receiver_type":"external","external_host":"bad host;rm"}' "'external_host'"
case_file bad external-bad-port '{"receiver_type":"external","external_host":"h","external_port":70000}' "'external_port'"
case_file bad feeder-id '{"feeder_id":"1234"}' "'feeder_id'"
case_file bad latitude-only '{"latitude":52.1}' "must both be filled in"
case_file bad longitude-only '{"longitude":4.3}' "must both be filled in"
case_file bad latitude-range '{"latitude":91,"longitude":4}' "'latitude'"
case_file bad longitude-range '{"latitude":52,"longitude":181}' "'longitude'"
case_file bad latitude-text '{"latitude":"north","longitude":4}' "'latitude'"
case_file bad gain '{"gain":"loud"}' "'gain'"
case_file bad ppm-range '{"ppm":500}' "'ppm'"
case_file bad ppm-fraction '{"ppm":1.5}' "'ppm'"
case_file bad mlat '{"allow_mlat":"maybe"}' "'allow_mlat'"
case_file bad accuracy '{"json_location_accuracy":3}' "'json_location_accuracy'"
case_file bad log-level '{"log_level":"loud"}' "'log_level'"
case_file ok sources-empty '{"extra_sources":[]}'
case_file ok sources-null '{"extra_sources":null}'
case_file ok sources-one '{"extra_sources":[{"host":"192.0.2.9","port":30005,"mlat_port":30105}]}'
case_file ok sources-host-only '{"extra_sources":[{"host":"pi.example.org"}]}'
case_file ok sources-ipv6 '{"extra_sources":[{"host":"2001:db8::9","port":30005}]}'
case_file ok sources-two '{"extra_sources":[{"host":"a.example.org"},{"host":"b.example.org","mlat_port":31005}]}'
case_file bad sources-not-a-list '{"extra_sources":"192.0.2.9"}' "'extra_sources' must be a list"
case_file skip sources-string-entry '{"extra_sources":["192.0.2.9"]}' "1 it must have a 'host'"
case_file skip sources-no-host '{"extra_sources":[{"port":30005}]}' "1 it has no 'host'"
case_file skip sources-host-with-port '{"extra_sources":[{"host":"192.0.2.9:30005"}]}' "1 'host' is not a host name"
case_file skip sources-bad-host '{"extra_sources":[{"host":"a b;rm"}]}' "1 'host' is not a host name"
case_file skip sources-bad-port '{"extra_sources":[{"host":"h","port":0}]}' "1 'port' must be a number"
case_file skip sources-bad-mlat-port '{"extra_sources":[{"host":"h","mlat_port":"x"}]}' "1 'mlat_port' must be a number"
case_file skip sources-second-entry '{"extra_sources":[{"host":"h"},{"host":"i","port":70000}]}' "2 'port' must be a number"
case_file skip sources-localhost '{"extra_sources":[{"host":"localhost"}]}' "1 'host' is this app itself"
case_file skip sources-loopback '{"extra_sources":[{"host":"127.0.0.1"}]}' "1 'host' is this app itself"
case_file skip sources-loopback6 '{"extra_sources":[{"host":"::1"}]}' "1 'host' is this app itself"
case_file skip sources-too-many '{"extra_sources":[{"host":"a"},{"host":"b"},{"host":"c"},{"host":"d"},{"host":"e"},{"host":"f"},{"host":"g"},{"host":"h"},{"host":"i"}]}' "9 the list has more than 8 entries"
case_file ok pages '{"extra_sources":[{"host":"192.0.2.9","name":"Roof","web_port":8080}]}'
case_file ok pages-path '{"extra_sources":[{"host":"192.0.2.9","web_port":80,"web_path":"/skyaware/"}]}'
case_file ok pages-name-only '{"extra_sources":[{"host":"192.0.2.9","name":"Dak <b>"}]}'
case_file ok pages-null '{"extra_sources":[{"host":"192.0.2.9","name":null,"web_port":null,"web_path":null}]}'
case_file skip pages-bad-port '{"extra_sources":[{"host":"h","web_port":70000}]}' "1 'web_port' must be a number"
case_file skip pages-path-no-slash '{"extra_sources":[{"host":"h","web_port":80,"web_path":"skyaware"}]}' "1 'web_path' must be a path"
case_file skip pages-path-dots '{"extra_sources":[{"host":"h","web_port":80,"web_path":"/../etc/"}]}' "1 'web_path' must be a path"
case_file skip pages-path-quote '{"extra_sources":[{"host":"h","web_port":80,"web_path":"/a\"b/"}]}' "1 'web_path' must be a path"
case_file skip pages-path-no-port '{"extra_sources":[{"host":"h","web_path":"/skyaware/"}]}' "1 'web_path' needs 'web_port'"
case_file skip pages-long-name '{"extra_sources":[{"host":"h","name":"12345678901234567890123456789012345678901"}]}' "1 'name' is longer"
case_file skip pages-name-newline '{"extra_sources":[{"host":"h","name":"a\nb"}]}' "1 'name' must be text"
case_file skip pages-name-object '{"extra_sources":[{"host":"h","name":{"a":1}}]}' "1 'name' must be text"
case_file bad two-problems '{"gain":"loud","ppm":500}' "'ppm'"

# Addresses the web server or a relay cannot use, and the app itself
case_file bad external-self '{"receiver_type":"external","external_host":"localhost"}' "is this app itself"
case_file bad external-self-any '{"receiver_type":"external","external_host":"0.0.0.0"}' "is this app itself"
case_file bad external-octet '{"receiver_type":"external","external_host":"192.168.1.256"}' "'external_host'"
case_file bad external-option '{"receiver_type":"external","external_host":"--help"}' "'external_host'"
case_file skip extra-octet '{"extra_sources":[{"host":"192.168.1.256","web_port":8080}]}' "1 'host' is not a host name or address"
case_file skip extra-octets-long '{"extra_sources":[{"host":"192.168.1.500"}]}' "1 'host' is not a host name or address"
case_file skip extra-number '{"extra_sources":[{"host":"2130706433"}]}' "1 'host' is not a host name or address"
case_file skip extra-short-ipv6 '{"extra_sources":[{"host":"1:2:3"}]}' "1 'host' is not a host name or address"
case_file skip extra-ipv6-zone '{"extra_sources":[{"host":"fe80::1%eth0"}]}' "1 'host' is not a host name or address"
case_file skip extra-ipv6-long-group '{"extra_sources":[{"host":"2001:db8::12345"}]}' "1 'host' is not a host name or address"
case_file skip extra-option '{"extra_sources":[{"host":"--help","web_port":8080}]}' "1 'host' is not a host name or address"
case_file skip extra-self-any '{"extra_sources":[{"host":"0.0.0.0"}]}' "1 'host' is this app itself"
case_file skip extra-self-any6 '{"extra_sources":[{"host":"::"}]}' "1 'host' is this app itself"
case_file skip extra-self-dot '{"extra_sources":[{"host":"localhost."}]}' "1 'host' is this app itself"
case_file ok extra-ipv6-full '{"extra_sources":[{"host":"2001:db8:0:0:0:0:0:1"}]}'
case_file ok extra-ipv6-short '{"extra_sources":[{"host":"fd00::1","web_port":8080}]}'
case_file ok extra-twice '{"extra_sources":[{"host":"192.0.2.9"},{"host":"192.0.2.9","name":"again"}]}'

step "validate ${count} option files"
# shellcheck disable=SC2016  # the script below must expand inside the container
result="$("${ENGINE}" run --rm --network none --platform "linux/${ARCH}" -v "${CASES}:/cases:ro,z" \
    --entrypoint /bin/bash "${IMAGE}" -c '
    failed=0
    for file in /cases/*.json; do
        name="$(basename "${file}" .json)"
        expect="$(cat "/cases/${name}.expect")"
        output="$(/usr/local/lib/piaware-app/validate-options "${file}" 2>&1)"
        code=$?
        unused="$(/usr/local/lib/piaware-app/validate-options --sources "${file}" 2>&1 | tr "\t" " ")"
        case "${name}" in
            *-ok-*)
                if [[ "${code}" -ne 0 || -n "${output}" ]]; then
                    echo "WRONG ${name}: expected valid, got: ${output}"; failed=1
                elif [[ -n "${unused}" ]]; then
                    echo "WRONG ${name}: an extra source is left out: ${unused}"; failed=1
                fi ;;
            *-skip-*)
                if [[ "${code}" -ne 0 || -n "${output}" ]]; then
                    echo "WRONG ${name}: the app would stop: ${output}"; failed=1
                elif [[ "${unused}" != *"${expect}"* ]]; then
                    echo "WRONG ${name}: expected \"${expect}\", got: ${unused}"; failed=1
                fi ;;
            *-bad-*)
                if [[ "${code}" -eq 0 ]]; then
                    echo "WRONG ${name}: expected an error, but it was accepted"; failed=1
                elif [[ "${output}" != *"${expect}"* ]]; then
                    echo "WRONG ${name}: error does not mention ${expect}: ${output}"; failed=1
                fi ;;
        esac
    done
    exit "${failed}"' 2>&1)" || { echo "${result}"; fail "option validation"; }

step "an invalid option stops the app with a clear message"
start_network
echo '{"gain":"loud","ppm":500}' > "${DATA}/options.json"
start_app
wait_for_log "Option 'gain' must be 'autogain', 'max' or a number in dB" 60
wait_for_log "Option 'ppm' must be a whole number from -200 to 200" 5
wait_for_log "The configuration is not valid" 5
for _ in $(seq 1 30); do
    app_running || break
    sleep 1
done
app_running && fail "the app keeps running with invalid options"
logged "Starting dump1090-fa" && fail "the decoder was started with invalid options"

step "a wrong extra source is left out with a warning, the app keeps running"
# Entry 1 has a host that is no address, entry 3 a name that is too long;
# entry 2 is fine and keeps its number
cat > "${DATA}/options.json" <<'JSON'
{"receiver_type": "external", "external_host": "192.0.2.1",
 "extra_sources": [{"host": "bad host"}, {"host": "192.0.2.9", "name": "Fine", "web_port": 8080},
  {"host": "192.0.2.10", "name": "12345678901234567890123456789012345678901"}]}
JSON
start_app
wait_for_log "Option 'extra_sources' entry 1 is not used: 'host' is not a host name or address" 60
wait_for_log "Option 'extra_sources' entry 3 is not used: 'name' is longer than 40 characters" 5
wait_for_log "Starting dump1090-fa without a receiver" 60
wait_for_log "Map: adding the aircraft of 192.0.2.9:30005" 60
wait_for_log "Receiver pages: the data of 192.0.2.9:8080 is shown under receiver/2/" 5
wait_for_log "Starting piaware" 60
logged "Map: adding the aircraft of 192.0.2.10" && fail "the entry with the long name is used"
logged "The configuration is not valid" && fail "a wrong extra source stops the app"
app_running || fail "the app stopped because of a wrong extra source"
[[ "$(app_exec cat /run/piaware-app/sources.json | jq -c 'map(. != null)')" == "[false,true,false]" ]] \
    || fail "the list of used sources: $(app_exec cat /run/piaware-app/sources.json)"
stop_app

echo "option tests passed (${ARCH}, ${count} cases)"
