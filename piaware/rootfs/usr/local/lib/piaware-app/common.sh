#!/usr/bin/env bash
# shellcheck shell=bash
# Shared helpers for the service scripts.

OPTIONS_FILE="${OPTIONS_FILE:-/data/options.json}"
export JSON_DIR="/tmp/dump1090-fa"
export STATUS_DIR="/tmp/piaware"
export CACHE_DIR="/data/piaware"
export POSITION_FILE="/run/piaware-app/position"
export BEAST_INPUT_PORT=30004
# The map decoder: a second dump1090-fa without a radio that combines this
# receiver with the extra sources, for the map only. It listens on 127.0.0.1.
export MAP_JSON_DIR="/tmp/combined"
export MAP_BEAST_PORT=31004
export TAR1090_RUN_DIR="/tmp/tar1090"
export MAX_EXTRA_SOURCES=8
# graphs1090: the database in memory, the drawn graphs, the page, and the
# compressed copy of the database that survives a restart
export GRAPHS_DB_DIR="/tmp/collectd"
export GRAPHS_PNG_DIR="/tmp/graphs1090"
export GRAPHS_HTML_DIR="/tmp/graphs1090-html"
export GRAPHS_CACHE_DIR="/tmp/graphs1090-cache"
export GRAPHS_STORE_DIR="/data/graphs1090"
export GRAPHS_FAILED_MARK="/run/piaware-app/collectd.failed"
# The pages of the extra receivers: a part of the web server configuration and
# the list the start page reads, both written at start
export RECEIVERS_CONF="/run/piaware-app/lighttpd-receivers.conf"
export RECEIVERS_JSON="/run/piaware-app/receivers.json"
export WEB_PATH_REGEX='^/([A-Za-z0-9_~-][A-Za-z0-9._~-]*/)*$'
export MAX_NAME_LENGTH=40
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

# extra_sources: one line per extra source, "<host> <port> <mlat port or ->"
extra_sources() {
    jq -r '(.extra_sources // [])[]
        | [.host, (.port // 30005), (.mlat_port // "-")] | map(tostring) | join(" ")' \
        "${OPTIONS_FILE}" 2>/dev/null || true
}

# receiver_pages: one line per extra source with a web_port,
# "<number in the list> <host> <web port>"
receiver_pages() {
    jq -r '(.extra_sources // []) | to_entries[]
        | select(.value.web_port != null)
        | [(.key + 1), .value.host, .value.web_port] | map(tostring) | join(" ")' \
        "${OPTIONS_FILE}" 2>/dev/null || true
}

# socat_source <host> <port>: the socat address of a TCP source; an IPv6
# address needs brackets and its own address type
socat_source() {
    if [[ "$1" == *:* ]]; then
        printf 'TCP6:[%s]:%s' "$1" "$2"
    else
        printf 'TCP:%s:%s' "$1" "$2"
    fi
}

# wait_for_port <port> <seconds>: the services are started in order, but a
# decoder needs a moment before it listens; without this wait every start
# would log a refused connection
wait_for_port() {
    for _ in $(seq 1 "$2"); do
        if (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; then
            return 0
        fi
        sleep 1
    done
    return 0
}
