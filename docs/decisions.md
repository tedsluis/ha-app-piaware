# Design decisions

Each decision has a status in its title: **fixed** (given in the assignment), **decided**
(chosen during the work, with the reason) or **open** (waiting for the owner). The evidence
was gathered in an exploration of the first installation before the work started; that
report and the build log are kept by the owner, outside this repository.

The text of a decision is history: it stays as it was written. The line **Status now**
under each title says whether it still holds, and which later decision changed or replaced
it. Read that line first.

## D1. One app, one container — fixed

**Status now:** valid.

dump1090-fa, piaware and a small web server run in one container under s6-overlay v3.
No systemd in the container.

## D2. Base image — fixed

**Status now:** valid. The fallback to `bookworm` and the remark about the FlightAware apt repository no longer apply: nothing comes from that repository since D40.

`ghcr.io/home-assistant/base-debian:trixie`, pinned by digest. It ships s6-overlay 3.2.3.2,
bashio 0.20.0 and tempio. `bookworm` is the fallback if trixie turns out not to work; the
FlightAware apt repository carries both.

## D3. Install route per architecture — decided

**Status now:** replaced by D40 (0.14.0): both architectures are built from source.

| Architecture | Route | Reason |
|---|---|---|
| aarch64 | FlightAware apt repository (`trixie`, `arm64`) | Official packages exist: piaware 11.1, dump1090-fa 11.1 |
| amd64 | Builder stage from FlightAware source (`piaware_builder`, `dump1090`, tag `v11.1`) | The apt repository only has `armhf` and `arm64` |

The route is chosen on `TARGETARCH`. No third-party packages or images.

Consequence: the two architectures are not byte-identical builds of the same packages. The
smoke tests run on both; hardware tests only on aarch64.

## D4. librtlsdr from Debian — decided

**Status now:** valid.

Debian builds `rtl-sdr` 2.0.2-2 with `-DDETACH_KERNEL_DRIVER=ON`, so the library releases
`dvb_usb_rtl28xxu` itself. No own build and no host blacklist unless phase 4 shows otherwise.

## D5. piaware configuration — decided

**Status now:** valid.

- `receiver-type other`, `receiver-host localhost`, `receiver-port 30005`.
- `allow-auto-updates no`, `allow-manual-updates no`. With these, piaware never runs
  `systemctl`, `reboot` or `halt` on request of FlightAware.
- One remaining call: when FlightAware sends a new receiver location, piaware tries to
  restart `dump1090` and finds no service. This only logs a line. The image must not contain
  `/etc/init.d/dump1090*`, so that this stays a no-op (checked in the smoke tests).
- piaware runs with `-plainlog -statusfile <tmpfs>/status.json -cachedir /data/piaware`.
  Using `-cachedir` directly replaces the symlink from `/var/cache/piaware` that the
  assignment describes; the result (all state in `/data`) is the same with one moving part
  less. Deviation from 5.5 of the assignment, approved by the owner on 2026-12-23.

## D6. External Beast source — decided

**Status now:** valid. The decoder is started with `--device-type none`, not `--net-only`; the relay was changed by D35 (keepalive) and D37 (a script of its own, user nobody).

With `receiver_type: external`, dump1090-fa still runs, in `--net-only` mode, and a small
relay service copies the Beast stream from `external_host:external_port` to the local Beast
input port. piaware always talks to `localhost:30005`.

Reason: dump1090-fa cannot make outgoing connections, and skipping it would leave the app
without `aircraft.json`, SkyAware and a meaningful `/health`. With the relay every endpoint
and the health check behave the same in both modes. The relay reconnects with a delay and
logs when the source is unreachable; the container keeps running.

## D7. Volatile files — decided

**Status now:** valid.

`tmpfs: true`, JSON in `/tmp/dump1090-fa` and the piaware status file in `/tmp/piaware`.
`/run` is not a tmpfs in an app container on this system, so the alternative from the
assignment does not apply. To be re-checked in the running container in phase 4.

## D8. Web server access — decided

**Status now:** changed by D25 (port 8081 gives `status.json` without the ID of an unclaimed feeder), D29 (the paths, tar1090), D30 (graphs) and D38 (receiver pages, ingress only). Port 8081 now serves the maps, the graphs and the JSON.

The ingress guide requires the ingress port to accept connections from `172.30.32.2` only.
The integration, however, must reach the JSON over the internal network. Therefore two
listeners:

- port 8080: SkyAware and JSON for ingress, restricted to `172.30.32.2`;
- port 8081 (internal only, never published): `/data/*.json`, `/status.json`, `/health`,
  read-only, for the integration and the watchdog.

Approved by the owner on 2026-12-23.

Worked out in phase 3: port 8081 serves the same read-only content as 8080 (SkyAware, JSON,
status, health). It is the port the integration uses, and the port a user can publish on
the host for SkyAware without a Home Assistant login. The assignment lists `8080/tcp` in
`ports`; that became `8081/tcp`, because a published 8080 would refuse every client. Other
apps on the internal network can reach 8081; it only serves data that is not secret within
the installation. Only GET and HEAD are accepted.

## D9. Feeder ID — decided

**Status now:** valid.

Order: option `feeder_id`, then `/data/piaware/feeder_id`, then a new one from FlightAware.
piaware itself logs `my feeder ID is <full id>` when it receives a new one. The piaware
service therefore pipes its log through a filter that masks every UUID to its first eight
characters. The same filter protects against other lines that contain the ID.

## D10. Receiver position — decided

**Status now:** changed by D39 (the request goes over the socket of the Supervisor) and D41 (no token is issued any more).

When `latitude` and `longitude` are empty, the app takes the position from Home Assistant
with one `GET /api/config` at start-up. This needs `homeassistant_api: true`, which lets the
app act as an administrator on Core. Accepted because the security rating does not change,
the token never leaves the container and the app makes no other call. Approved by the owner
on 2026-12-23.

Corrected in D39 (0.13.0): besides the token there is a socket of the Supervisor in every
app, which needs no token. The request now goes over that socket.

## D11. Backup mode — decided

**Status now:** the mode stands; its reason was replaced by D31 and corrected by D37.

`backup: hot`. `/data` holds only the feeder ID, the cached location and the options; none
of these is written continuously, so there is nothing to corrupt and no reason to stop the
feed during a backup.

## D12. Health — decided

**Status now:** changed by D37: a third state `no_decoder`, more fields, and the `HEALTHCHECK` asks the web server.

`/health` returns 200 when `aircraft.json` is younger than 60 seconds, otherwise 503, with a
small JSON body (`status`, `aircraft_json_age`).

Restarting a hanging app is left to the Docker `HEALTHCHECK` (same test, on the file). The
Supervisor restarts an app whose container turns `unhealthy`, when the user has switched on
Watchdog. The `watchdog` key from the assignment is **not** used: the app linter
(`frenck/action-addon-linter` 2.21.3) rejects it as obsolete in favour of `HEALTHCHECK`, and
two mechanisms for the same restart add nothing. The Supervisor itself still supports the
key. Deviation from 5.2; to be shown working in phase 5.

## D13. Language — decided

**Status now:** valid.

Code, comments, commit messages and user documentation are in English.
The exploration and the phase reports are in Dutch, for the owner.

## D14. Options are read from `/data/options.json` — decided

**Status now:** valid.

Scripts read the options with `jq` from the file the Supervisor writes, not with
`bashio::config`. bashio 0.20.0 fetches the options through the Supervisor API, which makes
the container unusable in a test without a Supervisor. bashio is still used for logging.

## D15. aarch64 builds — decided

**Status now:** valid. Since D40 the arm64 build also compiles the FlightAware software, which takes about 15 minutes more under emulation.

Both architectures are built and smoke-tested on the workstation with `podman`; arm64 runs
under `qemu-user-static`, which the owner installs. Approved on 2026-12-23.

## D16. AppArmor profile comes in phase 5 — decided

**Status now:** carried out in D23; the profile was extended in D25 (a child profile for the decoder) and narrowed in D39.

Until then there is no `apparmor.txt`, so the app runs under the default Docker profile.
An untested profile in the first install on real hardware would mix two sources of failure.

## D17. Licence — proposed

