#!/usr/bin/env bash
# CGI for /health: 200 when the decoder is alive, 503 when it is not.
if age="$(/usr/local/bin/healthcheck)"; then
    status="200 OK"
    state="ok"
else
    status="503 Service Unavailable"
    state="stale"
fi
printf 'Status: %s\r\nContent-Type: application/json\r\nCache-Control: no-store\r\n\r\n' "${status}"
printf '{"status": "%s", "aircraft_json_age": %s}\n' "${state}" "${age}"
