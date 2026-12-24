# PiAware app for Home Assistant

[![Lint](https://github.com/tedsluis/ha-app-piaware/actions/workflows/lint.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/lint.yaml)
[![Test](https://github.com/tedsluis/ha-app-piaware/actions/workflows/test.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/test.yaml)
[![Build](https://github.com/tedsluis/ha-app-piaware/actions/workflows/build.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/build.yaml)

A Home Assistant app (formerly "add-on") that turns the machine running Home
Assistant into an ADS-B receiver:

- **dump1090-fa** reads an RTL-SDR stick on 1090 MHz and decodes the aircraft.
- **piaware** sends the data to [FlightAware](https://www.flightaware.com) and
  takes part in multilateration (MLAT).
- The **SkyAware** map is in the Home Assistant sidebar.
- The local JSON (`aircraft.json`, `stats.json`, `/health`) is available to
  Home Assistant and other apps; see [docs/CONTRACT.md](docs/CONTRACT.md).

One container, no privileged mode, no host network, no ports open on the host
unless you open them. **Status: experimental.**

## Requirements

- Home Assistant OS or Supervised on `aarch64` or `amd64`.
- An RTL-SDR stick (RTL2832U) with a 1090 MHz antenna.
- Optional: a free FlightAware account.

## Installation

1. In Home Assistant go to **Settings > Apps > App store > ⋮ > Repositories**
   and add:

   ```text
   https://github.com/tedsluis/ha-app-piaware
   ```

2. Install **PiAware** from the store, plug in the stick and start the app.
3. Claim the feeder at FlightAware and set its position there.

Everything else (options, claiming, MLAT, troubleshooting, removing) is in
[piaware/DOCS.md](piaware/DOCS.md), which is also the Documentation tab of
the app.

## Repository

| Path | Content |
|---|---|
| `piaware/` | The app: `config.yaml`, `Dockerfile`, services, AppArmor profile, documentation |
| `docs/CONTRACT.md` | The JSON endpoints, as a contract for an integration |
| `docs/decisions.md` | Design decisions with their reasons |
| `tests/` | Linters, tests and fixtures |
| `PROGRESS.md` | Log of how the app was built and tested |

## Development

- `tests/lint.sh` runs hadolint, shellcheck, yamllint, actionlint, the fixture
  check and the Home Assistant app linter in containers (`podman` by default,
  set `CONTAINER_ENGINE` to use another engine).
- `tests/build.sh [amd64|arm64]` builds the image and runs all tests (options,
  smoke test, feeder ID persistence). No hardware and no internet is used.
  Building `arm64` on an x86 machine needs `qemu-user-static`.
- Releases: bump `version` and the changelog, push the tag `v<version>`, wait
  for the workflow `Build`, push `main`. See decision D21.

## Licence

The app is under the [MIT licence](LICENSE). The image bundles software of
FlightAware, Debian and others under their own licences; the list with sources
is at the end of [piaware/DOCS.md](piaware/DOCS.md). This project is not made
or supported by FlightAware.