**Status now:** carried out: MIT. The licences of the bundled software are in `DOCS.md` and, by commit, in `SOURCES.txt` (D40).

MIT for the files in this repository. The image bundles software under other licences
(dump1090-fa: GPL-2.0-or-later, piaware: BSD); these are listed in phase 8.

## D18. Decoder user — decided for now

**Status now:** replaced by D39: the decoder is never root.

With `receiver_type: external` the decoder runs as user `dump1090`. With the stick it runs
as root: the USB device nodes belong to root, and changing their owner from inside the
container would change them on the host. Revisit in phase 5 with the real hardware.

## D19. Position fallback — decided

**Status now:** valid.

Order: the options, Home Assistant, the location FlightAware sent earlier
(`/data/piaware/location.env`, written by piaware after the feeder is claimed). The third is
an addition to the assignment. The file is parsed, not sourced, because it is not written by
root. piaware cannot restart the decoder, so a changed FlightAware location is picked up at
the next start of the app.

## D20. Tests never reach FlightAware — decided

**Status now:** valid, tightened by D35: no test container has a route to the internet. A new feeder ID was received on the device in phase 4.

The tests run on a container network without internet, with the Supervisor's subnet and a
stand-in for the Supervisor. piaware cannot log in there, so no test creates a feeder at
FlightAware. Consequence: receiving a *new* feeder ID is first exercised in phase 4.

## D21. Versioning, releases and upgrades — decided (phase 7)

**Status now:** valid. Extended by D36 (the order is checked, a release is tested before it is offered) and changed by D40 (no apt repository); three statements are made precise in D41.

**Version numbers.** Semantic versioning of the app, independent of the piaware version
(the changelog names the bundled versions). While `stage: experimental` the major is 0.

| Part | When |
|---|---|
| major | A breaking change, see below |
| minor | New option, new field or endpoint, new piaware or dump1090-fa release |
| patch | Fixes, new base image, documentation |

**Breaking change.** Anything after which an installation that worked needs action from
the owner or from the integration: an option removed or renamed without migration, a
default that changes what is sent to FlightAware or what is open on the network, another
port number, a higher `contract_version`, a change of the data in `/data` that an older
version cannot read. Every such version is listed in `breaking_versions` in `config.yaml`.
Verified in the Supervisor source (`apps/app.py`, `auto_update_available`): the Supervisor
then refuses to cross that version with an automatic update; a manual update stays
possible. (Only reliable from the Supervisor release after 2026.12.4, see D41.) The changelog entry of a breaking version starts with what the owner has to do.

**Option schema.** Verified in the Supervisor source (`apps/options.py`, `apps/app.py`):
the stored options of the user are merged over the defaults in `options`, an unknown key
is dropped with a warning, and a missing key fails unless its type ends in `?`.
So:

- A new option is optional (`?`) or gets a default in `options`. Existing installations
  then start without a visit to the configuration page.
- An option is never removed or renamed in a minor version. For a rename the old key
  stays in the schema as optional, the start-up script reads it when the new key is
  empty and writes a warning to the log; the old key goes in the next major version.
- The range of an option is never narrowed in a minor version.
- The start-up script validates again (D14) and names the option that is wrong.

**Data in `/data`.** `/data/piaware/feeder_id` keeps its place and format. A change of
layout is migrated by the start-up script, idempotent, and counts as breaking when an
older version cannot read the result. Going back to an older version is done by restoring
the backup that the Supervisor makes before an update. (It always makes one before an
automatic update; before a manual update it is a choice of the user, see D41.)

**Releases.** The image is published by the workflow `Build` when the tag `v<version>`
is pushed; the tag must equal `version` in `config.yaml` and the changelog must have an
entry, otherwise the workflow stops. An existing image tag is never overwritten
(`skip-existing`). The workflow then creates the GitHub release with the changelog entry
as notes. A tag instead of a release made by hand, because a release made with the
workflow token does not start other workflows, and a tag can be pushed with the SSH key.

Order: push the tag first, wait for the workflow, then push `main`. The Supervisor reads
the version from `main`; in this order it never sees a version without an image.
With a pull request: tag the last commit of the branch, wait, then merge with a merge
commit (squash and rebase are switched off in the repository: they would put another
commit on `main` than the one the image was built from).

Since 0.10.2 the order is checked, see D36. A tag `v*` cannot be moved or deleted
(ruleset "release tags") and a release cannot be changed (immutable releases). So a
release that went wrong is never repaired in place: when the workflow fails before the
multi-arch image exists, nothing was offered to anyone, and the next patch version is
released; the failed tag stays as it is.

**Images.** `ghcr.io/tedsluis/app-piaware` is the multi-arch image the Supervisor pulls;
`ghcr.io/tedsluis/aarch64-app-piaware` and `amd64-app-piaware` are the per-architecture
images it points to. Tags: the version and `latest`. Signed with cosign (keyless, the
identity is the workflow in this repository). The packages must be public; that is a
setting on GitHub that only the owner can change.

**Dependencies.** Renovate (`renovate.json`) proposes updates for the base image digest,
piaware_builder, piaware, dump1090-fa and dump978 (grouped: they must be the same
version), tar1090, its aircraft database and graphs1090 (monthly), the GitHub Actions,
and since 0.10.2 the linter images with their digest and the app linter in
`tests/lint.sh`. Renovate waits a week after a release before it proposes it. Renovate
cannot bump the app version or write the changelog; the pull request says so.

Not managed by Renovate (corrected 2026-12-27; this text said otherwise before):
tcllauncher and mlat-client, which piaware_builder chooses and `tests/update-pins.sh`
sets; until 0.13.0 the package of FlightAware's apt repository on aarch64; the Debian packages; the
JavaScript libraries inside tar1090, SkyAware and graphs1090. The Debian packages are
covered by D36.

**Local install and repository install.** The same app from the folder for local apps
(`/local_apps`, formerly `/addons`) and from
GitHub are two apps for the Supervisor (`local_piaware` and `367a24ff_piaware`), each with
its own `/data`. A backup of one cannot be restored as the other. The feeder ID moves with
the option `feeder_id`; `DOCS.md` describes the steps.

## D22. Referrer policy for the map tiles — decided (phase 4)

**Status now:** valid; since D27 the same change is made to tar1090.

Home Assistant answers every request, ingress included, with `Referrer-Policy: no-referrer`.
SkyAware then asks OpenStreetMap for tiles without a referrer, and OpenStreetMap answers such
pages with "403 Access blocked" tiles (seen on the Yellow on 2026-12-23). The build adds
`<meta name="referrer" content="strict-origin-when-cross-origin">` to SkyAware's `index.html`.
A meta element overrides the header for that document. Tile servers then see only the origin
of the Home Assistant page, not the ingress path with its token.

## D23. Hardening results — decided (phase 5)

**Status now:** changed by D25 (child profile), D37 (health) and D39 (decoder user, narrower profile); two statements are corrected in D41 (the ingress header, and "does not log denials": it does, in the audit journal).

- **AppArmor (D16).** `piaware/apparmor.txt` lists what the app may do; there is no blanket
  `file,` rule. The image is read-only for the app, writes go to `/data`, `/tmp`, `/run` and
  `/etc/piaware.conf`. Devices: only `/dev/bus/usb`. Capabilities: chown, dac_override,
  dac_read_search, fowner, kill, setgid, setpcap, setuid, all for s6-overlay and the init
  service. The HAOS kernel does not log denials, so a profile is debugged with a throw-away
  container: `docker run --rm --network none --security-opt apparmor=local_piaware ...`.
- **The Supervisor loads a profile only on install and update**, not on rebuild. A changed
  profile therefore needs a new version. Once, the first start after such an update still
  failed and a second start worked (0.4.0 to 0.4.1); to be checked again in phase 7.
- **Decoder user (D18).** Replaced by D39 (0.13.0): the decoder is the user `dump1090`
  with the group of the device files. Until 0.12.0: with the stick the decoder keeps uid 0,
  because the USB device nodes are `root:root 0664` and belong to the host. It starts through
  `setpriv --bounding-set -all --inh-caps -all --no-new-privs`: no capabilities at all.
  Detaching the kernel driver works without capabilities. All other long-running processes
  run as `piaware`, `www-data`, `dump1090` (external) or `nobody`.
