#!/usr/bin/env bash
# CGI for /components, see docs/CONTRACT.md of the repository: the state of
# every part of the app, for a person or an integration that wants to know more
# than /health tells. Always status 200: nothing restarts the app on what this
# says, that stays with /health and the health check of the container.
#
# Everything here is read from files that the services write. What a service
# wrote is checked before it is passed on: only the words and numbers below
# leave this script.
# shellcheck source=piaware/rootfs/usr/local/lib/piaware-app/common.sh
source /usr/local/lib/piaware-app/common.sh
# The decoders write aircraft.json every second, tar1090 its current chunk
# every eight seconds, collectd its statistics every minute; the graphs of the
# short periods are drawn every minute
readonly MAX_AGE=60
readonly RETRY_MARGIN=60
readonly HISTORY_MAX_AGE=120
readonly STATISTICS_MAX_AGE=300
readonly DRAWN_MAX_AGE=600

now="$(date +%s)"

# age_of <file>: seconds since the file was written, -1 when it does not exist
age_of() {
    local written
    if [[ -f "$1" ]] && written="$(stat -c %Y "$1" 2>/dev/null)"; then
        echo $((now - written))
    else
        echo -1
    fi
}

# newest_age <folder> <pattern>: the age of the newest file with that name, -1
# when there is none
newest_age() {
    local written
    written="$(find "$1" -maxdepth 1 -type f -name "$2" -printf '%T@\n' 2>/dev/null | sort -n | tail -n 1)"
    written="${written%%.*}"
    if [[ "${written}" =~ ^[0-9]+$ ]]; then
        echo $((now - written))
    else
        echo -1
    fi
}

# fresh <age> <limit>: "ok" or "stale"
fresh() {
    if (( $1 >= 0 && $1 < $2 )); then echo ok; else echo stale; fi
}

# The decoder of this receiver, by the rule of /health (health.cgi)
decoder_age="$(age_of "${JSON_DIR}/aircraft.json")"
decoder="$(fresh "${decoder_age}" "${MAX_AGE}")"
if [[ "${decoder}" == "stale" ]]; then
    retry="$(head -n 1 "${DECODER_RETRY_FILE}" 2>/dev/null || true)"
    if [[ "${retry}" =~ ^[0-9]+$ ]] && (( now <= retry + RETRY_MARGIN )); then
        decoder="no_decoder"
    fi
fi

# The map decoder, and how many aircraft it has on the map
map_age="$(age_of "${MAP_JSON_DIR}/aircraft.json")"
map="$(fresh "${map_age}" "${MAX_AGE}")"
map_aircraft=null
if [[ "${map}" == "ok" ]]; then
    map_aircraft="$(jq -c '.aircraft | length' "${MAP_JSON_DIR}/aircraft.json" 2>/dev/null | head -n 1)"
    [[ "${map_aircraft}" =~ ^[0-9]+$ ]] || map_aircraft=null
fi

history_age="$(age_of "${TAR1090_RUN_DIR}/current_small.gz")"

# The streams: one line per relay, "<service> <number> <state> <since> <what>"
streams=""
for file in "${RELAY_STATUS_DIR}"/*; do
    name="${file##*/}"
    [[ -f "${file}" && ! -L "${file}" && "${name}" =~ ^(beast|map)\.([0-9]{1,2})$ ]] || continue
    service="${BASH_REMATCH[1]}"
    number="${BASH_REMATCH[2]}"
    read -r state since what _ < "${file}" 2>/dev/null || continue
    [[ "${state}" =~ ^(connecting|connected|disconnected)$ && "${since}" =~ ^[0-9]{1,12}$ \
        && "${what}" =~ ^(external|receiver|(aircraft|mlat):[0-9]{1,2})$ ]] || continue
    streams+="${service} ${number} ${state} ${since} ${what}"$'\n'
done
streams="$(jq -R -c -s '
    [split("\n")[] | select(. != "") | split(" ")
     | {service: .[0], number: (.[1] | tonumber), status: .[2], since: (.[3] | tonumber),
        kind: (.[4] | split(":")[0]), source: (.[4] | split(":")[1] // null)}]
    | sort_by((if .service == "beast" then 0 else 1 end), .number)
    | map({from: (if .kind == "external" then "external_receiver"
                  elif .kind == "receiver" then "this_receiver" else "extra_source" end),
           source: (if .source == null then null else (.source | tonumber) end),
           data: (if .kind == "mlat" then "mlat" else "aircraft" end),
           to: (if .service == "beast" then "decoder" else "map_decoder" end),
           status: .status, since: .since})' <<<"${streams}" 2>/dev/null)"
[[ -n "${streams}" ]] || streams='[]'

# The graphs: the statistics that collectd writes, the pictures, the last save
statistics_age="$(newest_age "${GRAPHS_DB_DIR}/localhost/dump1090-localhost" '*.rrd')"
drawn_age="$(newest_age "${GRAPHS_PNG_DIR}" '*.png')"
graphs=stale
if [[ "$(fresh "${statistics_age}" "${STATISTICS_MAX_AGE}")" == "ok" \
    && "$(fresh "${drawn_age}" "${DRAWN_MAX_AGE}")" == "ok" ]]; then
    graphs=ok
fi
save=none
save_time=null
if [[ -f "${GRAPHS_SAVE_MARK}" && ! -L "${GRAPHS_SAVE_MARK}" ]] \
    && read -r result saved _ < "${GRAPHS_SAVE_MARK}" 2>/dev/null \
    && [[ "${result}" =~ ^(ok|failed)$ && "${saved}" =~ ^[0-9]{1,12}$ ]]; then
    save="${result}"
    save_time="${saved}"
fi

printf 'Status: 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n\r\n'
# contract_version follows docs/CONTRACT.md of the repository
jq -n -c --arg decoder "${decoder}" --argjson decoder_age "${decoder_age}" \
    --arg map "${map}" --argjson map_age "${map_age}" --argjson map_aircraft "${map_aircraft}" \
    --arg history "$(fresh "${history_age}" "${HISTORY_MAX_AGE}")" --argjson history_age "${history_age}" \
    --argjson streams "${streams}" \
    --arg graphs "${graphs}" --argjson statistics_age "${statistics_age}" --argjson drawn_age "${drawn_age}" \
    --arg save "${save}" --argjson save_time "${save_time}" \
    --arg version "$(cat /etc/piaware-app/version 2>/dev/null || echo unknown)" \
    '{decoder: {status: $decoder, aircraft_json_age: $decoder_age},
      map_decoder: {status: $map, aircraft_json_age: $map_age, aircraft: $map_aircraft},
      history: {status: $history, age: $history_age},
      streams: $streams,
      graphs: {status: $graphs, statistics_age: $statistics_age, drawn_age: $drawn_age,
               last_save: $save, last_save_time: $save_time},
      app_version: $version, contract_version: 1}'
