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
export SUPERVISOR_SOCKET="${SUPERVISOR_SOCKET:-/run/supervisor/api/supervisor.sock}"
export RECEIVERS_CONF="/run/piaware-app/lighttpd-receivers.conf"
export RECEIVERS_JSON="/run/piaware-app/receivers.json"
export WEB_PATH_REGEX='^/([A-Za-z0-9_~-][A-Za-z0-9._~-]*/)*$'
export MAX_NAME_LENGTH=40
# A Beast source on another machine: notice within a minute when it is gone
# without closing the connection (power cut), and give up on a connection that
# is silent for too long. A decoder sends a heartbeat every minute, so a healthy
# Beast connection is never silent for that long.
export BEAST_SOURCE_OPTIONS="connect-timeout=10,keepalive,keepidle=30,keepintvl=10,keepcnt=3"
export BEAST_SILENCE_LIMIT=150
# What the services keep between their starts. A new container starts empty.
export STATE_DIR="/run/piaware-app"
# The extra sources that passed the check (written by init-config); an entry
# that was refused is null, so that the numbers of the others stay the same
export SOURCES_FILE="${STATE_DIR}/sources.json"
# Written by the finish script of the decoder when it could not start: the time
# of the next attempt. /health reads it to tell "waiting" from "hanging".
export DECODER_RETRY_FILE="${STATE_DIR}/decoder.retry"
export DECODER_FAILURES_FILE="${STATE_DIR}/decoder.failures"
export DECODER_STARTED_FILE="${STATE_DIR}/decoder.started"
# The relays run as nobody and keep the last message of socat here
export RELAY_STATE_DIR="${STATE_DIR}/relay"
# What /components reads: every relay keeps the state of its connection here
# (written by nobody), and the hourly save of the graphs its last result
# (written by the user of the graphs). Everyone may read, only the owner writes.
export COMPONENTS_DIR="${STATE_DIR}/components"
export RELAY_STATUS_DIR="${COMPONENTS_DIR}/relay"
export GRAPHS_STATUS_DIR="${COMPONENTS_DIR}/graphs"
export GRAPHS_SAVE_MARK="${GRAPHS_STATUS_DIR}/save"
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

