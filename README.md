# PiAware app for Home Assistant

[![Lint](https://github.com/tedsluis/ha-app-piaware/actions/workflows/lint.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/lint.yaml)
[![Test](https://github.com/tedsluis/ha-app-piaware/actions/workflows/test.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/test.yaml)
[![Build](https://github.com/tedsluis/ha-app-piaware/actions/workflows/build.yaml/badge.svg)](https://github.com/tedsluis/ha-app-piaware/actions/workflows/build.yaml)

An unofficial Home Assistant app (formerly "add-on") that turns the machine
running Home Assistant into an ADS-B receiver. FlightAware, PiAware and
SkyAware are trademarks of FlightAware, LLC; this project is not made, endorsed
or supported by FlightAware.

- **dump1090-fa** reads an RTL-SDR stick on 1090 MHz and decodes the aircraft.
- **piaware** sends the data to [FlightAware](https://www.flightaware.com) and
  takes part in multilateration (MLAT).
- The map is in the Home Assistant sidebar: **tar1090**, and **SkyAware** for
  FlightAware's own view of the receiver.
- **graphs1090** draws how the receiver performs over hours, days and years.
- Other receivers on your network can be added to the tar1090 map, for one
  picture of everything you receive. Each receiver keeps feeding by itself.
  A map and the graphs of each of them can be shown as extra tabs.
- The local JSON (`aircraft.json`, `stats.json`, `/health`, `/components`) is available to
  Home Assistant and other apps; see [docs/CONTRACT.md](docs/CONTRACT.md).

![The tar1090 map with all receivers in the Home Assistant sidebar](docs/screenshot.jpg)

The tabs on top switch between the map of all receivers, SkyAware for this
receiver, the graphs, and a map and graphs of another receiver:

![The graphs of another receiver, shown as a tab](docs/screenshot-graphs.jpg)

One container, no privileged mode, no host network, no ports open on the host
unless you open them. **Status: experimental.**

## Requirements

- Home Assistant OS, Home Assistant 2026.2 or newer, on `aarch64` or `amd64`.
- An RTL-SDR stick (RTL2832U) with a 1090 MHz antenna.
- Optional: a free FlightAware account.

## Installation

1. In Home Assistant go to **Settings > Apps > Install app > ⋮ > Repositories**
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

## Development

- `tests/lint.sh` runs hadolint, shellcheck, yamllint, actionlint, the fixture
  check and the Home Assistant app linter in containers (`podman` by default,
  set `CONTAINER_ENGINE` to use another engine).
- `tests/build.sh [amd64|arm64]` builds the image and runs all tests (options,
  smoke test, feeder ID persistence, services, the combined map, graphs and
  the pages of other receivers). No hardware is used, and no test container
  has a route to the internet; the tests check that themselves.
  Building `arm64` on an x86 machine needs `qemu-user-static`.
- `tests/device.sh` checks a running installation: the AppArmor profiles and
  the stick, which the tests above cannot reach. It runs as root on the Home
  Assistant host and only reads; with `--deny` it also proves in a throw-away
  container what the decoder profile refuses. Run it after every change to
  `apparmor.txt` and after a Home Assistant OS update.
- `tests/packages.sh <image> <arch>` lists the Debian packages in an image
  without running it; the build workflow attaches that list to a release.
  `tests/published.sh` tests an image that was just pushed, fetched by its
  digest, and `tests/release-check.sh` decides whether a commit may become
  `main` (the tag and the image of its version must exist). The workflows run
  these two; see decisions D21 and D36.
- `tests/update-pins.sh` sets the pinned commits in the `Dockerfile`. Renovate
  does this for the FlightAware sources; the script is for the two that
  `piaware_builder` chooses.
- `tests/updates.sh <image> <arch>` reports packages in an image for which a
  newer version is offered. `tests/build.sh` ends with it; it is the one step
  that needs the internet after the build (`TESTS_OFFLINE=1` skips it).
  `TESTS_LONG=1 tests/services.sh <image> <arch>` adds the ten minutes without
  a stick.
  `tests/receivers.sh` opens the receiver pages in a headless browser
  (Chrome or Chromium, with podman) when there is one; `TESTS_BROWSER=required`
  makes a missing browser an error.
- Releases: bump `version` and the changelog, push the tag `v<version>` on the
  last commit of the pull request, wait for the workflow `Build`, run the check
  `Release check` again, merge with a merge commit. A release is built without
  a cache and the published image is tested before Home Assistant can see it.
  A tag is never moved: a release that failed is followed by the next patch
  version. See decisions D21 and D36.

## Verifying an image

The images are signed with [cosign](https://docs.sigstore.dev/) by the release
workflow of this repository, without a key of their own. To check one:

```sh
cosign verify ghcr.io/tedsluis/aarch64-app-piaware:<version> \
  --certificate-identity-regexp '^https://github.com/tedsluis/ha-app-piaware/' \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com
```

Use `amd64-app-piaware` for a PC. Home Assistant itself does not check this
signature. Each GitHub release lists the Debian packages in both images.

## Licence

The app is under the [MIT licence](LICENSE). The image bundles software of
FlightAware, Debian and others under their own licences; the list with sources
is at the end of [piaware/DOCS.md](piaware/DOCS.md). FlightAware, PiAware and
SkyAware are trademarks of FlightAware, LLC; this project is not made, endorsed
or supported by FlightAware.

## Support and security

Questions and bugs go to the
[issues](https://github.com/tedsluis/ha-app-piaware/issues). A security problem
is reported privately: see [SECURITY.md](SECURITY.md).