- **Capabilities the Supervisor plans to drop.** The tests always start the container with
  `--cap-drop` for AUDIT_WRITE, MKNOD, NET_RAW and SETFCAP. Not tested on the Yellow: the
  feature flags there apply to every app.
- **Health (D12).** Shown on the Yellow: with Watchdog on, the Supervisor restarts the app
  when the container turns `unhealthy` (100 s after the decoder froze) and when the
  container exits with an error (after 20 s, then 40 s). With Watchdog off it does neither.
  The `HEALTHCHECK` is the only thing that reports a hanging decoder; there is no `watchdog`
  key.
- **Ingress.** The Supervisor sends `X-Ingress-Path`, not `X-Forwarded-Prefix`. The app needs
  neither: every path in SkyAware is relative. (Outdated since Home Assistant 2026.12, see
  D41.)

## D24. Contract for the integration — decided (phase 6)

**Status now:** valid. Since D41 a test compares the fixtures with the image.

- The contract is `docs/CONTRACT.md`, version 1. `/health` carries `contract_version` and
  `app_version`; adding fields does not raise the contract version.
- Supervisor discovery works for any service name that the app lists under `discovery:`
  (Supervisor source, `api/discovery.py`). It is not implemented: there is no integration to
  receive the message, so it cannot be tested. The contract says what to add later.
- Fixtures are real responses with the position moved and identifiers replaced; the call
  signs and ICAO addresses are replaced too, because together with the time they show the
  region of the receiver.

## D25. Independent review — decided (2026-12-24)

**Status now:** valid as a record of 0.7.0 to 0.7.2. Later changes: the token (D39, D41), the stop after five attempts without a stick (D37), the decoder as uid 0 (D39), commits checked on amd64 only (D40: both architectures).

A separate reviewer read the repository after phase 8 and reported 16 findings. Fixed in
0.7.0, each with a test where one is possible:

| Finding | Fix |
|---|---|
| The Supervisor token (administrator on Core, D10) was in the environment of every service | `init-config` removes it from `/run/s6/container_environment` when it is done; the services start after that |
| `/status.json` on 8081 gave the full ID of an unclaimed feeder, against D8 | 8081 serves it through `status.cgi`, which drops `unclaimed_feeder_id`; ingress keeps the file as it is, for the claim button |
| The decoder listened on 30001 and 30004 for anyone on the internal network | `--net-ri-port 0`; 30004 only with an external source. 30104 stays: piaware delivers the MLAT results there and dump1090-fa has no bind address per port |
| A service killed by a signal was restarted without limit and without a log line | `finish` reads the signal; only SIGHUP, SIGINT and SIGTERM are a normal stop |
| The failure count of the decoder never went down | it starts again after ten minutes of running |
| `init-config` followed a link when it set the owner of the stored feeder ID | `chown -h`, and anything but a regular file is removed |
| The relay wrote its error file as root in `/tmp` | moved to `/run/piaware-app` |
| A tag published without lint and tests for that commit | `Build` calls `Lint` and `Test` for a tag and builds only when both pass |
| Renovate's note gave the release steps in the wrong order | corrected to D21 |
| The documentation said `/health` and the Watchdog detect "no data" | reworded: they detect a decoder that hangs or keeps crashing |

Fixed in 0.7.1: **the decoder could undo its own confinement.** It runs as uid 0 without
capabilities (D18), but it owned the service directories in `/run`, where the main
profile allows writing and executing. The decoder now has a child profile, `decoder`,
entered through `/usr/local/lib/piaware-app/run-decoder`. The change of profile has to
happen at that script and not at `dump1090-fa` itself: `setpriv` sets no-new-privileges,
and after that the kernel refuses a change of profile. The Supervisor only renames the
profile on the line that starts with `profile` in column 0, so the nested profile keeps
its name. The file list comes from an `strace` of the decoder.

Shown on the Yellow, first with a temporary local copy of the app so that the installed
app stayed available: the decoder runs as `<slug>//decoder (enforce)`, receives, writes
its JSON, restarts cleanly and MLAT synchronises. In a container started inside the
child profile, writing to `/run`, `/data`, `/tmp` and `/etc/piaware.conf`, reading
`/etc/piaware.conf`, `/data` and `/proc/1/environ`, and running `curl`, `cat` or
`piaware-config` are all denied; the same commands are allowed in the main profile.

Fixed in 0.7.2, the remaining points:

- The amd64 build checks every FlightAware checkout against a commit (`*_COMMIT` in the
  Dockerfile), including the five repositories that `sensible-build.sh` clones. A moved
  tag now stops the build. The commits have to be updated by hand with a new piaware.
- `Build` has two build jobs: one for pull requests and `main` with a read-only token,
  one for tags that may push and sign.
- `tests/services.sh`: the RTL-SDR branch without a stick (five attempts, stop with an
  error), the order of the position sources, a hostile `location.env`,
  `json_location_accuracy: 0`, and the log lines of piaware through the filter of the
  real service, with a stand-in for piaware. With the filter replaced by `cat` the full
  ID shows up in the log, so this test can fail.
- An IPv6 address as `external_host` works; `host:port` in that field is refused.

Not covered by a test, because it needs the device: the AppArmor profiles and the stick.

## D26. Pins that update themselves, and a test for the device

**Status now:** valid. Since D40 the pins hold for both architectures.

- **Pins.** The versions and commits of the FlightAware sources are declared once, before
  the first `FROM`, as pairs that Renovate understands (`currentValue` and
  `currentDigest`). A pull request for a new piaware therefore brings the new commits.
  tcllauncher and mlat-client are different: `piaware_builder` chooses them, so Renovate
  cannot know the right version. The build names the mismatch (`VERSION MISMATCH`,
  `PIN MISMATCH`) and `tests/update-pins.sh` rewrites those lines. A workflow that
  commits to the pull request by itself was rejected: it needs a token that can write
  to branches, for something that happens once in years.
- **Device test.** `tests/device.sh` checks on a real installation what CI cannot: the
  profile of each process, capabilities, the stick, reception and the connection to
  FlightAware; with `--deny` what the decoder profile refuses. It is not part of CI.
- **Screenshot.** `docs/screenshot.jpg` shows the site marker and the distance column.
  The owner chose to publish it as it is: with `json_location_accuracy: 1` the marker is
  rounded to about a kilometre.

## D27. Software that is not FlightAware's: tar1090 — decided (2026-12-26)

**Status now:** valid, except the last point but one: the aircraft database came in D32 and was replaced in D40. graphs1090 followed in D30.

D3 says "no third-party packages or images". tar1090 (wiedehopf, GPL-2.0-or-later) is
the exception, approved by the owner: it is the map that can show several receivers
with their tracks, and it is a web page and one shell script, not a decoder. graphs1090
will follow under the same exception.

- tar1090 has no releases and no tags. It is pinned to a commit of its master branch
  (`TAR1090_COMMIT` in the Dockerfile) and downloaded as the archive of that commit.
  Renovate proposes the newest commit once a month; such a pull request is never merged
  automatically and runs all tests.
- Only `html/`, `tar1090.sh`, `LICENSE` and `version` are taken. Its install script is
  not used: no systemd unit, no cache busting, no download at run time. Because the
  file names keep no version, the web server answers the pages with
  `Cache-Control: no-cache`.
- One change: the referrer policy of D22, for the map tiles behind ingress.
- The aircraft database (`tar1090-db`) is left out for now; types are not shown.
- Measured on the workstation before the work: tar1090 and graphs1090 both run on the
  JSON of dump1090-fa; the history of days and the heatmap need readsb and are out of
  scope.

## D28. Other receivers on the map: a map decoder — decided (2026-12-26)

**Status now:** valid. Changed by D35 (keepalive and time limits of the relays) and D37 (what holds for the ports on the internal network).

**The rule.** piaware and its MLAT client must only ever see the data of one receiver.
MLAT works with the clock of that receiver; a stream that mixes two receivers makes the
results useless. So a second receiver is never added to the decoder that piaware reads.

**The design.** A second dump1090-fa without a radio, the map decoder (service
`map-decoder`), combines the sources for the map only:

