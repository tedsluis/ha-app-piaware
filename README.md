# PiAware app for Home Assistant

A Home Assistant app (formerly "add-on") that runs dump1090-fa and piaware in
one container: it reads an RTL-SDR stick on 1090 MHz, feeds FlightAware and
serves the SkyAware map and the local JSON.

**Status: under construction.** See [PROGRESS.md](PROGRESS.md).

## Development

- `tests/lint.sh` runs hadolint, shellcheck, yamllint and the Home Assistant
  app linter in containers (`podman` by default, set `CONTAINER_ENGINE` to
  use another engine).
- `tests/build.sh [amd64|arm64]` builds the image and runs all tests (options,
  smoke test, feeder ID persistence). No hardware and no internet is used.
  Building `arm64` on an x86 machine needs `qemu-user-static`.

Design decisions are in [docs/decisions.md](docs/decisions.md).
