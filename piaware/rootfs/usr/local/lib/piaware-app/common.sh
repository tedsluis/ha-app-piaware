#!/usr/bin/env bash
# shellcheck shell=bash
# Shared helpers for the service scripts.

OPTIONS_FILE="${OPTIONS_FILE:-/data/options.json}"
export JSON_DIR="/tmp/dump1090-fa"
export STATUS_DIR="/tmp/piaware"
export CACHE_DIR="/data/piaware"
export POSITION_FILE="/run/piaware-app/position"
export BEAST_INPUT_PORT=30004
export UUID_REGEX='^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'

# option <name> [default]: value from options.json; missing, null and "" give the default.
# The options are read from the file the Supervisor writes, not through its API,
# so the container also starts in a test without a Supervisor.
option() {
    local value
    value="$(jq -r --arg key "$1" \
        'if has($key) and .[$key] != null then .[$key] | tostring else "" end' \
        "${OPTIONS_FILE}" 2>/dev/null || true)"
    if [[ -z "${value}" ]]; then
        value="${2:-}"
    fi
    printf '%s' "${value}"
}

# short_id <uuid>: the first eight characters, the only part that may be logged
short_id() {
    printf '%s' "${1:0:8}"
}
