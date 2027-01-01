# Contract for a Home Assistant integration

This document describes what the PiAware app offers to a Home Assistant
integration: where to reach it, which endpoints exist and what they return.
Contract version: **1** (reported by `/health` as `contract_version`).

First measured on app version 0.5.0 and kept up to date since; this text
describes app version 0.15.0 with dump1090-fa 11.1 and piaware 11.1. Example
responses are in [`tests/fixtures/`](../tests/fixtures/); `tests/smoke.sh`
compares the names of their fields with what the image gives.

## 1. Where the app is

| Installation | Slug | Hostname |
|---|---|---|
| Local app (folder `/local_apps/piaware`, formerly `/addons/piaware`) | `local_piaware` | `local-piaware` |
| From `https://github.com/tedsluis/ha-app-piaware` | `367a24ff_piaware` | `367a24ff-piaware` |
| Same repository added with `.git` at the end of the URL | `594f1800_piaware` | `594f1800-piaware` |

The hostname is the slug with `_` replaced by `-`. The prefix of a repository
install is a hash of the URL exactly as the user typed it, so an integration
must not hard-code it.

The base URL is `http://<hostname>:8081`. Port 8081 is not published on the
host by default; it is reachable from Home Assistant Core and from other apps
over the internal network. Port 8080 is for ingress only and answers 403 to
everyone else.

How an integration finds the hostname, in order of preference:

1. Ask the Supervisor for the installed apps (in Core: the `hassio`
   component) and take the one whose slug ends in `_piaware` and whose name is
   `PiAware`. Its `hostname` field is the answer.
2. Try `local-piaware` and `367a24ff-piaware` and accept the one whose
   `/health` returns JSON with `contract_version`.
3. Let the user type the host and port. This also covers a user who published
   port 8081 and runs the integration elsewhere.

Supervisor discovery is described in section 5.

## 2. General rules

- Only `GET` and `HEAD` are accepted; everything else gives 403.
- No authentication. Protection comes from the internal network.
- The endpoints in section 3 answer with `application/json`, also `/health`
  with status 503. An error of the web server itself (403, 404) is a small
  HTML page. The data endpoints send `Cache-Control: no-cache`, `/health`
  and `/components` send `no-store`.
- The files under `/data/` and `/combined/data/` are replaced atomically, so a
  response is never a partial document.
- A file that does not exist yet gives 404. This happens for a few seconds
  after the app starts, and for `/status.json` until piaware has written it.
- Poll `/data/aircraft.json` at most once a second (it changes once a second)
  and `/data/stats.json` at most once a minute.
- Treat every field that is not marked "always" as optional, and ignore
  fields you do not know.

## 3. Endpoints

### 3.1 `/health`

Status 200 when the decoder refreshed `aircraft.json` less than 60 seconds
ago, otherwise 503. The body has the same shape in all cases. The status code
tells that the decoder runs, not that it receives anything: with no antenna
or with an external source that is down it stays 200. For "receiving", use
`messages_last1min` and `radio` here, or `/status.json` and `/data/stats.json`.

| Field | Type | Present | Meaning |
|---|---|---|---|
| `status` | string | always | `ok`; `stale`: the decoder should run but does not refresh its data; `no_decoder` (since 0.11.0): the decoder could not start, for example because the stick is missing, and the app waits before it tries again. Treat every value but `ok` as "not receiving" |
| `aircraft_json_age` | integer, seconds | always | age of `aircraft.json`; `-1` when the file does not exist |
| `messages_last1min` | integer or null | since 0.11.0 | messages the decoder counted in its last full minute (`last1min.messages` of `/data/stats.json`); `null` when `status` is not `ok`, and usually in the first minute after a start, until the decoder has written its statistics |
| `piaware`, `flightaware`, `mlat`, `radio` | string | since 0.11.0 | the indicators of `/status.json` (`piaware`, `adept`, `mlat`, `radio`): `green`, `amber` or `red`, and `unknown` when piaware does not run or its status is out of date |
| `app_version` | string | always | version of the app, for example `0.5.0` |
| `contract_version` | integer | always | version of this document |