- It listens on `127.0.0.1:31004` (Beast in) and has no output port at all: no Beast,
  raw or SBS output, so nothing can feed from it, by mistake or otherwise. A test reads
  the listening sockets of the container and fails on any other.
- The service `map-feed` runs one one-way relay (`socat -u`) per stream: the Beast
  output of the receiving decoder, and the Beast port and optionally the MLAT results
  port of every entry in the option `extra_sources`. A source that is away is retried
  every 30 seconds and reported once, then every twentieth attempt.
- The MLAT results of this receiver do not pass the receiving decoder (it does not
  forward them, and must not): piaware delivers them to both decoders through
  `mlat-results-format`.
- It runs always, also without extra sources. One code path is tested, and the map and
  `/combined/data/` behave the same for everyone. Approved by the owner.
- It only serves the map. When it fails it is restarted after ten seconds without a
  limit; the app keeps receiving and feeding, and `/health` and the `HEALTHCHECK` do not
  look at it.
- `extra_sources` is pulled by the app, so no port is opened on the Home Assistant
  machine. At most eight entries; the app itself (`localhost`, its own host name) is
  refused.

**Not chosen.** readsb or the ultrafeeder image as decoder: more to build and to
confine, and it does not remove the need for a decoder per receiver plus one for the
map. One decoder for everything: breaks MLAT, see the rule.

Shown on the workstation before the work, with the real receivers read over ssh: the
map decoder showed exactly the union of both receivers in five measurements, and the
MLAT positions of both.

## D29. Pages and paths — decided (2026-12-26)

**Status now:** valid for the paths. Added since: `/graphs1090/` (D30) and `receiver/<n>/` behind ingress (D33, then D38). The two points "not yet shown" were shown before 0.8.0 was released.

| Path | Content |
|---|---|
| `/` | A small page of this app with a bar and a frame: "All receivers", "This receiver" |
| `/tar1090/` | tar1090 on the map decoder |
| `/skyaware/` | SkyAware on the receiving decoder, with the claim button (D8) |
| `/data/`, `/status.json`, `/health` | Unchanged: this receiver (contract version 1) |
| `/combined/data/` | New in the contract: the JSON of the map decoder |

- SkyAware stays, approved by the owner: it is FlightAware's view of this receiver and
  the only place with the claim button and the state of MLAT.
- tar1090 cannot be at `/`: it reads `data/` relative to its own page, and `/data/` is
  the contract for this receiver. For the same reason SkyAware moved from `/` to
  `/skyaware/`.
- The start page is plain HTML with relative links only; without JavaScript the links
  still work.
- Adding `/combined/data/` does not raise `contract_version` (D24).
- 0.8.0 is not a breaking version in the sense of D21: no option changed, nothing else
  is sent to FlightAware, nothing else is open on the network, the contract paths did
  not move. The panel title changed from SkyAware to PiAware.

Not yet shown, and needed before a release: the AppArmor profile with the new services
on a real installation (`tests/device.sh`), and the pages behind ingress in a browser.

## D30. Graphs: graphs1090 — decided (2026-12-26)

**Status now:** valid. Measured on the Yellow on 2026-12-28: the whole app uses 121 MB.

Approved by the owner with the plan for two receivers (B3, B6). The exception of D27
also covers graphs1090 (MIT): pinned to a commit, followed by Renovate once a month.

- **What it measures.** The receiving decoder (`/tmp/dump1090-fa`), not the map decoder:
  the graphs are about this receiver and its antenna. Shown on the workstation: on the
  map decoder the range and signal graphs mean nothing.
- **Unchanged upstream scripts.** They expect fixed paths, which the image provides as
  links: `/usr/share/graphs1090` (the files are in `/usr/local/share`, where the
  AppArmor profile allows running), its `html` (changed at start-up by `boot.sh`, so a
  copy in `/tmp`), `/run/collectd` and `/run/graphs1090` (in `/tmp`), and
  `/var/lib/collectd/rrd` (`/data/graphs1090`). `collectd.conf` and the settings file
  are made from upstream's at build time with checked replacements, so that an update
  that changes them stops the build instead of going unnoticed.
- **Database in memory, copy in /data.** collectd writes about 40 files every minute.
  They live in `/tmp` (tmpfs, about 25 MB). Upstream's `readback.sh` reads the copy at
  start-up; `writeback.sh` writes it when collectd stops and once an hour (service
  `graphs-save`): one compressed file, written next to the old one and renamed. Not
  written every minute: many installations run from a memory card.
- **A copy that cannot be read is never overwritten.** `writeback.sh` refuses when the
  read at start-up did not finish, and collectd is not started in that case.
- **A failing collectd never delays a stop.** s6 waits for a finish script, so the pause
  before a restart is taken by the run script, which a stop ends at once. Found on arm64,
  where collectd did not start at first: `collectd-core` only suggests `libpython3`, and
  the arm64 image did not have it by accident as the amd64 image did. The build now
  checks that every plugin in the configuration finds its libraries.
- **User.** collectd and the drawing script run as `graphs1090`, without capabilities;
  `/data/graphs1090` is private to that user. The ownership is set again at every
  start, because a restore keeps numeric ids and an update of the image may shift them.
- **No options.** Units, colours and sizes are upstream's defaults. An option per
  setting is not worth the support; asked for later, it can be added without breaking.
- **System graphs** show the host, as far as the container sees it (`/proc`, `/sys`).

Cost, measured on amd64: image +33 MB, collectd about 40 MB resident, 25 MB tmpfs.
To be measured on the Yellow.

## D31. Backup mode with the graphs — decided (2026-12-26), replaces the reason of D11

**Status now:** the mode stands; "written under a temporary name and renamed" was corrected by D37.

`backup: hot` stays. `/data/graphs1090` only ever holds complete files: the database is
written under a temporary name and renamed. A backup made while the app runs therefore
holds a consistent copy, at most an hour old. A cold backup would stop the feed for the
duration of every backup to gain that hour.

## D32. The aircraft database of tar1090 — decided (2026-12-26), replaced by D40

**Status now:** replaced by D40 (0.14.0).

Replaced in 0.14.0: the database is now made from the Mictronics export alone (D40).
What follows is the decision as it stood until then.

Approved by the owner (B5). `tar1090-db` is pinned to a commit and copied into the
tar1090 page as `db-<commit>`; the files are stored compressed and served with
`Content-Encoding: gzip`. 7 MB.

Licence, decided by the owner on 2026-12-27: the database stays in the image, also when
the app is shared more widely at 1.0.0. It is the one accepted exception to "every
bundled part has a known licence".

What was checked: the repository of `tar1090-db` states no licence. Its `update.sh`
builds the database mainly from the Mictronics aircraft database, which is published
under the Open Data Commons Attribution License 1.0 (redistribution allowed with
attribution), and adds data from ADS-B Exchange, a list of type names (chrisglobe) and
the type list of `readsb-protobuf`. The terms of those other sources were not looked
up. The maintainer wrote in issue 17 of that repository (2026-07-31) that the database
is mainly based on Mictronics, suggests crediting that, and that the other sources may
be removed at any time.

Reasons of the owner: other public images ship the same database, and the Mictronics
part may be redistributed with attribution. `DOCS.md` names the sources and the
licence of the Mictronics data.

Not chosen: removing the database (tar1090 then works as in 0.8.0, without types), and
building it from the Mictronics file alone with an own conversion script. Either
remains possible if a source objects: the database is one step in the `Dockerfile`.

## D33. The own pages of another receiver are passed on — decided (2026-12-27)

**Status now:** replaced by D38 (0.12.0).

Replaced by D38 (0.12.0): the pages are no longer passed on, only data. What stays of
this decision: ingress only, tabs, the name as text, the lookup of host names by
`init-config`, reading only.

Approved by the owner (C1-C5 of the plan for 0.10.0). For an extra source with
`web_port` the web server passes `receiver/<n>/` on to that receiver (`mod_proxy`),
and the start page adds a tab for its map and, if `receiver/<n>/graphs1090/` answers
with a page, a tab for its graphs.

Why not a decoder and graphs per receiver inside the app: about 70 MB per receiver,
graphs1090 is built for one instance, and the result would lack the history, the gain
and the system graphs that the other receiver already has.

