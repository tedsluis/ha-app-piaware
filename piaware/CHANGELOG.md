# Changelog

## 0.15.0

Existing installations need no action and nothing looks different.

**New**

- `/components` on port 8081: the state of every part of the app in one JSON
  document. It tells what `/health` leaves out: whether the map of all
  receivers is refreshed, whether each extra source is connected and since
  when, whether the graphs are up to date and when their statistics were last
  saved. It always answers 200; the watchdog and the health check of the
  container keep looking at `/health`, which did not change. The addresses of
  your receivers are not in it. See `docs/CONTRACT.md` of the repository,
  section 3.7.

**Also**

- Each relay of Beast data keeps the state of its connection, and the hourly
  save of the graphs its last result, for `/components`. What the log says
  about a source that is away did not change.
- The tests and `tests/device.sh` check the new endpoint, also while a source
  goes away and comes back.

## 0.14.2

Maintenance after the review of 0.14.1. Existing installations need no action
and nothing looks different.

**Security update**

- Built with the packages of the release day: `collectd-core` now has the
  Debian security update DSA-6740-1. The fault it repairs is in the network
  plugin of collectd, which is not in this image.

**Updated**

- tar1090 to its commit of 30 December 2026 (`2658c46`): values in generated
  links are escaped, and the NASA GIBS layer is no longer blank.

**Changed behaviour**

- When the statistics of the graphs cannot be saved at a stop, the log says
  so and why. Until now that last save failed in silence.

**Also**

- The MIT licence of the app itself is in the image, next to the list of
  sources (`/usr/share/doc/piaware-app/`).
- Documentation: the app also connects to the receivers you entered and, at
  start, to Home Assistant, not to FlightAware only; and what the filter of
  the log does is described as what it is, a filter for the forms known today.
- Tests: two checks passed when what they look at could not be read (the
  routes of a test container, and the processes of an app that had already
  stopped). Both now fail then.

## 0.14.1

Documentation. Existing installations need no action and nothing looks
different.

**Changed behaviour**

- Home Assistant no longer gives the app a token for the Supervisor: the app
  asks for the location over its own socket, as it already did. With a
  Supervisor older than 2026.11 nothing changes.

**Documentation**

- New: "What your browser fetches from others". The map asks
  `api.planespotters.net` for a photo of an aircraft you select, and the map
  tile servers see the address of your Home Assistant.
- The licence of FlightAware's MLAT results is given in full, and repeated at
  ports 8081 and 30105 and at the map of all receivers: that map combines
  sources and is for your personal, non-commercial use.
- What the map of all receivers does and does not do, and the limit of 8
  extra receivers.
- Troubleshooting: an app that stays stopped, pages that do not load, graphs
  that stay empty, claiming, a missing position, a feeder ID that was
  replaced.
- Corrected: how to find the feeder ID of another PiAware, what the Watchdog
  does after five attempts, the menu path to the app store, the name of the
  folder for local apps, the tracks on the map (one hour), and the table of
  licences.
- The descriptions of the options in Home Assistant say more: the default
  port, both coordinates or neither, the limit of 8.

**Also**

- The notices in the three files that the build changes carry the date of the
  build.
- A receiver type that the decoder script does not know stops the app with an
  error instead of leaving the service without a program.
- Tests: the restart line of every service, and the example responses of the
  contract against what the image gives.

## 0.14.0

Build and licences. Existing installations need no action.

**Changed behaviour**

- The aircraft database of the map is now made from the Mictronics aircraft
  database alone, which has a clear licence. It knows fewer aircraft than
  before (about 458,000 instead of 651,000; the difference is mostly in the
  United States), has no LADD and PIA markings, and "Jump to Airport" by
  airport code no longer works.
- On aarch64 the FlightAware software is now built from source, as it already
  was on amd64. Both images hold the same packages.
- The logo no longer carries the word "PiAware".

**Also**

- The image holds a list of the exact source of everything in it
  (`/usr/share/doc/piaware-app/SOURCES.txt`); the same list is attached to
  each release. The three files that the build changes say so.

## 0.13.0

Hardening. Existing installations need no action and nothing looks different.

**Changed behaviour**

- The decoder no longer runs as root when it uses a stick. It is the user
  `dump1090` and opens the stick through the group of its device file.