The fields that came with 0.11.0 are information: they never change the status
code. The Docker health check of the container is narrower than this
endpoint: it fails for `stale` and when the web server does not answer, not
for `no_decoder`, because a restart of the app does not bring a stick back.

Fixtures: `health.json`, `health_stale.json`, `health_no_decoder.json`.

### 3.2 `/data/receiver.json`

Written once when the decoder starts.

| Field | Type | Present | Meaning |
|---|---|---|---|
| `version` | string | always | version of dump1090-fa, for example `11.1` |
| `refresh` | integer, milliseconds | always | interval at which `aircraft.json` is written (1000) |
| `history` | integer | always | number of valid `history_N.json` files (0 to 120) |
| `lat`, `lon` | number, degrees | optional | receiver position |

`lat` and `lon` are missing when the app has no position, and when the option
`json_location_accuracy` is 0. With accuracy 1 they are rounded to about one
kilometre, with 2 they are exact. An integration must work without them.

Fixtures: `receiver.json`, `receiver_no_position.json`.

### 3.3 `/data/aircraft.json`

Written once a second.

| Field | Type | Present | Meaning |
|---|---|---|---|
| `now` | number, Unix seconds | always | time the file was written |
| `messages` | integer | always | Mode S messages processed since the decoder started |
| `aircraft` | array | always | one object per aircraft seen in the last minutes; may be empty |

Each aircraft object. Always there: `hex`, `messages`, `seen`, `rssi`, the
arrays `mlat` and `tisb`, and in practice `version` and `sil_type`. Every
other field appears only while the aircraft transmits it. In the
fixture nine of the twelve aircraft have eight or nine fields.

| Field | Type and unit | Meaning |
|---|---|---|
| `hex` | string, 6 hex digits | ICAO address; starts with `~` for a non-ICAO address |
| `flight` | string, 8 characters | call sign, padded with spaces |
| `alt_baro` | integer, feet, or the string `ground` | barometric altitude |
| `alt_geom` | integer, feet | geometric altitude (WGS84) |
| `gs`, `ias`, `tas` | number, knots | ground, indicated and true air speed |
| `mach` | number | Mach number |
| `track` | number, degrees | true track over ground |
| `track_rate` | number, degrees/second | rate of change of the track |
| `roll` | number, degrees | negative is left |
| `mag_heading`, `true_heading` | number, degrees | heading |
| `baro_rate`, `geom_rate` | integer, feet/minute | vertical rate |
| `squawk` | string, 4 octal digits | Mode A code |
| `modea`, `modec` | boolean `true` | only for a track made from Mode A/C replies; absent otherwise |
| `emergency` | string | `none`, or the kind of emergency |
| `category` | string, `A0` to `D7` | emitter category |
| `nav_qnh` | number, hPa | altimeter setting |
| `nav_altitude_mcp`, `nav_altitude_fms` | integer, feet | selected altitude |
| `nav_heading` | number, degrees | selected heading |
| `nav_modes` | array of strings | engaged automation modes |
| `lat`, `lon` | number, degrees | position |
| `seen_pos` | number, seconds | age of the position, before `now` |
| `nic`, `rc`, `version`, `nic_baro`, `nac_p`, `nac_v`, `sil`, `sil_type`, `gva`, `sda` | integer (`sil_type`: string; `rc`: metres) | ADS-B integrity and accuracy values |
| `mlat`, `tisb` | array of strings | names of the fields that came from MLAT or TIS-B; always present, usually empty |
| `messages` | integer | messages received from this aircraft |
| `seen` | number, seconds | age of the last message, before `now` |
| `rssi` | number, dBFS | recent average signal power, always negative |

