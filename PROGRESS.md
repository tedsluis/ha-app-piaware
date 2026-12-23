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
| 3 Configuration and services | done 2026-12-23, waiting for approval |
| 4 Install on Home Assistant, test with the stick | not started (needs explicit approval) |
| 5 Hardening | not started |
| 6 Contract and fixtures | not started |
| 7 CI, releases, upgrade path | not started (push/publish needs approval) |
| 8 Documentation and handover | not started |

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

## Notes for the next session

- The clone is in `~/ha-app-piaware`. Push only after approval.
- Source checkouts used in phase 0 were temporary; clone again when needed
  (`flightaware/piaware`, `dump1090`, `piaware_builder` at `v11.1`; `home-assistant/supervisor`).
- Base image digest (multi-arch index, 2026-12-23):
  `sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e`.
- Repository ID when installed from GitHub: `367a24ff` for
  `https://github.com/tedsluis/ha-app-piaware` (hostname `367a24ff-piaware`); it is
  `594f1800` if the URL is added with `.git`. Local install: `local-piaware`.
