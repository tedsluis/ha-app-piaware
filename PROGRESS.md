# Progress

Read this file first in every session. The assignment is in
`~/ha-mgmt/piaware-app-prompt.md`; the rules for the system are in `~/ha-mgmt/AGENTS.md`.
Stop at the end of every phase and wait for the owner's approval.

## Status

| Phase | Status |
|---|---|
| 0 Exploration | done and approved 2026-12-23 |
| 1 Skeleton | done and approved 2026-12-23 |
| 2 Image with the software | done and approved 2026-12-23 |
| 3 Configuration and services | done 2026-12-23, approved |
| 4 Install on Home Assistant, test with the stick | done 2026-12-23, approved |
| 5 Hardening | done 2026-12-23, approved |
| 6 Contract and fixtures | done 2026-12-24, approved |
| 7 CI, releases, upgrade path | done 2026-12-24, approved |
| 8 Documentation and handover | done 2026-12-24, waiting for approval |

## Phase 0

Done, read-only. Results in `docs/verkenning.md`, decisions in `docs/decisions.md`.
Nothing was changed on the Yellow. Nothing was pushed.

Owner's answers (2026-12-23): qemu on the workstation (D15), web server split (D8), position
from Home Assistant (D10), `-cachedir` (D5). Still open, to decide before phase 5: test
without the capabilities by Supervisor feature flags or with `podman --cap-drop` only.

## Phase 1

Done: tree from 5.1 (without `apparmor.txt`, see D16, and without `docs/CONTRACT.md`,
phase 6), minimal `config.yaml` (version 0.1.0, option `log_level`), Dockerfile with the
pinned base image and a `hello` service under s6-rc.d, translations (en, nl), icon and logo,
lint workflow, `tests/lint.sh`, `tests/build.sh`, `tests/smoke.sh`.

Evidence:

- `tests/lint.sh`: hadolint, shellcheck, yamllint and the app linter all ok.
- `tests/build.sh amd64`: image builds (113 MB), smoke test passed.
- `tests/build.sh arm64`: image builds (the Dockerfile has no `RUN` yet), but the container
  cannot start: `exec format error`, because `qemu-user-static` is not installed.

Licence MIT approved by the owner on 2026-12-23.

## Phase 2

Done: multi-stage Dockerfile (D3). The runtime stage installs dump1090-fa and piaware from
the FlightAware apt repository on arm64 and from packages built in a builder stage on amd64,
plus `rtl-sdr` (for `rtl_test`) and `socat` (for the relay, D6). Services `dump1090-fa`
(with a `finish` script that stops the container after 5 failures or a configuration error)
and `beast-relay`. `HEALTHCHECK` on the age of `aircraft.json`. Options `receiver_type`,
`external_host`, `external_port`, `device_serial`, `gain`, `ppm`. Version 0.2.0.

Evidence, amd64:

- `tests/build.sh amd64`: builds in under 2 minutes, image 185 MB (base image 113 MB).
- Pinned: base image by digest; piaware 11.1, dump1090-fa 11.1, tcllauncher 1.10,
  mlat-client 0.2.13 (the build fails if `piaware_builder` pins something else);
  FlightAware repository package 1.3 by SHA-256. Debian packages are not pinned:
  librtlsdr0 2.0.2-2+b1, lighttpd 1.4.79-2, tcl-tls 1.8.0-2, socat 1.8.0.3-1+deb13u1.
- Two builds without cache gave the same package list and the same checksums for
  `dump1090-fa` and `piaware`.
- `tests/smoke.sh`: `dump1090-fa --version` (11.1, RTL-SDR only), `piaware -v` (11.1),
  `fa-mlat-client` and `faup1090` start, `rtl_test` reports no device, librtlsdr contains
  `libusb_detach_kernel_driver`, no init scripts for dump1090/piaware, piaware updates off,
  start with `receiver_type: external` to 192.0.2.1: container keeps running, logs
  "No Beast data from 192.0.2.1:30005", writes `aircraft.json`, health check passes, decoder
  runs as user `dump1090`, port 30005 listens, clean stop with exit code 0; an invalid
  `receiver_type` stops the container with a clear error.
- `tests/lint.sh`: all four linters ok.

Evidence, arm64 (under `qemu-user-static-aarch64` 11.1.3, installed by the owner):

- `tests/build.sh arm64`: builds in under 2 minutes, image 212 MB.
- Installed from the FlightAware apt repository on the plain Debian base image without
  problems: piaware 11.1, dump1090-fa 11.1 (RTL-SDR, bladeRF, HackRF, LimeSDR), with Debian's
  librtlsdr0 2.0.2-2+b1 and tcl-tls 1.8.0-2 (satisfies the `>= 1.7.22-2+fa1` dependency).