An aircraft whose position came from multilateration has `lat` and `lon` in
its `mlat` array. This only happens when the option `mlat_results` is on.

The same format is served as `/data/history_N.json` (N from 0 up to
`history` minus 1 in `receiver.json`): copies taken every 30 seconds, written
in a cycle, so sort them by `now`.

Fixtures: `aircraft.json`, `aircraft_empty.json`.

### 3.4 `/data/stats.json`

Written once a minute. Five periods with the same structure: `latest`,
`last1min`, `last5min`, `last15min` and `total`.

| Field | Type and unit | Present | Meaning |
|---|---|---|---|
| `start`, `end` | number, Unix seconds | always | the period |
| `messages` | integer | always | messages accepted from any source |
| `messages_by_df` | array of 32 integers | always | messages per downlink format |
| `local` | object | always | the SDR stick; see below |
| `remote` | object | always | messages received over the network (external receiver, MLAT results) |
| `cpr` | object of integers | always | position decoding counters |
| `cpu` | object, milliseconds | always | `demod`, `reader`, `background` |
| `tracks` | object of integers | always | `all`, `single_message`, `unreliable` |
| `altitude_suppressed` | integer | always | discarded altitude reports |
| `adaptive` | object | optional | only with gain `autogain` and an SDR stick |

`local` always has the counters `samples_processed`, `samples_dropped`,
`modeac`, `modes`, `bad`, `unknown_icao`, `accepted` (array) and
`strong_signals`. The fields `signal`, `noise` and `peak_signal` (dBFS) are
missing in a period without received messages, and `gain_db` (dB) is missing
without a stick. With `receiver_type: external` the counters in `local` stay
zero and the messages are counted under `remote`.

Useful for sensors: `last1min.messages` (messages per minute),
`last1min.local.signal`, `last1min.local.noise`, `last1min.local.peak_signal`,
`last1min.local.strong_signals`, `last1min.local.samples_dropped` (not zero
means the CPU is overloaded), `last1min.tracks.all` and `total.messages`.

Fixtures: `stats.json`, `stats_no_receiver.json`.

### 3.5 `/status.json`

Written by piaware every five seconds.

| Field | Type | Present | Meaning |
|---|---|---|---|
| `time` | integer, Unix milliseconds | always | time the file was written |
| `interval` | integer, milliseconds | always | write interval (5000) |
| `expiry` | integer, Unix milliseconds | always | after this time the content is stale: piaware has stopped |
| `piaware` | status object | always | piaware itself |
| `adept` | status object | always | connection to FlightAware |
| `radio` | status object | always | data from the decoder |
| `mlat` | status object | always | multilateration |
| `modes_enabled` | boolean | always | `true` |
| `uat_enabled` | boolean | always | `false`; the app has no 978 MHz receiver |
| `piaware_version` | string | always | for example `11.1` |
| `dump1090_version` | string | optional | for example `dump1090-fa 11.1` |
| `site_url` | string | optional | the user's statistics page; only when the feeder is claimed |
| `cpu_temp_celcius` | number, °C | optional | temperature of the host CPU; the spelling is piaware's |
| `cpu_load_percent` | integer, % | optional | load of the host |
| `system_uptime` | integer, seconds | optional | uptime of the host |

A status object is `{"status": "green" | "amber" | "red", "message": "<text>"}`.
Use `status` for logic and show `message` as it is; the texts can change with a
new piaware version.

An unclaimed feeder is recognised by the absence of `site_url`. piaware also
writes `unclaimed_feeder_id` in that case; whoever has that ID can claim the
feeder, so since app 0.7.0 it is removed from the response on port 8081.
That removed a field without raising `contract_version`, which stayed 1: the
field was a secret that no integration could rightly use, and none existed.
An integration that meets it with an older app must not log or store it.
`site_url` contains the FlightAware user name and site number; redact it in
diagnostics.