Why not a link or a frame straight to the other receiver: a browser refuses plain HTTP
inside an HTTPS page, and from outside the network the receiver is not reachable.

Details that are decisions:

- `init-config` writes the proxy blocks to a file that `lighttpd.conf` includes, and
  looks host names up itself. lighttpd refuses to start on a name it cannot resolve;
  that would take every page down for one receiver that is away.
- Ingress only (C2). Port 8081 is for data and can be published without a login.
- The whole port is passed on, not one path; `web_path` only says where the map is.
  The graphs are then reachable whatever the path of the map.
- Whether there is a graphs tab is asked by the start page when it loads, not by the
  app at start, so a receiver that was off at start gets its tab when it is back.
- Tabs, not a selector (C3); the bar wraps. Revisit with more than two receivers.
- The name goes to the page as text (`textContent`), and the start page accepts only
  paths of the form `receiver/<n>/...` from the list.
- Reading only: the existing rule that refuses everything but GET and HEAD also covers
  these pages.

## D34. The pages of another receiver are not shielded from Home Assistant — decided (2026-12-27)

**Status now:** replaced by D38 (0.12.0).

Replaced by D38 (0.12.0). The finding of this decision still stands and is the reason
for D38: a page behind ingress cannot be shielded with a browser sandbox.

Everything behind ingress has the origin of Home Assistant. Scripts of the other
receiver therefore run with the rights of a Home Assistant page in the browser.

Tried on 2026-12-27: the response header `Content-Security-Policy: sandbox
allow-scripts ...` on the passed-on pages, which gives them an origin of their own.
tar1090 then loads nothing: its requests for data come from origin `null` and the
browser blocks them (CORS). Allowing them is no way out behind ingress, because a
request from another origin does not carry the session of Home Assistant.

So the pages are passed on as they are, and `DOCS.md` and the description of the
option say: only add receivers you manage yourself (C1). What the app does do:
`Cookie` and `Authorization` are removed from every request that is passed on, so
the session of the visitor never reaches the other receiver. `tests/receivers.sh`
checks that; removing the rule makes the test fail (tried).

Not done: removing `Set-Cookie` from the answers of the other receiver. Its scripts
can set cookies anyway, so it would add nothing.

## D35. Repairs after the review of 0.10.0 — decided (2026-12-27)

**Status now:** valid. Carried out since: passing on data only (D38) and the database from Mictronics alone (D40).

A review of 0.10.0 (not an external one: it was done by the builder, with fresh
readers for each part) gave 56 findings. Version 0.10.1 holds the small repairs.
What changes in earlier decisions:

- D34 said the session of the visitor never reaches the other receiver. That was
  true for `Cookie` and `Authorization` only. Now the headers that the Supervisor,
  Core and the browser add are removed as well (user id and name, ingress path,
  forwarded host and address, referrer, origin), and `Host` is replaced by the
  address of the receiver, because lighttpd copies it to `X-Host` and
  `X-Forwarded-Host`. The test sends each of them with a
  marker and accepts only a fixed list of header names at the other receiver.
- D34 also said shielding the pages is not possible. More precisely: a browser
  sandbox does not work. Passing on data only, with the pages of this app, has not
  been tried yet and is planned.
- D33 guarded against a host name that cannot be resolved. An address that the web
  server cannot use had the same effect and passed the checks. Addresses are now
  checked, and every generated part of the web server configuration is tried with
  `lighttpd -tt` before it is used; a part that fails is left out with a warning.
- D28: the relay of an external receiver gets the same keepalive settings as the
  relays of the map, and both give up on a decoder connection that is silent for
  150 seconds (a decoder sends a heartbeat every minute). A port with MLAT results
  has no such limit: it can be silent for a long time. `socat -T 0` means "stop at
  once", so the option is left out there.
- The pauses before a restart moved from the `finish` scripts to the `run` scripts
  for every service, as collectd already did: s6 waits for a finish script, so a
  stop of the app waited for the pause of a service that had just failed.
  `config.yaml` sets `timeout: 30`; the tests stop with the same value and fail
  when a stop takes more than half of it.
- piaware: exit code 4 (login refused) and 6 (cannot start) are tried again after
  30 minutes, other failures after 30 seconds. FlightAware's own unit file does not
  restart at all for 4 and 6; here the maps keep running and a corrected feeder ID
  is picked up at the next attempt or the next start.
- D32: the folder of the aircraft database now holds a file with its sources and
  the licence of the Mictronics part. Building the database from Mictronics alone
  is planned before 1.0.0 and will replace D32.
- D20: no test container has a route to the internet. `start_app` fails when the
  app container has a default route, and helper containers run without a network.

## D36. A release is a clean, tested build with current packages — decided (2026-12-27)

**Status now:** valid. `tar1090-db` in "Sources without releases" is now the Mictronics database (D40).

From the review of 0.10.0 (BUILD-001, BUILD-002, CI-001, CI-002, BUILD-004, CI-003).

- **Packages.** The first step of the build runs `apt-get upgrade`: the base image is
  pinned to a digest and its packages are as old as that digest. `tests/updates.sh`
  asks the package sources of an image whether anything newer is offered and fails when
  there is. It is the one test that needs the internet; only bash and apt run in that
  container, the app and piaware are not started, so D20 holds.
- **No cache for a release.** The publishing job switches the cache of GitHub Actions
  off and names an image tag that does not exist as cache source. Builds for pull
  requests keep their cache. `tests/build.sh` passes the date as `APT_DAY`, so a local
  build repeats the package update once a day.
- **The published image is tested.** After the push of the per-architecture images,
  and before the multi-arch image that Home Assistant pulls is made, `tests/published.sh`
  fetches each image by its digest and runs: the version file, the age of every layer
  from the package update on (at most a day), the smoke test and `tests/updates.sh`.
  When it fails there is no multi-arch image and no release, so no installation can
  get that version. The per-architecture images of the failed version stay in the
  registry; they are not used by anything.
- **`main` cannot offer a version without an image.** The workflow "Release check"
  runs `tests/release-check.sh` on every pull request: when the version changes, the
  tag `v<version>` must be on the last commit of the pull request and the multi-arch
  image must exist for both architectures. It fails until the release is built and is
  then run again. It only prevents something when the ruleset of `main` requires it;
  that is a setting of the repository.
- **Cadence.** A weekly workflow runs `tests/updates.sh` on the published image and
  opens an issue when updates are waiting (it comments on the open issue the weeks
  after, and closes it when the image is up to date). Such an issue is answered with a
  patch release within two weeks; without one, a patch release at least once a month
  when Renovate or Debian brought anything.
- **Sources without releases.** tar1090, tar1090-db and graphs1090 were downloaded as
  an archive named after the commit. They are now fetched with git in a build stage of
  their own: git checks every object against the commit, so the content is tied to the
  pin without a second checksum that Renovate could not update.
- **collectd.** The check of the plugins failed open when a plugin file was missing;
  it now requires the file. The plugins the configuration does not load are removed
  from the image (about fifty of them could not load for want of libraries).
- **Signature and package list.** The images are signed by the workflow; the Supervisor
  does not check signatures, so that is for people who want to check. The README has
  the command. Each release carries the list of Debian packages per architecture, read
  from the image without running it (`tests/packages.sh`). No SBOM in a standard
  format: the list answers the question "which version of X is in this release", which
  is what the weekly check and a reader need.

Not done here: `latest` can still move back when an older version is released after a
newer one (it is used as nothing but a label), and the rights of the Renovate app on the
repository were not readable through the API.

## D37. The app recovers by itself and says what is wrong — decided (2026-12-27)

**Status now:** valid. Two statements changed: "outside s6 only the decoder runs as root" (D39: it never does), and "then a repair issue is raised" (D41: not in the released Supervisor).

From the review of 0.10.0 (REL-001, AVL-001, GRAPH-002, GRAPH-003, DATA-001, SEC-003,
HA-001, HA-002, NET-001, MLAT-001, PRIV-001). Version 0.11.0. What changes in earlier
decisions:

