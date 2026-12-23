# Progress

Read this file first in every session. The assignment is in
`~/ha-mgmt/piaware-app-prompt.md`; the rules for the system are in `~/ha-mgmt/AGENTS.md`.
Stop at the end of every phase and wait for the owner's approval.

## Status

| Phase | Status |
|---|---|
| 0 Exploration | done 2026-12-23, waiting for approval |
| 1 Skeleton | not started |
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

### Open questions for the owner

1. **aarch64 build.** Either install `qemu-user-static` on the workstation (owner does this,
   needs sudo), so both architectures build and smoke-test locally from phase 1; or build
   aarch64 only on the Yellow through the Supervisor in phase 4. Proposal: qemu, because
   otherwise the first aarch64 build happens on the production system.
2. **Web server split (D8).** Ingress port restricted to `172.30.32.2` plus an internal port
   8081 for the integration and the watchdog. Agree, or keep everything on 8080?
3. **Position (D10).** Take it from Home Assistant (`homeassistant_api: true`) or options only?
4. **`-cachedir /data/piaware` (D5)** instead of a symlink from `/var/cache/piaware`.
5. **Capability test in phase 5.** Switching on the Supervisor feature flags
   `app_drop_net_raw` and `app_reduced_capabilities` affects all apps. Alternative: test
   with `podman --cap-drop` only. To decide before phase 5.

### Next step

After approval: phase 1. Create the tree from 5.1 with a minimal `config.yaml`, a Dockerfile
with the pinned base image and a "hello" service, translations, icon and logo; add the
linters as `podman` containers and a lint workflow.

## Notes for the next session

- The clone is in `~/ha-app-piaware`. Push only after approval.
- Source checkouts used in phase 0 were temporary; clone again when needed
  (`flightaware/piaware`, `dump1090`, `piaware_builder` at `v11.1`; `home-assistant/supervisor`).
- Base image digest (multi-arch index, 2026-12-23):
  `sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e`.
- Repository ID when installed from GitHub: `367a24ff` for
  `https://github.com/tedsluis/ha-app-piaware` (hostname `367a24ff-piaware`); it is
  `594f1800` if the URL is added with `.git`. Local install: `local-piaware`.