Fixtures: `status.json` (claimed, everything green), `status_unclaimed.json`,
`status_offline.json` (no connection to FlightAware, no data from the decoder).

### 3.6 `/combined/data/aircraft.json` and `/combined/data/receiver.json`

Since app version 0.8.0. The same two documents as in 3.2 and 3.3, written by
the map decoder: a second dump1090-fa without a radio that combines this
receiver with the receivers the user listed in the option `extra_sources`.
Without extra sources it holds the same aircraft as `/data/aircraft.json`.

Differences with 3.3:

- An aircraft that several receivers hear appears once. There is no field
  that tells which receiver heard it.
- `messages` counts what the map decoder took in, which is the sum of all
  sources, and `rssi` is that of the message that arrived last, from whichever
  receiver.
- `mlat` can list fields for an aircraft that this receiver sees by ADS-B only,
  when the MLAT results of another receiver are included.
- `lat` and `lon` in `receiver.json` are the position of this receiver, also
  for aircraft that only another receiver hears.

`/combined/data/stats.json` exists as well, but the counters in its `local`
block stay zero (the map decoder has no radio); use 3.4 for statistics. `/health` and `/status.json`
are about this receiver only: a map decoder that is down, or an extra source
that is away, does not change them. To detect that, use `/components` (3.7);
before 0.15.0, compare `now` in `/combined/data/aircraft.json` with the clock.

Use `/data/` for sensors about this receiver, and `/combined/data/` to show or
count everything the user receives.

### 3.7 `/components`

Since app version 0.15.0. The state of every part of the app in one document:
what `/health` leaves out on purpose. Always status 200 while the web server
runs; a part that is down shows in the body, never in the status code. Nothing
in the app acts on it: the watchdog of Home Assistant and the health check of
the container keep looking at `/health` only. Poll at most once every ten
seconds.

| Field | Type | Meaning |
|---|---|---|
| `decoder.status` | string | the decoder of this receiver, by the rule of `/health`: `ok`, `stale` or `no_decoder` |
| `decoder.aircraft_json_age` | integer, seconds | as in `/health`; `-1` when the file does not exist |
| `map_decoder.status` | string | `ok` when the map decoder refreshed `/combined/data/aircraft.json` less than 60 seconds ago, otherwise `stale` |
| `map_decoder.aircraft_json_age` | integer, seconds | age of that file; `-1` when it does not exist |
| `map_decoder.aircraft` | integer or null | aircraft on the map of all receivers; `null` when the status is not `ok` |
| `history.status` | string | the history of the tar1090 map: `ok` when it was written less than 120 seconds ago, otherwise `stale` |
| `history.age` | integer, seconds | age of the newest piece of history; `-1` when there is none |
| `streams` | array | one object per stream of Beast data that the app fetches or passes on, see below; the order is fixed |
| `graphs.status` | string | `ok` when the statistics were written less than 300 seconds ago and a graph was drawn less than 600 seconds ago, otherwise `stale` |
| `graphs.statistics_age`, `graphs.drawn_age` | integer, seconds | age of the newest statistics and of the newest graph; `-1` when there are none |
| `graphs.last_save` | string | the last write of the statistics to storage: `ok`, `failed`, or `none` when there is no stored copy yet. After a start it is the save of before that start |
| `graphs.last_save_time` | integer, Unix seconds, or null | when that was; `null` with `none` |
| `app_version`, `contract_version` | | as in `/health` |

Each object in `streams`:

| Field | Type | Meaning |
|---|---|---|
| `from` | string | `external_receiver`: the receiver of `receiver_type: external`; `this_receiver`: the decoder of this app, on its way to the map; `extra_source`: an entry of the option `extra_sources` |
| `source` | integer or null | for `extra_source` the place of the entry in the option, counted from 1, the same number as in `/receiver/<n>/`; otherwise `null` |
| `data` | string | `aircraft` (the Beast port) or `mlat` (the port with MLAT results) |
| `to` | string | `decoder` or `map_decoder` |
| `status` | string | `connected`; `disconnected`: the source refuses, is away, or was dropped after 150 seconds of silence, and the app tries again every 5 or 30 seconds; `connecting`: only during the first attempt after a start |
| `since` | integer, Unix seconds | since when the stream has this status. Attempts while a source stays away do not change it |