- **A missing stick no longer stops the app** (replaces the stop after five failures
  from phase 1). The decoder is started again for as long as it takes, with a pause
  that grows from 5 seconds to 5 minutes. A stick that is away for a minute, or a hub
  that comes back slowly, used to end the feed, the map of the other receivers, the
  tabs and the graphs until somebody started the app. The stop remains for exit code
  64 only, which is a mistake in the app itself.
- **D12, health.** `/health` keeps its rule (200 while `aircraft.json` is fresh) and
  gets a third state, `no_decoder`, for the time the app waits before it tries the
  decoder again; the finish script of the decoder writes the time of the next attempt,
  and `/health` reads it. The answer also carries the messages of the last minute and
  the indicators of piaware, as information. The Docker `HEALTHCHECK` now asks the web
  server for `/health`, so a web server that is gone makes the container unhealthy too.
  It passes for `ok` and for `no_decoder`. Read in the Supervisor source
  (`supervisor/apps/app.py`, `_restart_after_problem`): with Watchdog on, an unhealthy
  container is restarted, at most five times, and then a repair issue is raised. A
  restart does not bring a stick back and takes the other pages down each time, so
  "waiting for the stick" is not unhealthy. The price: Home Assistant shows nothing
  when the stick is gone; that is for the integration (a problem sensor from `/health`).
- **No restart for silence.** A decoder that runs but counts no message in a quarter of
  an hour gets a warning in the log, from a small service of its own (`monitor`, user
  nobody), repeated every six hours. piaware that is not logged in is shown in
  `/health` and in the log, and is no reason to restart either.
- **D31, corrected.** The stored database of the graphs is not replaced in one step:
  the script of graphs1090 writes a temporary file, moves the current file to the
  weekly copy and then renames. In between there is no `localhost.tar.gz`. The design
  is robust because reading falls back on the weekly copy, and because the hourly save
  now waits for a write that is under way when the app stops, so that the write at the
  stop does not run next to it. A backup made while the app runs holds a complete
  current file or a complete weekly copy.
- **An unreadable database is set aside.** After three attempts the files that could
  not be read get the name `<file>.unreadable-<date>` and the graphs start empty; such
  files are removed after 60 days. Not when the reason is no room or no permission:
  then the stored files are fine. Before, the only way out was to remove the app, which
  also removes the feeder ID.
- **Loops do not run as root.** The relays (`relay-service`), the hourly save
  (`graphs-save`) and the monitor are scripts of their own that the run script starts
  as nobody or as the user of the graphs; what they need from the options comes in
  through the environment, so they do not read `/data/options.json`. One relay that
  ends takes the service down, and s6 starts it again. Outside s6 only the decoder runs
  as root, and only with a stick (D18); while it waits for a stick, its run script
  sleeps as root.
- **A wrong extra source does not stop the feed.** `extra_sources` is for the map. An
  entry with an error is left out with a warning, and keeps its place in the list, so
  the addresses of the other tabs do not change. The form refuses the plain mistakes
  before saving (a pattern for the host, a length for the name). Every other wrong
  option still stops the app: receiving with a wrong `gain` or feeding with a wrong
  `feeder_id` is worse than not starting.
- **Minimum version.** `homeassistant: "2026.2.0"`, the version in which add-ons became
  apps, which is the wording of the documentation. Older versions were never tried.
  `panel_admin` cannot be written out: the app linter refuses a key with its default
  value. D34 depends on that default (administrators only), so `tests/lint.sh` fails
  when the key appears.
- **D28, the ports.** The rule "piaware only sees the data of one receiver" holds for
  the sources in the options. It does not hold against another app on the internal
  network of the Supervisor: the receiving decoder listens on all addresses, and a
  Beast frame with an ordinary timestamp sent to its input (30104, or 30004 with an
  external receiver) goes out on 30005. This was measured on the workstation, is
  accepted and is written down in `DOCS.md`; binding the decoder to 127.0.0.1 would
  need relays for 30005 and 30003 and is not planned. The tests now look at the stream
  itself: what a client of port 30005 receives while extra sources are on the map, and
  that a frame with the MLAT timestamp delivered to 30104 does not come out again.
  Tried once on the workstation with the run script changed to pass `--forward-mlat`:
  the marked frame then does come out on 30005, so the check fails for that mistake.
- **The log of the decoders passes the filter** that hides positions: a source that
  sends its own position makes dump1090-fa print it with five decimals.

Not done: a `watchdog:` URL in `config.yaml` (D12 stands), and a notification in Home
Assistant when the stick is gone.

## D38. Receiver pages: the pages of the app, only the data of the other receiver — decided (2026-12-28)

**Status now:** valid.

Approved by the owner (review finding WEB-001, solution 1). Replaces D33 and D34.

A page behind ingress has the origin of Home Assistant, and the frontend keeps its
tokens where a script of that origin can read them. The review showed in a simulation
that a script of a passed-on page reads the tokens and calls the API. So nothing of
another receiver may ever be run by the browser.

What the app does from 0.12.0:

- `receiver/<n>/tar1090/` and `receiver/<n>/graphs1090/` are the tar1090 and graphs1090
  pages from the image (an alias per receiver).
- Passed on are only `receiver/<n>/tar1090/data/`, `receiver/<n>/tar1090/chunks/` and
  `receiver/<n>/graphs1090/graphs/<name>.png`, to `<web_path>data/`, `<web_path>chunks/`
  and `/graphs1090/graphs/` on the other receiver.
- The type of an answer follows from the path: `.json` and `.gz` are JSON, `.png` is an
  image, everything else is `application/octet-stream`. With `nosniff` a browser keeps
  to that. Every answer gets `Content-Security-Policy: sandbox; default-src 'none'`, so
  that an answer opened as a document runs nothing either.
- Headers of the other receiver that make a browser do more are removed: `Set-Cookie`,
  `Service-Worker-Allowed`, `Clear-Site-Data`, `Strict-Transport-Security`, `Refresh`,
  `Link`, `Location`, `Content-Disposition` and the two `Access-Control-Allow` headers.
  `Content-Encoding` stays: the history of tar1090 is sent compressed.
- Answers are streamed (`server.stream-response-body = 2`), not stored first.

Trial before building (2026-12-28, workstation, closed network, headless Chrome): the
map of the app with a snapshot of the data of an ultrafeeder showed its 57 aircraft and
loaded an hour of history, including the binCraft format with zstd; with the files of
dump1090-fa under `/skyaware/data/` it showed 6 aircraft and fell back to
`history_<n>.json` by itself; the graphs page loaded the images of the ultrafeeder. A
stand-in that answers every path with a page that runs a script got nowhere; without
the forced type and the sandbox header the same script ran and changed the title of
the parent page.

Details that are decisions:

- `web_path` keeps its name and now means "the folder that holds `data/`". The values
  in use (`/` and `/skyaware/`) mean the same as before, so no option changes.
- The graphs tab is shown when a HEAD request for one image
  (`dump1090-localhost-aircraft-24h.png`) succeeds. The page itself always exists now.
- An address that is loopback, unspecified or link-local, or that is Home Assistant
  (172.30.32.1) or the Supervisor (172.30.32.2), gets no pages. Not the whole network
  of the Supervisor, as the review advised (WEB-005): another app on the same machine
  can be a receiver, and the trial copy on the Yellow uses exactly that.
- A name is looked up at start only, IPv4 first (WEB-007). No repeat lookup: with only
  data passed on, an address that moves to another device can no longer run anything.
- No Content-Security-Policy on the pages of the app themselves. tar1090 uses inline
  scripts, workers, WebAssembly and tiles from many hosts; a policy that allows all
  that protects little, and one that does not breaks the map.
- `server.follow-symlink = "disable"` and `nosniff` and `Referrer-Policy: no-referrer`
  on every answer (WEB-008). The start page accepts the same shape of path as the web
  server.

What remains, and is in `DOCS.md`: the map draws the data it gets. The test feeds it an
aircraft with HTML and a script in every text field and nothing ran in the list and on
the map; the detail panel of a selected aircraft was not tried. A format of a much
newer readsb could be unknown to the map in the image.

Mutation trial (2026-12-28, amd64): with each of these taken away, one at a time,
`tests/receivers.sh` fails: the forced type, the sandbox header, the removal of answer
headers, the limit to the three data paths, the removal of request headers, the
replaced `Host`, streaming (`/tmp` grew by 900 MB in eight seconds), the symlink rule,
`nosniff`, ingress only, reading only, the address check.