- `tests/smoke.sh`: the same checks as amd64, all passed.

Changes made while getting arm64 to work:

- One `packages` stage with a condition on `TARGETARCH` instead of a stage per architecture:
  buildah built the amd64 source stage for arm64 as well.
- The user bundle moved to `/etc/s6-overlay/user-bundles.d/user/contents.d`; the old place
  under `s6-rc.d/user` gives a deprecation warning in s6-overlay 3.2.3.2.
- The smoke test reads the decoder's uid from `/proc`, because under qemu the process name
  is that of the emulator.

Notes:

- `rsyslog` and `lighttpd` are installed as dependencies of the packages; rsyslog is never
  started, lighttpd becomes the web server in phase 3.
- amd64 has RTL-SDR support only (build profile `custom rtlsdr`); arm64 has all SDR types
  of the official package.
- In rtlsdr mode the decoder runs as root for now; least privilege is phase 3/5.

## Phase 3

Done (version 0.3.0):

- All options from 5.4, checked at start-up by `validate-options`; a wrong option is named
  in the log and the app stops before any service starts.
- `init-config` (oneshot): position (options, Home Assistant, FlightAware cache; D10, D19),
  `/etc/piaware.conf` through `piaware-config`, feeder ID order (D9), `/data/piaware`.
- Services `dump1090-fa`, `beast-relay`, `piaware` (user `piaware`, log through
  `log-filter`), `webserver` (lighttpd, user `www-data`, ports 8080 and 8081; D8).
- `/health` as a CGI script, and the `HEALTHCHECK` (D12).
- `config.yaml`: `usb`, `udev`, `tmpfs`, `homeassistant_api`, ingress on 8080 with panel,
  ports 8081, 30005, 30105, 30003 (all off by default).
- SkyAware: the two absolute `/status.json` requests are made relative at build time.

Evidence, identical for amd64 and arm64 (`tests/build.sh`):

- `tests/options.sh`: 27 option files (9 valid, 18 invalid, each invalid one must name the
  option); a container with invalid options logs every problem and stops.
- `tests/smoke.sh`: the phase 2 checks; log filter; position from the stand-in for Home
  Assistant with exactly one request and the token; piaware configuration; users of the
  three services; all endpoints on 8081; 8080 only for 172.30.32.2 (403 for others); POST
  and directory listing refused; no absolute paths left in SkyAware; no feeder ID or
  position in the log; `/health` 503 after the decoder is stopped for 66 seconds and 200
  again after it continues; clean stop.
- `tests/persistence.sh`: the ID in `/data` survives a restart and a new container; the
  option wins and does not overwrite the stored ID; a removed option does not linger; with
  an empty `/data` piaware can write a new ID.
- `tests/lint.sh`: all four linters ok.
- Image size: amd64 185 MB, arm64 212 MB.

Deviations from the assignment (all in `docs/decisions.md`):

- No `watchdog` key; the `HEALTHCHECK` does that job (D12). The app linter rejects the key.
- `ports` has `8081/tcp` instead of `8080/tcp` (D8).
- `backup: hot` is not written out: it is the default and the linter rejects defaults.
- The decoder runs as root with the stick (D18).
- Third position source: the location from FlightAware (D19).

Not tested, because it needs FlightAware or hardware (D20): logging in, receiving a new
feeder ID, MLAT, the stick, ingress through the real Supervisor, the `homeassistant_api`
permission. These belong to phase 4.

Known cosmetic point: piaware logs "ADS-B data program 'unknown process' is listening",
because as a non-root user it cannot see which process owns the port.

### Next step

Phase 4 needs explicit approval. First step there: full backup
`pre-piaware-installatie`, then copy `piaware/` to `/addons/piaware` on the Yellow, reload
the store, install (the Supervisor builds the arm64 image on the Yellow). Before that,
decide whether `device_serial` is set to the serial of the stick (the assignment says yes).

## Phase 4

Approved 2026-12-23. Done on the Yellow, version 0.3.0 (commit `97d0e19`):

- Backup `pre-piaware-installatie-20261223` (`a72222c1`, full, encrypted,
  1739 MB, 11 apps, job without errors). Recovery key in
  `~/ha-mgmt/backups/.pre-piaware-installatie-20261223.key` (mode 0600).
