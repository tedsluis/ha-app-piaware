#!/usr/bin/env bash
# CGI for /status.json on port 8081: the status that piaware writes, without the
# ID of an unclaimed feeder. Whoever has that ID can claim the feeder, and port
# 8081 is open to other apps and, if the user publishes it, to the network.
readonly STATUS_FILE=/tmp/piaware/status.json
if body="$(jq -c 'del(.unclaimed_feeder_id)' "${STATUS_FILE}" 2>/dev/null)" && [[ -n "${body}" ]]; then
    printf 'Status: 200 OK\r\nContent-Type: application/json\r\nCache-Control: no-cache\r\n\r\n%s\n' "${body}"
else
    printf 'Status: 404 Not Found\r\nContent-Type: text/plain\r\nCache-Control: no-store\r\n\r\nNot Found\n'
fi
