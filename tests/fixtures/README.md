# Fixtures

Example responses of the endpoints in [`docs/CONTRACT.md`](../../docs/CONTRACT.md),
for the tests of a Home Assistant integration.

| File | Endpoint | Source |
|---|---|---|
| `aircraft.json` | `/data/aircraft.json` | live system: 12 aircraft, 3 with a position, 9 with only the minimal fields |
| `aircraft_empty.json` | `/data/aircraft.json` | test container without a receiver |
| `receiver.json` | `/data/receiver.json` | live system |
| `receiver_no_position.json` | `/data/receiver.json` | test container, `json_location_accuracy: 0` |
| `stats.json` | `/data/stats.json` | live system, RTL-SDR stick, `autogain` |
| `stats_no_receiver.json` | `/data/stats.json` | test container: no `adaptive`, no signal levels |
| `status.json` | `/status.json` | live system, feeder claimed, MLAT synchronised |
| `status_unclaimed.json` | `/status.json` | derived from `status.json`: see below |
| `status_offline.json` | `/status.json` | test container without internet and without data |
| `health.json` | `/health` | live system, status 200; the fields of 0.11.0 added by hand from `status.json` and `stats.json` |
| `health_stale.json` | `/health` | test container with a frozen decoder, status 503 |
| `health_no_decoder.json` | `/health` | test container in RTL-SDR mode without a stick, status 503 |
| `components.json` | `/components` | test container with an external receiver and one extra source that both do not exist: three streams are `disconnected` |

The files are real responses, pretty-printed, with these changes:

- The receiver position is replaced by 40.0, -30.0 (a point in the Atlantic
  Ocean). Every aircraft position is moved by the same offset, so distances and
  bearings from the receiver stay realistic but do not point to the real place.
- ICAO addresses are replaced by `f00001`, `f00002`, ... and call signs by
  `TST001`, `TST002`, ...
- `site_url` has the user name `example` and site number `000000`.
- `status_unclaimed.json` was not captured: it is `status.json` without
  `site_url` and with the MLAT status piaware reports for an unclaimed feeder.
  Port 8081 does not serve `unclaimed_feeder_id` (since app 0.7.0).

`tests/lint.sh` checks that every fixture is valid JSON and that no other UUID,
user name or site number slipped in.
