#!/usr/bin/env bash
# The feeder ID must survive a restart and a rebuild of the container.
# Usage: tests/persistence.sh <image> <amd64|arm64>
set -euo pipefail

IMAGE="$1"
ARCH="$2"
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/lib.sh"

OPTIONS='"receiver_type": "external", "external_host": "192.0.2.1"'
stored_id() { app_exec cat /data/piaware/feeder_id; }
config_id() { app_exec piaware-config -show feeder-id 2>/dev/null || true; }

start_network
start_mock_supervisor
mkdir -p "${DATA}/piaware"
echo "${TEST_FEEDER_ID}" > "${DATA}/piaware/feeder_id"
echo "{${OPTIONS}}" > "${DATA}/options.json"

step "first start: the ID in /data is used"
start_app
wait_for_log "Using feeder ID 0a1b2c3d-... stored in /data" 90
wait_for_log "Starting piaware" 60
[[ "$(stored_id)" == "${TEST_FEEDER_ID}" ]] || fail "stored ID changed"
[[ -z "$(config_id)" ]] || fail "feeder-id is in piaware.conf without the option"
app_exec /usr/local/lib/piaware-app/as-user piaware cat /data/piaware/feeder_id >/dev/null || fail "piaware cannot read the stored ID"
[[ "$(app_exec stat -c '%U %a' /data/piaware)" == "piaware 700" ]] || fail "/data/piaware is not private to piaware"

step "restart of the same container"
"${ENGINE}" restart -t 20 "${APP}" >/dev/null
sleep 15
app_running || fail "not running after the restart"
[[ "$(stored_id)" == "${TEST_FEEDER_ID}" ]] || fail "stored ID changed by a restart"
[[ "$(grep -c 'stored in /data' <<<"$(app_log)")" -ge 2 ]] || fail "ID not reported after the restart"

step "rebuild: a new container with the same /data"
start_app
wait_for_log "Using feeder ID 0a1b2c3d-... stored in /data" 90
[[ "$(stored_id)" == "${TEST_FEEDER_ID}" ]] || fail "stored ID changed by a rebuild"

step "the option wins over the stored ID"
echo "{${OPTIONS}, \"feeder_id\": \"${OTHER_FEEDER_ID}\"}" > "${DATA}/options.json"
start_app
wait_for_log "Using feeder ID 9f8e7d6c-... from the options" 90
[[ "$(config_id)" == "${OTHER_FEEDER_ID}" ]] || fail "option not written to piaware.conf"
[[ "$(stored_id)" == "${TEST_FEEDER_ID}" ]] || fail "stored ID overwritten at start"
[[ "$(app_exec stat -c '%U:%G %a' /etc/piaware.conf)" == "root:piaware 640" ]] || fail "piaware.conf is readable by others"

step "removing the option in the same container falls back to the stored ID"
echo "{${OPTIONS}}" > "${DATA}/options.json"
"${ENGINE}" restart -t 20 "${APP}" >/dev/null
sleep 15
[[ -z "$(config_id)" ]] || fail "the removed option lingers in piaware.conf"
[[ "$(stored_id)" == "${TEST_FEEDER_ID}" ]] || fail "stored ID changed"

step "empty /data: piaware is asked to request a new ID"
"${ENGINE}" rm -f "${APP}" >/dev/null
"${ENGINE}" unshare rm -rf "${DATA}/piaware"
start_app
wait_for_log "No feeder ID yet: piaware will request a new one from FlightAware" 90
[[ "$(app_exec stat -c '%U' /data/piaware)" == "piaware" ]] || fail "piaware cannot write a new ID to /data"

step "nothing secret in the log"
no_secrets_in_log

echo "persistence test passed (${ARCH})"