- `piaware/` copied to `/addons/piaware` (38 files, checksums equal to the
  commit), store reloaded, app `local_piaware` installed. Build time on the
  Yellow: 1 min 30 s. Rebuild with cached layers: 12 s. Rating shown: 7.
- Options: `device_serial` set to the stick's serial, `feeder_id` empty.

Evidence (step 5 and later):

| Check | Result |
|---|---|
| Stick found and opened | `rtlsdr: using device #0: Generic RTL2832U`, R820T tuner found |
| Kernel driver detached | log `Detached kernel driver`; interface driver `dvb_usb_rtl28xxu` -> `usbfs` |
| `aircraft.json` refreshes every second | four reads one second apart: `now` +1.0 s, `messages` +100 each, 6 aircraft with position |
| piaware connected to FlightAware | TLS validated, `logged in to FlightAware as user guest`, new feeder ID received and masked in the log, messages sent |
| Endpoints on 8081 | `/`, `/data/aircraft.json`, `/data/receiver.json`, `/data/stats.json`, `/status.json`, `/health` all 200; `/data/` 403; port 8080 from another container 403 |
| Position | taken from Home Assistant (`homeassistant_api` works), not logged |
| Feeder ID survives restart and rebuild | hash of the ID equal before, after `ha apps restart` and after `ha apps rebuild` |
| Kernel driver after stop | `dvb_usb_rtl28xxu` takes the stick back, `/dev/swradio0` returns; next start detaches again |
| Load after 10 minutes | about 5 % CPU, 16 MB memory |
| Host log | only the driver attach/detach lines; no hub or undervoltage messages |
| `ha resolution info` | unchanged (only `rpi_firmware_update_blocked`) |

Update to 0.3.1 on the Yellow (17:47): OpenStreetMap served "403 Access
blocked" tiles in the panel because Home Assistant sends
`Referrer-Policy: no-referrer` (D22). Fixed with a meta element; update took
66 s, feeder ID unchanged. The user confirmed at 19:01 that the map loads.

Claimed by the user at 19:11: piaware logged in again under the user's
account, `unclaimed_feeder_id` gone from `status.json`, mlat-client started.
MLAT: amber ("Local clock source is unstable") at 19:13, green
("Multilateration synchronized") at 19:17 and 19:18, one MLAT aircraft in
`aircraft.json`. After the location update piaware tried to restart
dump1090 and logged that it found no service, as designed.

Unplug test (user, 22:13): host log shows `USB disconnect` at 22:13:35.9
and the stick back at 22:13:40.6, so it was away for about 5 seconds.
dump1090-fa logged `probably lost the USB device, bailing out` and exited
(failure 1 of 5), was restarted at 22:13:42, detached the kernel driver and
received again. piaware and mlat-client reconnected by themselves; MLAT was
amber for a few minutes and green again at 22:18. The container was not
restarted; `/health` gave 200 at 22:14:38.

Not shown: an outage longer than the five restart attempts (about half a
minute). By design the container then stops; whether the Supervisor brings
it back belongs to the watchdog test in phase 5. Whether the claim page
recognises the feeder without the ID in the URL was not examined.

Phase 4 done 2026-12-23, waiting for approval.

Further finding for phase 5: the `finish` scripts sleep 5 s (dump1090-fa)
and 10 s (piaware), but s6 kills a finish script after 5 s
(`finish script lifetime reached maximum value`); set `timeout-finish` or
move the delay.

Findings for phase 5: the log hint about the claim button is still printed
after the feeder is claimed; the mlat-client start line shows the
`--udp-transport` server address and session key (not the feeder ID).

Cosmetic findings for a later phase: lighttpd logs
`open /etc/mime.types: No such file or directory` (content types are
correct anyway); `status.json` shows MLAT red until the feeder is claimed.

Rollback: `ha apps uninstall local_piaware`, remove `/addons/piaware`,
`ha store reload`. The kernel driver takes the stick back by itself.

## Phase 5

Approved 2026-12-23. Version on the Yellow: 0.4.2. Details in D23.

- Backup `pre-piaware-verharding-20261223` (`4b3da400`, full, encrypted, no
  job errors); key in `~/ha-mgmt/backups/` (mode 0600).
- Lint, options, smoke and persistence tests pass on amd64 and arm64, now
  without AUDIT_WRITE, MKNOD, NET_RAW and SETFCAP.