Not done: showing SkyAware with the data of another receiver; a switch to get the old
behaviour back.

## D39. Hardening: no program of a service runs as root, and none can become it — decided (2026-12-28)

**Status now:** valid, except the paragraph "AppArmor denials are not logged": they are logged, in the audit journal, see D41. D41 also stops the token from being issued.

Approved by the owner (review findings SEC-001, SEC-002, SEC-004 and SEC-005).

**The socket of the Supervisor.** Every app gets `/run/supervisor/api/supervisor.sock`
(`root`, mode 600). The Supervisor knows the app by the socket and asks for no token; with
`homeassistant_api` that is administrator access to Home Assistant. Removing the token from
the environment of the services (D25) therefore protected against a service user, not
against a process with uid 0. Until 0.12.0 the decoder for a stick was such a process, held
back only by its AppArmor profile.

What 0.13.0 does:

- **The decoder is never root.** `run-decoder` starts it as `dump1090` with the groups of
  the USB device files (on Home Assistant OS: group 0, mode 664), without capabilities and
  with no-new-privileges. The run script looks the groups up at every start, because the
  decoder profile cannot run a program to do so and a replugged stick has a new device
  file. Tried on a Home Assistant Yellow: the decoder opened the stick and received as
  uid 100 with groups 0 and 46; after the stick was pulled and put back it opened the new
  device file at the next attempt.
- **Every service** starts through `as-user`: `setpriv` with the groups of the user, an
  empty bounding set and no-new-privileges. Before, `s6-setuidgid` only changed the user.
- **No setuid or setgid bit** is left in the image (twelve programs had one, among them
  `su`, `mount` and a helper of s6-overlay that is only used when the container does not
  start as root).
- **The location** is asked over the socket when there is one, else with the token; with
  neither, the log says that Home Assistant cannot be asked. The Supervisor has marked the
  path with the token as old.
- **The main AppArmor profile** is narrower: no USB device files (only their folders, to
  read the group), nothing in `/run` can be run except what s6-overlay keeps there,
  signals and sockets only between the processes of the app and from the container
  runtime, of `/sys` only `class`, `devices`, `block`, `bus` and `fs/cgroup`, and `/home`,
  `/root` and `/dev/full` are gone.

Kept, against the advice of the review:

- `capability setpcap` stays in the profile: `setpriv` needs it to empty the bounding set.
- `/proc` stays readable. collectd, piaware, the health check and the scripts read many
  files there; narrowing it needs a trial of its own.
- The decoder can still open every USB device: Home Assistant gives an app with `usb: true`
  all of them, with one group for all device files, and AppArmor cannot tell them apart.
  What is gained is that the decoder cannot reach the socket. In `DOCS.md`.

**AppArmor denials are not logged on Home Assistant OS.** Found during the trial: four
actions that the new profile refuses (open a USB device file from the main profile, run a
script in `/run/piaware-app`, read `/root`, read `/sys/firmware`) were refused and left no
line in the kernel log. "No AppArmor denials" in earlier trials of this app was therefore
no evidence. What counts is what works: the device test, the pages, a stop and a start,
and the same series in the graphs as the running app. `tests/device.sh` proves the
refusals themselves by trying them (`--deny`).

Tried on the Yellow (2026-12-28): next to the running app, and on the stick. 28 processes
that are not root, all without capabilities and with no-new-privileges; none of the six
service users can open the socket; a killed web server returns after 5 seconds; a stop
takes 5 seconds; the graphs record the same series as the running app.

**`homeassistant_api` stays** (D10), decided by the owner on 2026-12-28 after the trial.
Only the start script, as root, can use it; no service can reach the socket or the token.
Without it the position would come from the options or from FlightAware only. The
remaining risk is in `DOCS.md`.

## D40. One build route, an aircraft database with a licence, sources by commit — decided (2026-12-28)

**Status now:** valid. Since D41 the notices in the changed files carry the date of the build.

Approved by the owner (review findings BUILD-003, LIC-001, LIC-002 and LIC-003).

**Both architectures from source.** Until 0.13.0 the aarch64 image took `piaware` and
`dump1090-fa` from FlightAware's package repository. That repository offers one version
per package, so an older version of the app could not be built again; its packages bring
their own copies of `libpython`, `libcrypto` and `libexpat`, which Debian never updates;
and the image held five packages more than the amd64 image. Now `piaware_builder` builds
both at the same pinned commits. Emulated on an x86 workstation this takes 15 minutes
more. `tests/fixtures/packages.txt` is the one list of package names for both images; the
smoke test fails on any difference.

**The aircraft database** replaces D32. `tar1090-db` states no licence and merges the
Mictronics database with data of ADS-B Exchange, for which no permission was found, a list
of type names and OurAirports; its maintainer calls the licence "rather undefined" (issue
26 of that repository). The image now holds only what `build/aircraft-db.py` makes from
the export of Mictronics (`indexedDB_old.zip` and `indexedDB.zip` at a pinned commit of
`Mictronics/aircraft-database`), which is made available under the Open Data Commons
Attribution License. The licence text and a file with the attribution are in the folder
of the database. The script is written for this app (MIT) and follows what
`dbloader.js` of tar1090 reads: one file per first hex digit, split by the next digit
above 24576 aircraft, with the longer prefixes in `children`.

What is lost, measured on 2026-12-28: 457782 aircraft instead of 651450 (the difference is
almost all from ADS-B Exchange, mostly aircraft in the United States), the LADD and PIA
markings, the airport list behind "Jump to Airport", and the list of military address
ranges, whose origin could not be found. Of 95 aircraft in view of the owner's receivers
at that moment, both databases knew registration and type of 94. `ranges.js` and
`airport-coords.js` are empty files, so that the page asks for nothing that is missing.

**Sources.** `/usr/share/doc/piaware-app/SOURCES.txt` names every source with its commit
and is attached to each release, next to the package lists. It carries an offer to
provide the source of the GPL programs on request for three years, for the case that an
upstream repository disappears. The three files that the build changes (two of SkyAware,
one of tar1090) say so in their last line. The smoke test checks the file, the notices,
and that every package has its copyright file.

**The logo** no longer carries the word "PiAware", a trademark of FlightAware; the mark
(an aircraft in a blue circle) stays. The name of the app is unchanged until FlightAware
has answered (`TODO.md` of the work dossier).

## D41. Documentation checked against the sources, and no Supervisor token — decided (2026-12-28)

**Status now:** valid.

Approved by the owner (review findings DOC-002, CONS-001, PRIV-002, ADSB-005, MLAT-002,
API-001 and MAINT-001). Version 0.14.1. Before writing, every statement in the
documentation was compared with the code, with the sources of the bundled software at the
pinned commits, and with the Supervisor (release 2026.12.4 and `main` of 2026-12-28), Home
Assistant Core 2026.12 and the documentation at `contributors.home-assistant.io`.

Corrections to earlier decisions:

- **D23, ingress header.** Since Home Assistant 2026.12 Core sends both
  `X-Forwarded-Prefix` and `X-Ingress-Path`; the second is deprecated and goes in
  2027.12. The app needs neither and removes both from what it passes on.
- **D23 and D39, denials.** Corrected on 2026-12-29; versions 0.14.1 and older say
  otherwise here. Home Assistant OS does log AppArmor denials: not in the kernel log,
  but in the audit part of the journal. The check of 2026-12-28 that called that part
  empty was wrong: it ran `journalctl` on a login that does not have that program, and
  an empty answer was read as "no lines". Read through the Supervisor
  (`/host/logs/identifiers/audit`) on the Yellow, the journal holds the denials of this
  app. For the installed app they are: collectd's Python trying to write `__pycache__`
  in the image, `chmod` of `/var/cache/fontconfig` and the capability `fsetid` for it,
  the decoder reading `/etc/gai.conf`, and what `tests/device.sh` provokes on purpose
  (`find` over the image, the refusals of `--deny`, reading `/proc` of the decoder).
  None of these breaks a function. So "no denials" in the kernel log was never
  evidence (D39 is right about that), but the audit journal is, and a trial of a
  changed profile has to read it.
