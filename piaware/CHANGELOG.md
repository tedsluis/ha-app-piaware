# Changelog

## 0.10.3

A newer tar1090. Existing installations need no action.

- Bundled: tar1090 3.14.1829 (commit `dfe4a8d`). Country flags for aircraft
  registered in Jersey, Bermuda and other British territories, and a small
  correction in the timing of its replay.
- The first update that was proposed by Renovate and released the way
  decision D21 describes.

## 0.10.2

Build and release. Nothing changes in how the app works; existing installations
need no action.

- The image carries the security updates of Debian of the day it is built.
  0.10.1 and earlier missed updates of libc, OpenSSL and passwd.
- A release is built from scratch, without a cache, and the published image is
  tested by its digest before Home Assistant can see it. A weekly check opens
  an issue when updates are waiting for the published image.
- The pull request of a new version cannot be merged before the image of that
  version exists (new check "Release check").
- tar1090, its aircraft database and graphs1090 are fetched with git, which
  checks their content against the pinned commit. The plugins of collectd that
  the graphs do not use are removed.
- A list of the packages in each image comes with the GitHub release. The
  README says how to verify the signature of an image.

## 0.10.1

Repairs from a review of 0.10.0. Existing installations need no action.

- A receiver on another machine (`receiver_type: external`) that disappears
  without closing the connection, for example after a power cut, is noticed
  within about a minute instead of after two hours. A connection that stays
  open but is silent for two and a half minutes is dropped and tried again.
- The pages of another receiver: besides your login, your user name, the
  address of your Home Assistant and the path of the sidebar page are no
  longer sent to the other receiver.
- An address that cannot be used (such as `192.168.1.256`) is refused with a
  clear message instead of stopping the web server; `external_host` may not be
  the app itself. An extra receiver that is the same as `external_host` gets
  its tabs without being added to the map twice.
- When FlightAware refuses the login, the app tries again every 30 minutes
  instead of every 10 seconds, and the log says what to check. After another
  failure piaware restarts after 30 seconds.
- A stop of the app no longer waits for a service that had just failed, and
  Home Assistant gives the app 30 seconds to stop, so that the graphs are
  always written.
- The Dutch description of `extra_sources` now has the fields for the pages
  and the warning that came with them.
- The folder of the aircraft database states its sources and licence.
  Corrections in the licence table; an unused file of dump1090-fa is removed.
- The description calls the app unofficial. New: `SECURITY.md`, a form for
  issues and a section "Support" in the documentation.
- Tests: no test container has a route to the internet, and the tests check
  that themselves.

## 0.10.0

Tabs for the own pages of other receivers.

- New fields `name`, `web_port` and `web_path` in `extra_sources`. With
  `web_port` the sidebar page gets a tab with the own map of that receiver
  and, if it has graphs1090, a tab with its graphs. The web server of the app
  passes those pages on; nothing is added to the image.
- Only behind the login of Home Assistant, not on port 8081. Your login is not
  sent to the other receiver.
- Only add receivers you manage yourself: their pages run inside Home
  Assistant. See "The own pages of another receiver" in the documentation.
- Existing installations need no action; without `web_port` nothing changes.

## 0.9.0

Graphs, and aircraft types on the map.

- New page **Graphs** in the sidebar page (graphs1090): messages, aircraft,
  range and signal of this receiver and the load of the system, from two hours
  to years back. On port 8081 it is at `/graphs1090/`.
- The statistics are kept in memory and written to the data of the app when it
  stops and once an hour. A backup of the app holds the graphs.
- The tar1090 map shows aircraft types and registrations: its aircraft
  database is now in the image.
- Existing installations need no action. The image is about 35 MB larger and
  the app uses about 65 MB more memory.
- Bundled: graphs1090 (commit `2f96314`), tar1090-db (commit `cc884bf`),
  collectd and rrdtool from Debian.

## 0.8.0

Other receivers on the same map, and tar1090.

- New option `extra_sources`: the Beast output (and optionally the MLAT
  results) of other receivers on your network. Their aircraft are shown
  together with those of this receiver. For the map only: every receiver keeps
  feeding FlightAware by itself, and nothing of an extra source reaches piaware.
- The page in the sidebar is now called PiAware and has two maps: **All
  receivers** (tar1090, new) and **This receiver** (SkyAware, as before).
- On port 8081 SkyAware moved from `/` to `/skyaware/`; tar1090 is at
  `/tar1090/`. The JSON for an integration did not move. New:
  `/combined/data/aircraft.json` with the aircraft of all receivers.
- Existing installations need no action. Without `extra_sources` both maps show
  this receiver.
- After the update the sidebar may still say SkyAware: Home Assistant reads the
  name of the page only when the app is installed or when **Show in sidebar**
  changes. Switch **Show in sidebar** off and on again; nothing restarts.
- Bundled: tar1090 3.14.1828 (commit `dd49852`).

## 0.7.2

- `external_host` accepts an IPv6 address; a value with a port in it is refused
  with a clear message instead of failing every 30 seconds.
- The amd64 image is built from fixed commits of the FlightAware sources.
- More tests; pull request builds no longer hold a token that can publish.

## 0.7.1

- The decoder runs in an AppArmor profile of its own: it can reach the USB
  stick, its JSON directory and the network, and nothing else in the app.

## 0.7.0

Hardening after an independent review. No option changes.

- The Home Assistant token is removed before the services start; only the
  start-up script ever had a use for it.
- `/status.json` on port 8081 no longer contains `unclaimed_feeder_id`. The
  claim button in the sidebar still works.
- The decoder no longer listens on input ports it does not use (30001, and
  30004 unless an external source is configured).
- A service that crashes by a signal is reported and counted; before, it was
  restarted silently and without limit.
- The failure count of the decoder starts again after ten minutes of running,
  so occasional USB glitches no longer add up to a stop.
- The start-up script no longer follows links in the data of piaware, and the
  relay keeps its error file out of `/tmp`.
- A release is only published when the linters and tests pass for that commit.

## 0.6.1

- The log no longer shows the address of the MLAT server in the line about the
  UDP transport.

## 0.6.0

- First version published as an image on GHCR: installing from the repository
  no longer builds on the device.
- No changes to the software in the image.

## 0.5.0

- `/health` reports the app version and the version of the JSON contract.

## 0.4.2

- The log filter and the Beast relay no longer run as root.
- Own AppArmor profile.
- The decoder runs without capabilities.
- The log no longer shows the address and key of the MLAT server, and the hint
  about claiming is only printed while the feeder is unclaimed.
- The pause before a crashed service restarts is no longer cut short.

## 0.3.1

- The OpenStreetMap layer works in the sidebar: the page sends a referrer again.

## 0.3.0

- All options, with a check at start-up.
- piaware feeds FlightAware; the feeder ID is kept in the app data.
- SkyAware in the sidebar, JSON and `/health` on the internal port 8081.

## 0.2.0

- Image with dump1090-fa 11.1 and piaware 11.1.
- The decoder starts with an RTL-SDR stick or an external Beast source.

## 0.1.0

- Skeleton: installable app with a placeholder service.