| Check on the Yellow | Result |
|---|---|
| Security rating | 8 (`apparmor: profile`); container runs under `local_piaware (enforce)` |
| Rights per process | decoder uid 0 with no capabilities; piaware, faup1090, mlat-client as `piaware`; lighttpd as `www-data`; log filter and idle relay as `nobody` |
| Host ports | none published (`PortBindings` empty) |
| Ingress through the Supervisor | `/`, scripts, flags, `/data/*.json`, `/status.json`, `/health` 200; 401 without session; no absolute paths |
| Watchdog off, decoder frozen | `/health` 503 after 60 s, container `unhealthy` after 2 min, no restart |
| Watchdog on, decoder frozen | Supervisor: "Watchdog found app PiAware is unhealthy, restarting" after 100 s; same feeder ID |
| Watchdog on, stick not found (wrong serial) | app stops after 5 attempts (about 30 s); Supervisor restarts it after 20 s, then 40 s |
| Backup and restore of this app only | backup `892b13e1` (67 MB); app uninstalled (data gone), restored in 17 s: same feeder ID hash, same options hash, Watchdog on, profile active, healthy |
| `ha resolution info` | unchanged |

Incident: the first profile (0.4.0) denied listing `/usr/lib/`, so piaware
could not find its Tcl packages and the app was down from about 22:36 to
22:42. Fixed in 0.4.1.

Deviations: `X-Forwarded-Prefix` does not exist in the Supervisor
(`X-Ingress-Path` does); the capability test ran on the workstation only;
Watchdog is now switched on for the app on the Yellow.

Left on the Yellow: test backup `892b13e1`, and the image
`local/aarch64-addon-piaware:0.4.1` that the Supervisor did not clean up.

Open for the user: repeat the unplug test with the stick away for a minute
(optional; the wrong-serial test covers the same path).

## Phase 6

Approved 2026-12-23 ("go on"), including one read from the Core container.
Version on the Yellow: 0.5.0.

- `docs/CONTRACT.md`: hostnames and how to find them, the five endpoints with
  fields, units and optional fields, version fields, discovery, limits.
- `/health` now reports `app_version` and `contract_version` (1), because no
  endpoint exposed the app version.
- `tests/fixtures/`: 11 files with a README. Position moved to 40.0, -30.0
  with all aircraft moved by the same offset; ICAO addresses, call signs and
  `site_url` replaced. Variants with missing optional fields: empty aircraft
  list, receiver without position, stats without `adaptive` and signal
  levels, status unclaimed (derived, not captured) and offline, health stale.
- `tests/fixtures.sh` (part of `tests/lint.sh`) checks the fixtures for valid
  JSON and for real UUIDs, statistics URLs, positions and ICAO addresses. A
  one-off comparison with the real values found nothing.
- From the Core container (`docker exec homeassistant curl`): `/`,
  `/data/aircraft.json`, `/data/stats.json`, `/data/receiver.json`,
  `/status.json` and `/health` on `http://local-piaware:8081` give 200 in
  about 3 ms; port 8080 gives 403.
- Discovery: possible with an own service name without Supervisor changes
  (D24); not implemented, because it cannot be tested without the integration.
- Backup before the update: `pre-piaware-contract-20261223` (`61b2c886`).

## Phase 7

Approved 2026-12-24 ("akkoord op alles"): push to `main`, publish images and a
release, switch the Yellow from the local app to the app from GitHub.

- Workflows: `Lint` (now also actionlint), `Test` (builds with podman on a
  runner of each architecture and runs the options, smoke and persistence
  tests), `Build` (home-assistant/builder actions, pinned by commit; publishes
  and signs on a tag `v<version>` and creates the GitHub release). All three
  green on `main`.
- `image: ghcr.io/tedsluis/app-piaware` in `config.yaml`.
- `renovate.json`: base image digest, piaware, dump1090-fa, tcllauncher,
  mlat-client, GitHub Actions, linter images. Not active until the owner
  installs the Renovate app on the repository.
- D21: versioning, breaking changes, option schema, release order (tag first,
  then `main`).

| Acceptance | Evidence |
|---|---|
| A trial release builds both architectures | `v0.6.0` and `v0.6.1`: jobs Build amd64 (about 4 min), Build aarch64 (about 2 min), manifest and release succeeded; `ghcr.io/tedsluis/app-piaware:0.6.1` is an index with arm64 and amd64, pullable without login; the smoke test passes on the published amd64 image |
| Switch from local to repository | Backup `pre-piaware-overstap-20261224` (`877c7a20`). Repository added (`367a24ff`), 0.6.0 installed in 12 s (pulled, not built), options copied plus `feeder_id` (hashes equal), local app stopped and set to manual start, new app started: 11 s without the receiver, same first eight characters of the feeder ID, logged in under the same account, rating 8, own AppArmor profile, no host ports, healthy |
| Upgrade test | Tag `v0.6.1` pushed first: the Yellow saw no update. After pushing `main` and a store reload: update in 21 s, started at the first attempt, options hash and stored feeder ID hash unchanged, Watchdog and start on boot unchanged, `/health` reports 0.6.1, piaware, radio and MLAT green, `ha resolution info` unchanged |