- Every service starts without capabilities and with no-new-privileges, and no
  program in the image has a setuid or setgid bit any more.
- The location of Home Assistant is asked over the socket of the Supervisor.
  Only root can open that socket, and no service of the app is root. When
  there is no socket and no token, the log says that Home Assistant cannot be
  asked.
- The AppArmor profile is narrower: the USB device files are for the decoder
  only, what the services write in `/run` cannot be run, signals and sockets
  are limited to the app itself, and of `/sys` only what the graphs read.

## 0.12.0

The tabs of another receiver no longer show its own pages. Existing
installations need no action, but the tabs look different.

**Changed behaviour**

- A tab of another receiver now shows the map (tar1090) and the graphs page
  of this app, filled with the data of that receiver. Until now the app
  passed on the pages of the other receiver as they were. Behind Home
  Assistant a script on such a page could act as the administrator who was
  logged in; now no page and no script of the other receiver reaches the
  browser.
- Only three things are fetched from the other receiver: `data/` and
  `chunks/` for the map and the images of the graphs. Every answer gets its
  type from the path, is marked so that the browser does not run it, and
  loses headers such as `Set-Cookie`.
- `web_path` now names the folder that holds `data/` on the other receiver.
  A value that worked before still works (`/skyaware/` for the PiAware SD
  card image, nothing for ultrafeeder).
- Settings made in the map of the other receiver are not used on the tab, and
  SkyAware of another receiver is not shown any more.
- A receiver page for this machine itself, Home Assistant or the Supervisor
  is refused, with a line in the log.

**Other changes**

- A host name with an IPv4 and an IPv6 address is used by its IPv4 address.
- An answer of another receiver is passed on as it comes and is not stored
  first.
- The web server no longer follows symbolic links, and every answer carries
  `X-Content-Type-Options: nosniff` and `Referrer-Policy: no-referrer`, also
  on port 8081.
- The test of these pages opens them in a real browser, with a stand-in
  receiver that answers with a page that runs a script.

## 0.11.0

The app recovers by itself. Existing installations need no action. From this
version on Home Assistant 2026.2 or newer is needed.

**Changed behaviour**

- A stick that is missing or cannot be opened no longer stops the app. The
  decoder is tried again for as long as it takes: after 5, 10, 20 seconds and
  so on, in the end every 5 minutes. The maps of other receivers, the tabs and
  the graphs keep working meanwhile. Before, the app stopped after five
  attempts and stayed down.
- An entry of `extra_sources` with a mistake no longer stops the app. It is
  left out with a warning in the log, and the app keeps receiving and feeding.
  The form now refuses a host with a space in it and a name of more than 40
  characters before saving.
- With Watchdog on, Home Assistant now also restarts the app when its web
  server no longer answers. It does not restart the app while the app waits
  for a missing stick.

**New**

- `/health` on port 8081 tells more: `"status": "no_decoder"` while the app
  waits for a decoder that cannot start, the number of messages of the last
  minute, and the indicators of piaware (piaware, FlightAware, MLAT, radio).
  The status code keeps its meaning.
- A warning in the log when the decoder runs but has counted no message for 15
  minutes (antenna, cable or the external receiver), and a line when messages
  come back.
- A stored database of the graphs that cannot be read is tried three times and
  then set aside under another name; the graphs start empty by themselves.
  Before, the only way out was to remove the app.
- The web server and the relays are started again with a line in the log and a
  short pause; a relay that stops is no longer left unnoticed.

**Security and privacy**

- The relays, the hourly save of the graphs and the new monitor run as an
  unprivileged user from their first line. Outside the service manager only
  the decoder still runs as root, and only with a stick.
- The log of the decoders passes the same filter as that of piaware: a
  receiver position that another source sends is not printed.
- Everything piaware stores is given to its user at each start, also after a
  restore.

**Documentation and tests**

- `DOCS.md` lists every port that listens inside the app, what the app does by
  itself when something fails, what the log does show, and that the page in
  the sidebar is for administrators only.
- New tests read the Beast stream that piaware gets: no aircraft of an extra
  receiver in it, and no MLAT result that piaware delivered itself. Another
  compares the listening sockets on IPv4 and IPv6 with the list in `DOCS.md`.
- Decision D37; the description of the stored graphs in D31 is corrected there.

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