# extra_sources: one line per extra source that is used,
# "<number in the list of the options> <host> <port> <mlat port or ->"
extra_sources() {
    jq -r 'to_entries[] | select(.value != null)
        | [(.key + 1), .value.host, (.value.port // 30005), (.value.mlat_port // "-")]
        | map(tostring) | join(" ")' \
        "${SOURCES_FILE}" 2>/dev/null || true
}

# receiver_pages: one line per extra source that is used and has a web_port,
# "<number in the list of the options> <host> <web port> <web path>"
receiver_pages() {
    jq -r 'to_entries[]
        | select(.value != null and .value.web_port != null)
        | [(.key + 1), .value.host, .value.web_port,
           ((.value.web_path // "") | tostring | if . == "" then "/" else . end)]
        | map(tostring) | join(" ")' \
        "${SOURCES_FILE}" 2>/dev/null || true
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

# valid_ipv4 <value>: four numbers from 0 to 255
valid_ipv4() {
    local part
    [[ "$1" =~ ^[0-9]{1,3}(\.[0-9]{1,3}){3}$ ]] || return 1
    for part in ${1//./ }; do
        (( 10#${part} <= 255 )) || return 1
    done
}

# valid_ipv6 <value>: groups of hexadecimal digits with at most one "::".
# A zone ("%eth0") is not accepted: it names an interface of this container.
valid_ipv6() {
    local address="$1" groups
    [[ "${address}" =~ ^[0-9A-Fa-f:]+$ && "${address}" == *:*:* ]] || return 1
    [[ "${address}" != *:::* && "${address}" != *::*::* ]] || return 1
    [[ ! "${address}" =~ [0-9A-Fa-f]{5} ]] || return 1
    [[ "${address}" == ::* || "${address}" != :* ]] || return 1
    [[ "${address}" == *:: || "${address}" != *: ]] || return 1
    groups="$(tr ':' '\n' <<<"${address}" | grep -c .)"
    if [[ "${address}" == *::* ]]; then
        (( groups <= 7 ))
    else
        (( groups == 8 ))
    fi
}

# valid_host <value>: a host name, an IPv4 address or an IPv6 address, without
# a port. A value of only digits and dots must be a complete IPv4 address.
valid_host() {
    if [[ "$1" == *:* ]]; then
        valid_ipv6 "$1"
    elif [[ "$1" =~ ^[0-9.]+$ ]]; then
        valid_ipv4 "$1"
    else
        [[ "$1" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
    fi
}

# is_self <host>: the host is this app itself
is_self() {
    local host="${1,,}" own
    host="${host%.}"
    case "${host}" in
        localhost | 127.* | 0.0.0.0 | ::1 | :: | 0:0:0:0:0:0:0:1 | 0:0:0:0:0:0:0:0) return 0 ;;
    esac
    for own in $(hostname 2>/dev/null || true) $(hostname -i 2>/dev/null || true); do
        [[ "${host}" == "${own,,}" ]] && return 0
    done
    return 1
}

# page_address <address>: the address may be used for receiver pages. Not the
# app itself, not an address that only exists on this machine or this link, and
# not Home Assistant or the Supervisor.
page_address() {
    local address="${1,,}"
    case "${address}" in
        127.* | 0.* | 169.254.* | 172.30.32.1 | 172.30.32.2) return 1 ;;
        ::1 | :: | fe8* | fe9* | fea* | feb* | ::ffff:*) return 1 ;;
    esac
    ! is_self "${address}"
}
# usb_groups: the numbers of the groups that own the USB device files, with
# commas between them; nothing when there are none
usb_groups() {
    local file
    for file in /dev/bus/usb/*/*; do
        if [[ -c "${file}" ]]; then
            stat -c %g "${file}" 2>/dev/null || true
        fi
    done | sort -un | paste -sd, -
}

# write_mark <file> <text>: replaces a small state file in one step, so that a
# reader never sees half a line
write_mark() {
    printf '%s\n' "$2" > "$1.new" && mv -f "$1.new" "$1"
}

# restart_after <service> <seconds>: called by a finish script after a failure.
# The pause itself is taken by the run script (restart_pause): s6 waits for a
# finish script, and a stop of the app must never wait for a pause.
restart_after() {
    echo "$2" > "${STATE_DIR}/$1.pause"
}

# finish_restart <service> <name in the log> <exit code> <signal> <seconds>:
# the whole finish script of a service that is simply started again. A normal
# stop (exit 0, or ended by SIGHUP, SIGINT or SIGTERM) says nothing.
finish_restart() {
    local service="$1" name="$2" code="$3" signal="${4:-0}" delay="$5"
    if [[ "${code}" -eq 0 ]]; then
        return 0
    fi
    if [[ "${code}" -eq 256 ]]; then
        if [[ "${signal}" -eq 1 || "${signal}" -eq 2 || "${signal}" -eq 15 ]]; then
            return 0
        fi
        bashio::log.warning "${name} was killed by signal ${signal}, restarting in ${delay} seconds"
    else
        bashio::log.warning "${name} exited with code ${code}, restarting in ${delay} seconds"
    fi
    restart_after "${service}" "${delay}"
}

# restart_pause <service>: first line of work in a run script
restart_pause() {
    local mark="${STATE_DIR}/$1.pause" delay
    [[ -e "${mark}" ]] || return 0
    delay="$(head -n 1 "${mark}" 2>/dev/null || true)"
    rm -f "${mark}"
    [[ "${delay}" =~ ^[0-9]+$ ]] || delay=10
    sleep "${delay}" &
    # A stop during the pause ends the service at once
    trap 'kill "$!" 2>/dev/null; exit 0' TERM INT HUP
    wait "$!" || true
    trap - TERM INT HUP
}