Deviations and findings:

- Publication is triggered by a tag instead of a release made by hand; the
  workflow creates the release (D21).
- The packages on GHCR were public right away; no action of the owner needed.
- Three throw-away containers of the AppArmor investigation of phase 5
  (2026-12-23 22:42, no network, no devices) were still running. They were
  started by this work and are stopped and gone. That is why the image
  `local/aarch64-addon-piaware:0.4.1` was still there.
- The start failure after the 0.4.1 update did not come back: install, start
  and update of the repository app worked at the first attempt.
- Workflow logs cannot be read without a GitHub login on the workstation
  (`gh` is not installed); results were read from the public API.

## Phase 8

Approved 2026-12-24. Renovate was activated by the owner (Dependency Dashboard
is issue 2; first pull request: tcllauncher 1.11, which must not be merged on
its own, see `renovate.json`).

- `piaware/DOCS.md`: requirements, installation, claiming, position and MLAT,
  every option, Watchdog, network, troubleshooting, known limitations,
  removing, moving from a local install, licences and sources. Log messages
  quoted in it were checked against the binaries in the image.
- `README.md` and `piaware/README.md` rewritten.
- `~/ha-mgmt/AGENTS.md` updated (app in the list, versions, what was cleaned
  up, open points); handover report given to the owner.
- No new app version: documentation is read from the repository.

Approved and done on 2026-12-24 after the handover: the local app
`local_piaware`, the folder `/addons/piaware`, the local images and the backups
`892b13e1`, `a72222c1`, `4b3da400`, `61b2c886` and `e58c7d6a` are removed. Kept:
`pre-piaware-overstap-20261224` (`877c7a20`). Renovate pull request 1 stays open
on purpose; its amd64 build fails by design (the tcllauncher check).

Ideas for later, not decided: an independent review, a screenshot in the
documentation (mind the receiver position), leaving `stage: experimental`, and
trying existing integrations before building one.

## After the handover (2026-12-24)

- Renovate ignores tcllauncher and mlat-client.
- Independent review: 16 findings, see D25. Version 0.7.0 fixes ten of them;
  tests added. Published with the tag `v0.7.0` (now gated on lint and tests)
  and installed on the Yellow: update in 14 s, options and feeder ID unchanged,
  no token in the service environment, only ports 30104 and 30005 open inside,
  `/status.json` without feeder key, piaware and radio green.
- 0.7.1: the decoder has its own AppArmor child profile (D25). Tested on the
  Yellow with a temporary local copy first, then released and installed; the
  decoder runs as `367a24ff_piaware//decoder (enforce)`.
- 0.7.2: the four smaller points of the review (D25). All 16 findings are closed.
  Installed on the Yellow on 2026-12-24 (update in 14 seconds, everything kept).
- After 0.7.2, without a new version (D26): Renovate now updates the pinned
  commits itself, `tests/update-pins.sh`, `tests/device.sh` (read-only part
  passes on the Yellow), documentation for a receiver on another machine and
  the MLAT results licence. The offered screenshot is not used: it shows the
  site marker and the distance column.
- The custom integration "ADS-B Station" (mirkin-pixel/ha-adsb-station 1.6.3)
  reads `http://367a24ff-piaware:8081/data/aircraft.json` from Core and creates
  53 entities with plausible values. Its PiAware feeder entry (host
  `367a24ff-piaware`, port 8081) was not added yet.

## Notes for the next session

- The clone is in `~/ha-app-piaware`. Pushing to `main` and tagging releases was
  approved on 2026-12-24. The running app is `367a24ff_piaware`.
- Source checkouts used in phase 0 were temporary; clone again when needed
  (`flightaware/piaware`, `dump1090`, `piaware_builder` at `v11.1`; `home-assistant/supervisor`).
- Base image digest (multi-arch index, 2026-12-23):
  `sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e`.
- Repository ID when installed from GitHub: `367a24ff` for
  `https://github.com/tedsluis/ha-app-piaware` (hostname `367a24ff-piaware`); it is
  `594f1800` if the URL is added with `.git`. Local install: `local-piaware`.
