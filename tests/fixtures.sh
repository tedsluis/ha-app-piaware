#!/usr/bin/env bash
# Check the fixtures: valid JSON, and nothing that identifies a real feeder.
set -euo pipefail

cd "$(dirname "$0")/fixtures"

readonly FAKE_UUID="0a1b2c3d-1111-4222-8333-444455556666"
readonly UUID_REGEX='[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}'
failed=0

for file in *.json; do
    if ! jq -e . "${file}" >/dev/null; then
        echo "${file}: not valid JSON" >&2
        failed=1
    fi
    others="$(grep -Eo "${UUID_REGEX}" "${file}" | grep -v "${FAKE_UUID}" || true)"
    if [[ -n "${others}" ]]; then
        echo "${file}: contains a UUID that is not the made-up one" >&2
        failed=1
    fi
    others="$(grep -Eo 'adsb/stats/user/[^"#]+#stats-[0-9]+' "${file}" | grep -v 'user/example#stats-000000' || true)"
    if [[ -n "${others}" ]]; then
        echo "${file}: contains a real statistics URL" >&2
        failed=1
    fi
done

if [[ "$(jq -c '[.lat, .lon]' receiver.json)" != "[40,-30]" && "$(jq -c '[.lat, .lon]' receiver.json)" != "[40.0,-30.0]" ]]; then
    echo "receiver.json: the position is not the made-up one" >&2
    failed=1
fi
if jq -e '[.aircraft[].hex | select(test("^f000[0-9a-f]{2}$") | not)] | length > 0' aircraft.json >/dev/null; then
    echo "aircraft.json: contains a real ICAO address" >&2
    failed=1
fi

exit "${failed}"
