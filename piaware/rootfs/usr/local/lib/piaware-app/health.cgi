#!/usr/bin/env bash
# CGI for /health, see docs/CONTRACT.md of the repository.
#   200  ok          the decoder refreshed aircraft.json in the last minute
#   503  no_decoder  the decoder could not start; the app waits and tries again
#   503  stale       the decoder should run, but does not refresh its data
# The other fields are information only and never change the status code.
# shellcheck source=piaware/rootfs/usr/local/lib/piaware-app/common.sh
source /usr/local/lib/piaware-app/common.sh
readonly MAX_AGE=60
# A decoder that is started needs a moment to fail or to write its first data
readonly RETRY_MARGIN=60

now="$(date +%s)"
file="${JSON_DIR}/aircraft.json"
age=-1
if [[ -f "${file}" ]]; then
    age=$((now - $(stat -c %Y "${file}" 2>/dev/null || echo "${now}")))
fi

if (( age >= 0 && age < MAX_AGE )); then
    code="200 OK"
    state="ok"
else
    code="503 Service Unavailable"
    state="stale"
    retry="$(head -n 1 "${DECODER_RETRY_FILE}" 2>/dev/null || true)"
    if [[ "${retry}" =~ ^[0-9]+$ ]] && (( now <= retry + RETRY_MARGIN )); then
        state="no_decoder"
    fi
fi

# Messages of the last full minute, only while the decoder runs
messages=null
if [[ "${state}" == "ok" ]]; then
    messages="$(jq -c '.last1min.messages | numbers' "${JSON_DIR}/stats.json" 2>/dev/null | head -n 1)"
    [[ "${messages}" =~ ^[0-9]+$ ]] || messages=null
fi

# The indicators of piaware, as SkyAware shows them; "unknown" when piaware
# does not run or its status is out of date
indicators="$(jq -c --argjson now "${now}" '
    if ((.expiry // 0) / 1000) >= $now
    then [.piaware.status, .adept.status, .mlat.status, .radio.status] | map(. // "unknown")
    else empty end' "${STATUS_DIR}/status.json" 2>/dev/null | head -n 1)"
[[ -n "${indicators}" ]] || indicators='["unknown","unknown","unknown","unknown"]'

printf 'Status: %s\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n\r\n' "${code}"
# contract_version follows docs/CONTRACT.md of the repository
jq -n -c --arg status "${state}" --argjson age "${age}" --argjson messages "${messages}" \
    --argjson indicators "${indicators}" \
    --arg version "$(cat /etc/piaware-app/version 2>/dev/null || echo unknown)" \
    '{status: $status, aircraft_json_age: $age, messages_last1min: $messages,
      piaware: $indicators[0], flightaware: $indicators[1], mlat: $indicators[2], radio: $indicators[3],
      app_version: $version, contract_version: 1}'