The addresses of the receivers are not in this document. A stream with
`data: mlat` can be `connected` and silent for a long time: MLAT results only
come while that receiver takes part in MLAT. An entry of `extra_sources` that
the app refused at start is not in the list, and an entry that is the same as
another has one stream.

With `receiver_type: rtlsdr` there is no `external_receiver` stream, and
without extra sources the list has one entry, `this_receiver`.

Fixture: `components.json`.

## 4. Checking compatibility

| Field | Where | Use |
|---|---|---|
| `contract_version` | `/health`, `/components` | raised when a field in this document is removed or changes meaning; adding fields does not raise it |
| `app_version` | `/health`, `/components` | for diagnostics and for minimum-version checks |
| `version` | `/data/receiver.json` | dump1090-fa |
| `piaware_version`, `dump1090_version` | `/status.json` | piaware and the decoder |

An integration should refuse to set up when `contract_version` is higher than
the one it knows, and tell the user to update the integration.

## 5. Supervisor discovery

Checked in the Supervisor source (commit `96387b7`, `supervisor/api/discovery.py`
and `supervisor/apps/validate.py`): an app may send a discovery message for any
service name, as long as that name is listed under `discovery:` in its
`config.yaml`. The Supervisor has no fixed list of services. Core then starts a
config flow with source `hassio` for the integration whose domain equals the
service name. So discovery with an own service name works without changes to
the Supervisor.

The app does **not** send discovery yet. Without an integration to receive it
the message cannot be tested. When the integration exists, the app needs:

- `discovery: [<domain of the integration>]` in `config.yaml`;
- one request at start-up to `http://supervisor/discovery` with
  `{"service": "<domain>", "config": {"host": "<hostname>", "port": 8081}}`;
- an `async_step_hassio` in the config flow of the integration.

This can be added without raising `contract_version`.

## 6. What the app does not offer

- No write access and no commands.
- No push: the integration polls.
- No UAT (978 MHz) data.
- The pages `/`, `/tar1090/`, `/skyaware/` and `/graphs1090/` and everything below them, except
  the paths in section 3, are for people and can change with any version.
- The pages for other receivers (`/receiver/<n>/`, `/receivers.json`) exist behind ingress only;
  port 8081 answers 404 for them. The data below them is that of the other receiver, in its own
  format, and is not part of this contract.
- The Beast, SBS and MLAT result ports (30005, 30003, 30105) are raw data
  streams for other programs, not part of this contract.

## Recommendations for an integration

- Before building one: existing integrations and cards read the dump1090 JSON
  format from a URL (for example "ADSB Aircraft Tracker", "ADS-B Station" and
  the "fr24 card"). From Home Assistant Core they can use
  `http://<hostname>:8081/data/aircraft.json` without opening a port. Not tested.
- Do not hard-code the hostname (section 1); fall back to manual input.
- Start with `/health`: refuse a `contract_version` higher than the one the
  integration knows, and show `app_version` as the software version of the device.
- Useful sensors: aircraft total and with position from `aircraft.json`;
  messages per minute and signal level from `stats.json`; the maximum range
  is not in any file and has to be computed from the positions in
  `aircraft.json` and the position in `receiver.json`; the state of piaware,
  radio and MLAT from `/status.json`; a problem sensor from `/health`.
- Poll `aircraft.json` every 5 to 10 seconds and `stats.json` once a minute.
- Test against `tests/fixtures/`, which include the cases with missing
  fields. They are examples, not a complete list of what can occur: follow
  the "Present" columns above.
