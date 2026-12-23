#!/usr/bin/env bash
# shellcheck shell=bash
# Shared helpers for the service scripts.

OPTIONS_FILE="${OPTIONS_FILE:-/data/options.json}"
export JSON_DIR="/tmp/dump1090-fa"
export BEAST_INPUT_PORT=30004

# option <name> [default]: value from options.json; missing, null and "" give the default.
# The options are read from the file the Supervisor writes, not through its API,
# so the container also starts in a test without a Supervisor.
option() {
    local value
    value="$(jq -r --arg key "$1" '.[$key] // "" | tostring' "${OPTIONS_FILE}" 2>/dev/null || true)"
    if [[ -z "${value}" ]]; then
        value="${2:-}"
    fi
    printf '%s' "${value}"
}
