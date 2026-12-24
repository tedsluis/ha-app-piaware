# PiAware app for Home Assistant

A Home Assistant app (formerly "add-on") that runs dump1090-fa and piaware in
one container: it reads an RTL-SDR stick on 1090 MHz, feeds FlightAware and
serves the SkyAware map and the local JSON.

**Status: experimental.** See [PROGRESS.md](PROGRESS.md).

## Installation

Add `https://github.com/tedsluis/ha-app-piaware` as a repository in the Home
Assistant app store and install **PiAware**. Images for `aarch64` and `amd64`
are published on GHCR. See [piaware/DOCS.md](piaware/DOCS.md).

## Development

- `tests/lint.sh` runs hadolint, shellcheck, yamllint and the Home Assistant
  app linter in containers (`podman` by default, set `CONTAINER_ENGINE` to
  use another engine).
- `tests/build.sh [amd64|arm64]` builds the image and runs all tests (options,
  smoke test, feeder ID persistence). No hardware and no internet is used.
  Building `arm64` on an x86 machine needs `qemu-user-static`.

Design decisions are in [docs/decisions.md](docs/decisions.md).
Versioning and the release procedure are in decision D21: bump `version` and the
changelog, push the tag `v<version>`, wait for the workflow `Build`, push `main`.
