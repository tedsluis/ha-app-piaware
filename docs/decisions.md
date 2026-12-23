# Design decisions

Each decision has a status: **fixed** (given in the assignment), **decided** (chosen during
the work, with the reason) or **open** (waiting for the owner). Evidence is in
`docs/verkenning.md`.

## D1. One app, one container — fixed

dump1090-fa, piaware and a small web server run in one container under s6-overlay v3.
No systemd in the container.

## D2. Base image — fixed

`ghcr.io/home-assistant/base-debian:trixie`, pinned by digest. It ships s6-overlay 3.2.3.2,
bashio 0.20.0 and tempio. `bookworm` is the fallback if trixie turns out not to work; the
FlightAware apt repository carries both.

## D3. Install route per architecture — decided

| Architecture | Route | Reason |
|---|---|---|
| aarch64 | FlightAware apt repository (`trixie`, `arm64`) | Official packages exist: piaware 11.1, dump1090-fa 11.1 |
| amd64 | Builder stage from FlightAware source (`piaware_builder`, `dump1090`, tag `v11.1`) | The apt repository only has `armhf` and `arm64` |

The route is chosen on `TARGETARCH`. No third-party packages or images.
Consequence: the two architectures are not byte-identical builds of the same packages. The
smoke tests run on both; hardware tests only on aarch64.

## D4. librtlsdr from Debian — decided

Debian builds `rtl-sdr` 2.0.2-2 with `-DDETACH_KERNEL_DRIVER=ON`, so the library releases
`dvb_usb_rtl28xxu` itself. No own build and no host blacklist unless phase 4 shows otherwise.

## D5. piaware configuration — decided

- `receiver-type other`, `receiver-host localhost`, `receiver-port 30005`.
- `allow-auto-updates no`, `allow-manual-updates no`. With these, piaware never runs
  `systemctl`, `reboot` or `halt` on request of FlightAware.
- One remaining call: when FlightAware sends a new receiver location, piaware tries to
  restart `dump1090` and finds no service. This only logs a line. The image must not contain
  `/etc/init.d/dump1090*`, so that this stays a no-op (checked in the smoke tests).
- piaware runs with `-plainlog -statusfile <tmpfs>/status.json -cachedir /data/piaware`.
  Using `-cachedir` directly replaces the symlink from `/var/cache/piaware` that the
  assignment describes; the result (all state in `/data`) is the same with one moving part
  less. **Deviation from 5.5, to be confirmed by the owner.**

## D6. External Beast source — decided

With `receiver_type: external`, dump1090-fa still runs, in `--net-only` mode, and a small
relay service copies the Beast stream from `external_host:external_port` to the local Beast
input port. piaware always talks to `localhost:30005`.

Reason: dump1090-fa cannot make outgoing connections, and skipping it would leave the app
without `aircraft.json`, SkyAware and a meaningful `/health`. With the relay every endpoint
and the health check behave the same in both modes. The relay reconnects with a delay and
logs when the source is unreachable; the container keeps running.

## D7. Volatile files — decided

`tmpfs: true`, JSON in `/tmp/dump1090-fa` and the piaware status file in `/tmp/piaware`.
`/run` is not a tmpfs in an app container on this system, so the alternative from the
assignment does not apply. To be re-checked in the running container in phase 4.

## D8. Web server access — decided, with an open point

The ingress guide requires the ingress port to accept connections from `172.30.32.2` only.
The integration, however, must reach the JSON over the internal network. Therefore two
listeners:

- port 8080: SkyAware and JSON for ingress, restricted to `172.30.32.2`;
- port 8081 (internal only, never published): `/data/*.json`, `/status.json`, `/health`,
  read-only, for the integration and the watchdog.

**Open:** the assignment puts the watchdog and the optional host port on 8080. With this
split the watchdog URL becomes `http://[HOST]:[PORT:8081]/health`, and the optional host
port for SkyAware needs its own unrestricted listener or is dropped. The owner decides.

## D9. Feeder ID — decided

Order: option `feeder_id`, then `/data/piaware/feeder_id`, then a new one from FlightAware.
piaware itself logs `my feeder ID is <full id>` when it receives a new one. The piaware
service therefore pipes its log through a filter that masks every UUID to its first eight
characters. The same filter protects against other lines that contain the ID.

## D10. Receiver position — open

Two options:

1. Options only: the user fills in `latitude` and `longitude`; empty means no position
   (no distance, no range rings). No extra rights.
2. Take the position from Home Assistant when the options are empty. This needs
   `homeassistant_api: true`, which lets the app act as an administrator on Core.

Proposal: option 2, because the security rating does not change and the app only does one
`GET /api/config` at start-up; the token never leaves the container. The owner decides.

## D11. Backup mode — decided

`backup: hot`. `/data` holds only the feeder ID, the cached location and the options; none
of these is written continuously, so there is nothing to corrupt and no reason to stop the
feed during a backup.

## D12. Health — decided

`/health` returns 200 when `aircraft.json` is younger than 60 seconds, otherwise 503.
Both mechanisms are used: the `watchdog` URL in `config.yaml` and a Docker `HEALTHCHECK`.
The Supervisor restarts an app whose container turns `unhealthy`, so the `HEALTHCHECK` is
not just cosmetic. Both only act when the user has switched on Watchdog for the app.

## D13. Language — decided

Code, comments, commit messages and user documentation are in English.
`docs/verkenning.md` and the phase reports are in Dutch, for the owner.

## D14. Versioning — to be written in phase 7