- **D23, loading the profile.** The Supervisor loads the profile on install and update,
  and also when an app is restored from a backup; not on rebuild.
- **D21, `breaking_versions`.** Supervisor 2026.12.4 reads the list of the installed
  version, not of the version on offer; the fix is on `main` (2026-12-28). Until that is
  released, a breaking version that is first listed in the new release does not stop an
  automatic update. No version of this app is listed yet.
- **D21, the backup before an update.** The Supervisor always makes one before an
  automatic update. Before a manual update it is a switch the user sees, and "Update
  all" makes none.
- **D37, the watchdog.** After five failed restarts Supervisor 2026.12.4 writes a line in
  its own log and stops trying. A repair issue for this exists on `main` only
  (2026-12-24). `DOCS.md` no longer promises a notification.
- **Local apps** live in `/local_apps`; `/addons` is the old name of the same folder.

Decisions:

- **No token.** `supervisor_api_tcp: false` in `config.yaml`: the Supervisor then issues
  no token for the app at all (Supervisor source, `apps/app.py` and `docker/app.py`; the
  key exists since the per-app socket of 2026-11 and is in the schema of the app linter,
  but not yet in the documentation). The app already used the socket (D39). An older
  Supervisor ignores the key and keeps issuing the token, which `init-config` still
  accepts and removes. Not acted on yet: the Supervisor source says that the address
  `http://supervisor/core/api` itself will be replaced by a socket of Core
  (`HOMEASSISTANT_API_SOCKET`); no version is named for that.
- **Aircraft photos stay.** tar1090 asks `api.planespotters.net` for a photo of a
  selected aircraft; that is its default and what its users expect. `DOCS.md` has a new
  section, "What your browser fetches from others", that names this, the map tiles with
  the referrer of D22, and the hosts that are only contacted when the user picks a layer.
- **The attribution of the aircraft database** is also on the first page of the app in
  Home Assistant (`piaware/README.md`), where a user can be expected to see it; the map
  page itself is not changed for it.
- **The notices in the three changed files** carry the date of the build
  (`date -u +%F`), not only the year: the GPL asks for the date of a change.
- **MLAT results.** `DOCS.md` gives the four conditions of FlightAware's licence instead
  of one sentence, and repeats the warning at ports 8081 and 30105 and at the combined
  map, which is "aggregation with other data sources" in the words of that licence and
  therefore for personal, non-commercial use only.
- **One finish script.** The four services with an identical finish script of 25 lines
  use `finish_restart` like the other four; collectd, piaware and the decoder keep their
  own, because they do more. `tests/combined.sh` kills each of the seven services that
  had no such check and waits for its line in the log. The run script of the decoder
  ends with exit code 64 for a receiver type it does not know.
- **Fixtures.** `tests/smoke.sh` compares the names of the fields, two levels deep, of
  five fixtures with what the image answers.

Not confirmed and therefore removed from `DOCS.md`: that the position for MLAT must be
right "to within about ten metres"; FlightAware gives no number.

## D42. After the review of 0.14.1: what is repaired and what is accepted — decided (2027-01-01)

A second review by someone who did not build the app (2027-01-01, on tag `v0.14.1`)
gave 13 findings, AUD-001 to AUD-013. Version 0.14.2 repairs five of them:

- **AUD-012.** A release with the packages of the day, for the security update of
  `collectd-core` (DSA-6740-1). The fault is in the network plugin, which the image does
  not contain; the release is about being current (D36), not about a reachable fault.
- **AUD-008.** Two checks in the tests passed without a measurement: `no_route_out` took
  a failed read of the routes for "no route", and `tests/smoke.sh` looked at the
  processes after the stop, when there are none. Both fail now when nothing could be
  read. `no_route_out` lets one case through: an app that has already stopped, as in the
  tests with options it refuses.
- **AUD-013.** The MIT licence of the app is in the image. The build only sees the folder
  `piaware/`, so the file is there a second time; `tests/lint.sh` keeps the two the same.
- **AUD-010.** `DOCS.md` no longer says that the log "never" shows a feeder ID or the
  position, nor that the app connects "to FlightAware only".
- **AUD-007.** The finish script of collectd says in the log when the last save of the
  graphs fails. The order in the script of graphs1090 already protects the stored copy:
  it writes a new file first, and a failure before that point leaves the old one.

The monthly update of tar1090 by Renovate (pull request 16, two commits in `script.js`
and `layers.js`) is part of the same version, so that there is one release and not two.

Planned next: **AUD-005**, a status per part (map decoder, sources, graphs) next to
`/health`, without changing what `/health` and the Watchdog mean (D12, D37).

**Accepted: AUD-006, the data of another receiver.** The web server passes on `data/`,
`chunks/` and the images of the graphs of a receiver the administrator entered, with a
type, a sandboxing policy and `nosniff` that the app sets itself (D38). The review asks
for more: a list of allowed headers and endpoints, a check of the shape and the size of
the JSON, and an origin of its own for this data. Not done, because:

- lighttpd can remove or set named headers, but cannot pass on "only these"; it cannot
  check JSON and has no limit on the size of an answer that it streams. A filter of our
  own between the receiver and the browser would have to parse every answer, also the
  compressed history, on a machine that is busy decoding;
- behind the ingress of Home Assistant a page has one origin; a second one is not
  available to an app;
- the source is a receiver that the administrator chose and entered himself, the page
  and the scripts are those of the app, and the review found no way to run code or to
  get past the login.

What remains is that such a receiver can send a very large or very slow answer and so
spoil its own tab or the memory of the browser that shows it. That is accepted.
Reconsider when a page of the app starts to use this data for more than a map and
graphs, or when a fault in the way tar1090 draws it becomes known.

**Left as they are for now**, without a decision on the substance: AUD-001 (the Beast
inputs of the receiving decoder listen on the internal network, as `DOCS.md` says),
AUD-002 (the release check does not tie the multi-arch image to the tested digests),
AUD-003 (the build is not reproducible to the bit), AUD-004 (both decoders share a user
and a profile), AUD-009 (Renovate and the app linter) and AUD-011 (the address of a
receiver page is looked up at start only).

## D43. The state of every part on an endpoint of its own — decided (2027-01-01)

**Status now:** valid.

Finding AUD-005 of the second review: `/health` is about the decoder of this receiver
alone, on purpose (D12, D37), so a map decoder that is down, an extra source that is away
or graphs that stand still are seen by nobody but a reader of the log. Version 0.15.0.

- **A new endpoint, `/components`, and no new field in `/health`.** The watchdog of Home
  Assistant and the health check of the container read `/health`; whatever is added there
  is one mistake away from restarting a working receiver. `/components` always answers
  200, and nothing in the app reads it. `health.cgi` and `healthcheck` are unchanged.
- **What it tells.** The decoder (by the rule of `/health`), the map decoder and the
  number of aircraft on its map, the history of tar1090, every stream of Beast data with
  its state and since when, the graphs (statistics written, graphs drawn) and the last
  save of the statistics. All of it as words from a fixed list and as numbers.
- **Where it comes from.** Files that the services write anyway, and two new kinds of
  small state files in `/run/piaware-app/components`: one per relay, written by the relay
  (user `nobody`), and one for the save of the graphs (user `graphs1090`). Each folder
  belongs to its writer and everyone may read it; the web server only reads. The script
  checks every line it reads against a pattern before it passes anything on, and does not
  follow a link. No change to the AppArmor profile: `/run` was already writable for the
  services and readable for the web server.
- **How a relay knows that it is connected.** socat is started with `-d -d` and says
  when both ends are connected; the relay reads its messages through a pipe. That costs
  one more shell per relay. The alternative, "it has run for ten seconds, so it is
  connected", is a guess.
- **No addresses.** Port 8081 is open to other apps and, if the user publishes it, to the
  network. An extra source is named by its place in the option, as in `/receiver/<n>/`.
- **The contract stays at version 1.** A new endpoint is an addition.

Not done: a sensor or a repair in Home Assistant that warns by itself. That is the work
of an integration, which can now read the state. Not in the document either: whether
aircraft are received at all (the fields of `/health` and the monitor of D37 tell that),
and the reason why a source is away (it is in the log, with the address).
