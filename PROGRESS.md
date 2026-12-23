# Progress

Read this file first in every session. The assignment is in
`~/ha-mgmt/piaware-app-prompt.md`; the rules for the system are in `~/ha-mgmt/AGENTS.md`.
Stop at the end of every phase and wait for the owner's approval.

## Status

| Phase | Status |
|---|---|
| 0 Exploration | done and approved 2026-12-23 |
| 1 Skeleton | done 2026-12-23 except the arm64 smoke test (needs qemu), waiting for approval |
| 2 Image with the software | not started |
| 3 Configuration and services | not started |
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

### Open

1. Owner installs qemu: `sudo dnf install qemu-user-static-aarch64`. Then run
   `tests/build.sh arm64`; it must end with `smoke test passed (arm64)`.
2. Licence MIT (D17): confirm or change.
3. The GitHub workflow has not run; nothing is pushed.

### Next step

After approval and a passing arm64 smoke test: phase 2. Work out the Dockerfile per 5.3:
arm64 from the FlightAware apt repository, amd64 from source in a builder stage; then the
smoke tests from the assignment (`dump1090-fa --version`, `piaware -v`, `rtl_test`, start
with `receiver_type: external`). Check that the image has no `/etc/init.d/dump1090*` (D5).

## Notes for the next session

- The clone is in `~/ha-app-piaware`. Push only after approval.
- Source checkouts used in phase 0 were temporary; clone again when needed
  (`flightaware/piaware`, `dump1090`, `piaware_builder` at `v11.1`; `home-assistant/supervisor`).
- Base image digest (multi-arch index, 2026-12-23):
  `sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e`.
- Repository ID when installed from GitHub: `367a24ff` for
  `https://github.com/tedsluis/ha-app-piaware` (hostname `367a24ff-piaware`); it is
  `594f1800` if the URL is added with `.git`. Local install: `local-piaware`.
