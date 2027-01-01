# PiAware

Receives ADS-B on 1090 MHz with an RTL-SDR stick (dump1090-fa 11.1), sends the
data to FlightAware (piaware 11.1) and shows the aircraft on a map in the
sidebar: tar1090, which can also show other receivers on your network, and
SkyAware. Graphs (graphs1090) show how the receiver performs over time.

This is an unofficial app. FlightAware, PiAware and SkyAware are trademarks of
FlightAware, LLC; this app is not made, endorsed or supported by FlightAware.

**Status: experimental.** Tested on a Home Assistant Yellow (aarch64) with one
RTL-SDR stick, Home Assistant OS 18.5, Home Assistant 2026.12 and Supervisor
2026.12. The amd64 image passes the same automated tests, but has not been
used with a stick.

## What you need

- Home Assistant OS on `aarch64` or `amd64`, with Home Assistant 2026.2 or
  newer; an older version does not offer the app. Home Assistant Supervised is
  no longer supported by Home Assistant itself and was not tried.
- You must be an administrator: the page in the sidebar is shown to
  administrators only.
- An RTL-SDR stick (RTL2832U) with a 1090 MHz antenna, in a USB port of the
  machine that runs Home Assistant. A powered hub or a short extension lead
  helps against interference and power dips.
- A free FlightAware account, if you want to feed FlightAware. Without an
  account the app still works as a local receiver with a map.
- An internet connection that allows outgoing connections; nothing has to be
  opened on your router.

## Installation

1. Go to **Settings > Apps > Install app** (the app store), open the menu at
   the top right, choose **Repositories** and add
   `https://github.com/tedsluis/ha-app-piaware`.
2. Open **PiAware** in the store and choose **Install**. The image is
   downloaded; nothing is built on your machine.
3. Plug in the stick. If you have more than one RTL-SDR stick, fill in
   `device_serial` on the **Configuration** tab (see below).
4. Start the app. Switch on **Watchdog** on the Info tab; **Start on boot**
   is on already.
5. Open the **Log** tab. A good start shows, in this order:
   - `Starting dump1090-fa with the RTL-SDR stick`
   - `rtlsdr: using device #0: ...` and often `Detached kernel driver`
   - `logged in to FlightAware as user guest` (or your user name)
6. Open **PiAware** in the sidebar. Aircraft appear within a minute when
   there is traffic in range.

If the sidebar still says SkyAware after an update from a version before 0.8.0,
switch **Show in sidebar** off and on again on the page of the app; nothing
restarts.

The page in the sidebar has two maps and the graphs:

- **All receivers** is tar1090. It shows this receiver and, if you added any,
  the extra receivers (see "More receivers on one map"), with the tracks of
  the last hour.
- **This receiver** is SkyAware, the map as FlightAware makes it, with the
  state of the connection to FlightAware and of MLAT, and the button to claim
  the feeder.
- **Graphs** is graphs1090: messages, aircraft, range and signal of this
  receiver, and the load, memory, temperature, disk and network of the system,
  from two hours to years back. See "Graphs".

## Claiming the feeder at FlightAware

A new installation gets a new feeder ID from FlightAware and logs in as
`guest`. Claiming links that ID to your account.

1. Log in at flightaware.com in the browser, on the same network as Home
   Assistant.
2. Open PiAware in the sidebar, choose **This receiver** and use the button
   **Claim this feeder on FlightAware**. The button is there while the feeder
   is not claimed, and it names the feeder to FlightAware. Without the button,
   go to `https://flightaware.com/adsb/piaware/claim`: FlightAware then looks
   for a receiver at the public address of your connection.
3. Restart the app. The log now shows
   `logged in to FlightAware as user <your name>` and the address of your
   statistics page.

After claiming, the full feeder ID is on your FlightAware statistics page
(My ADS-B, site information). Keep it somewhere safe: with it you can move the
receiver to another installation without losing its history. Treat it like a
password; anyone who has it can feed under your name.

The app keeps the feeder ID in its own data. It survives restarts, updates and
a restore from a backup. The log only ever shows the first eight characters.

To use an existing feeder ID (from a Raspberry Pi with PiAware, or from an
earlier installation of this app), fill it in as `feeder_id` before the first
start. Stop the installation that used the ID before: two feeders with one ID
at the same time disturb each other's statistics and MLAT.

## Position and MLAT

There are two positions, and they are independent:

- **For the map and the distances** the app uses `latitude` and `longitude`
  from the options. When they are empty it takes the location of Home
  Assistant, and after that the location you set at FlightAware.
- **For multilateration (MLAT)** FlightAware uses the position and the antenna
  height that you set on flightaware.com: My ADS-B, the gear icon of your
  site, **Location** and **Height**. Be as precise as you can: MLAT computes
  with the place of the antenna itself. Switch MLAT on there. The app cannot
  set this for you.

After a change at FlightAware, restart the app. In SkyAware (**This receiver**) the MLAT indicator
turns amber while the receiver synchronises with others and green once it
does. That takes a few minutes and needs enough aircraft in view that other
receivers see as well; at quiet hours it can stay amber.

`json_location_accuracy` decides how precise the receiver position is in the
JSON that the app serves: `0` none, `1` rounded (the default), `2` exact.

## Options

| Option | Default | Meaning |
|---|---|---|
| `feeder_id` | empty | An existing FlightAware feeder ID. Empty: the ID stored by this app, or a new one |
| `latitude`, `longitude` | empty | Position of the receiver for the map and distances, both or neither. Empty: the location of Home Assistant |
| `receiver_type` | `rtlsdr` | `rtlsdr` for an RTL-SDR stick, `external` for a Beast source on the network |
| `external_host`, `external_port` | empty, `30005` | Only for `external`: where the Beast data comes from |
| `device_serial` | empty | Serial number of the stick; empty means the first stick found |
| `gain` | `autogain` | `autogain` (adapts to the signal), `max`, or a number in dB such as `40.2` |
| `ppm` | `0` | Frequency correction of the stick, -200 to 200 |
| `allow_mlat` | on | Take part in multilateration |
| `mlat_results` | on | Show MLAT results on the map |
| `json_location_accuracy` | `1` | Precision of the receiver position in the JSON: 0, 1 or 2 |
| `log_level` | `info` | How much the scripts of the app write to its log. `warning` leaves out their `INFO` lines; `debug` and `trace` add next to nothing. `error` and `fatal` also hide the warnings that this page tells you to look for: do not use them. The lines of piaware, the decoders and the other programs are always shown |
| `extra_sources` | empty | Other receivers to add to the map of all receivers, at most 8; see "More receivers on one map" |

The app checks the options when it starts. If one is wrong, the log names the
option and what is wrong with it, and the app stops. The exception is
`extra_sources`, which is only for the map: an entry with a mistake is left
out, with a warning in the log (`Option 'extra_sources' entry 2 is not used:
...`), and the app keeps receiving and feeding. The other entries keep their
tabs.

`device_serial`: the serial number is in the log line
`rtlsdr: using device #0: ... SN <serial>`. Fill it in when another app uses a
second stick, so that each app always gets its own.

## A receiver on another machine

The stick does not have to be in the machine that runs Home Assistant. A
Raspberry Pi near the antenna can do the receiving, and this app does the rest:
feeding FlightAware, MLAT, the map and the JSON.

On the other machine you need dump1090-fa (or another decoder with Beast
output, such as readsb) that listens on TCP port 30005 on the network, which
is the default of the FlightAware packages and of the PiAware SD card image.

1. Stop piaware on the other machine, so that the same aircraft are not sent
   to FlightAware twice under two feeders:
   `sudo systemctl disable --now piaware`. Leave `dump1090-fa` running.
2. To keep the statistics of that receiver, copy its feeder ID to the option
   `feeder_id` of this app. On the other machine it is in the file
   `/var/cache/piaware/feeder_id` (`sudo cat /var/cache/piaware/feeder_id`),
   and on your FlightAware statistics page.
3. Set `receiver_type` to `external`, `external_host` to the address of the
   other machine (give it a fixed address) and leave `external_port` at
   `30005`.
4. The position must be that of the antenna. Set it on your FlightAware
   statistics page, or in `latitude` and `longitude`.
5. Restart the app. The log shows `Relaying Beast data from <host>:30005`, and
   the map fills within a minute.

The source must be one receiver of your own, with its own Beast output. Do not
use a source that already combines several receivers (a readsb or ultrafeeder
that collects other inputs, or a feed of someone else): everything that arrives
here is sent to FlightAware under your feeder, and FlightAware does not allow
data from third party sources to be fed (see its MLAT results licence under
"Licences and sources"). MLAT also becomes unstable (the log then shows
`Out-of-order timestamps`).

When the other machine disappears without closing the connection, for example
after a power cut, the app notices within about a minute, the log shows
`No Beast data from <host>:30005`, and it reconnects every 30 seconds.

MLAT keeps working: the timestamps are made by the decoder next to the stick
and travel with the data. The data is not encrypted, so keep both machines on
your own network. The app reads from one source: a stick in this machine is
not used while `receiver_type` is `external`.

## More receivers on one map

If another receiver on your network also runs a decoder (a Raspberry Pi with
PiAware, readsb or ultrafeeder, for example), the map **All receivers** can
show its aircraft together with those of this receiver. Add it to
`extra_sources` on the **Configuration** tab:

```yaml
- host: 192.168.1.50
  port: 30005
  mlat_port: 30105
```

| Field | Meaning |
|---|---|
| `host` | Address or name of the other receiver. Give it a fixed address |
| `port` | Its Beast output port. `30005` when left out |
| `mlat_port` | Optional: the port where it offers its MLAT results in Beast format. `30105` for piaware, `31005` for the MLAT hub of ultrafeeder |

At most 8 receivers can be added; a ninth entry is left out, with a warning in
the log.

This is for the map only, and it differs from `receiver_type: external`:

- Each receiver keeps feeding FlightAware by itself, with its own feeder ID,
  its own position at FlightAware and its own MLAT. Nothing of an extra source
  is sent to FlightAware by this app.
- Inside the app a second decoder without a radio combines the sources. It
  has no output: the data of an extra source can never reach piaware. That
  matters, because MLAT works with the clock of one receiver; mixed data of two
  receivers would make the results useless.
- **This receiver** (SkyAware), `/data/aircraft.json` and the output ports of
  the app keep showing this receiver only.

The other machine must offer its Beast output on the network. The data is not
encrypted, so keep both machines on your own network. Do not add this app
itself, and do not add a source that is already a combination of receivers.

When an extra source is away, the log says so
(`Map: no data from <host>:<port>`), the map shows the remaining receivers,
and the app picks the source up again within half a minute after it returns.

What the combined map is and is not:

- Distances and range rings are measured from the position of this receiver.
- An aircraft that several receivers hear is shown once, but the numbers of
  messages are sums, and the signal strength is that of whichever receiver
  heard it last. Use **This receiver** or the tab of one receiver to judge a
  single antenna.
- Positions further than 360 nautical miles from this receiver are dropped.
- MLAT positions are shown as they arrive, on both maps, including those of
  aircraft that the MLAT network made anonymous because they are blocked from
  public display.
- The combined map is for your own household. The MLAT results on it come
  from FlightAware (and, for an extra source, from the network that computed
  them) under terms that allow combining them with other data only for your
  personal, non-commercial use; see "Licences and sources". Do not publish
  this map or its data.

### A map and graphs per receiver

The app can show what one other receiver hears on its own: a map with only its
aircraft, and the graphs that receiver keeps. They get extra tabs, next to
**All receivers**, **This receiver** and **Graphs**. Add `name` and `web_port`
to the extra source:

```yaml
- host: 192.168.1.50
  port: 30005
  mlat_port: 31005
  name: Roof
  web_port: 8080
```

| Field | Meaning |
|---|---|
| `name` | The text on the tabs, at most 40 characters. `Receiver 2`, `Receiver 3` and so on when left out |
| `web_port` | The port of the web pages of the other receiver. Without it there are no extra tabs for this source |
| `web_path` | Optional: the folder on that port that holds `data/`, when that is not `/`. It starts and ends with a slash, for example `/skyaware/` |

This gives a tab **Roof** and, if the other receiver makes graphs with
graphs1090, a tab **Roof graphs**.

The pages on those tabs are the map (tar1090) and the graphs page of this app.
Only data comes from the other receiver: the aircraft and the history of its
map (`data/` and `chunks/` under `web_path`) and the images of its graphs
(`/graphs1090/graphs/`). So the graphs have the history that receiver kept,
and they cost this machine nothing.

- **No page and no script of the other receiver reaches your browser.** A page
  behind Home Assistant ingress counts for the browser as a part of Home
  Assistant, so a script on it could act as you, an administrator. That is
  why the app shows its own pages and passes on data only. Every answer of
  the other receiver gets its type from the path that was asked for (JSON,
  image or plain bytes), is marked so that the browser will not run it, and
  loses headers such as `Set-Cookie`. Until 0.11.0 the app passed on the
  pages of the other receiver as they were; from 0.12.0 it does not.
- The app does not send your login (cookie, token), your user name or the
  address of your Home Assistant to the other receiver.
- What remains: the map of this app draws the data it gets. A receiver that
  was taken over can show aircraft that are not there, and an error in the
  map itself in handling such data cannot be ruled out. Add receivers you
  trust for what they show.
- The tabs look and behave like the map of this app, not like the page of
  the other receiver: settings made there are not used, and SkyAware of
  another receiver is not shown.
- Tested with ultrafeeder (data at `/`, graphs at `/graphs1090/`). The layout
  of a receiver with the PiAware SD card image (`web_path: /skyaware/`, port
  80 or 8080, no graphs) was tested with a stand-in, not with a real one.
- The map reads the format of the other receiver. A much newer readsb could
  send a format this version of the map does not know; an update of the app
  then brings a newer map.
- The tabs exist in the sidebar page only, behind the login of Home
  Assistant; not on port 8081.
- Not for this machine itself, Home Assistant or the Supervisor: such an
  address gets no tabs, and the log says so.
- When the other receiver is off, its map stays empty and says that it gets
  no data, and the graphs tab is not there; the rest of the app does not
  notice. A host name is looked up when the app starts (IPv4 first); when it
  is not found, the log says so and the tabs appear after the next start.

## Graphs

The graphs are about this receiver only, not about the extra receivers on the
map (for those, see "A map and graphs per receiver" above). They need no settings. The first values appear a few minutes after the
first start; the longer periods fill up with time.

- The statistics are kept in memory, about 25 MB, and are written to the data
  of the app when the app stops and once an hour, as one compressed file of at
  most a few MB. A power failure therefore costs at most an hour of graphs,
  and a memory card is not written to every minute.
- A backup of the app holds the graphs. It can be made while the app runs.
- Older copies (`auto-backup-...`, one per week, removed after 60 days) are
  kept next to the current file. If the current file cannot be read at
  start-up, the app uses the copy of this or last week. If nothing can be read
  while there is data, it tries three times, a minute apart. Then it gives the
  files it could not read another name (`localhost.tar.gz.unreadable-<date>`)
  and starts with empty graphs, and says so in the log. The files that were
  set aside are removed after 60 days. The receiver keeps working all the
  time.
- The system graphs show the whole machine, not only this app. The disk graph
  needs a disk with a usual name (`mmcblk0`, `sda`, `nvme0n1`); the temperature
  graph needs `/sys/class/thermal/thermal_zone0`.
- To start again with empty graphs, remove the app and install it again;
  there is no other supported way. That also removes the feeder ID: note it
  first and fill it in as `feeder_id`.

## When something goes wrong: what the app does itself

| What happens | What the app does |
|---|---|
| The stick is unplugged, or cannot be opened | Keeps running and tries again: after 5, 10, 20 seconds and so on, then every 5 minutes, for as long as it takes. The maps of other receivers, the tabs and the graphs keep working. Plug the stick in and reception returns within 5 minutes, or at once after a restart of the app |
| The decoder crashes | Started again, with the same growing pause |
| The decoder runs but hears nothing for 15 minutes | A warning in the log (antenna, cable, or the external receiver), repeated every 6 hours, and a line when messages come back. Nothing is restarted |
| piaware, the web server, the map decoder, a relay, the graphs | Each is started again by itself after a short pause (5 to 60 seconds), with a line in the log: `<name> exited with code <n>, restarting in <n> seconds` |
| The graphs cannot be saved (the disk is full) | A warning in the log, `Graphs: the statistics could not be saved`, and another attempt an hour later. The receiver keeps working |
| The external receiver or an extra receiver is away | Tried again every 30 seconds; the log says so at once and then every 10 minutes |
| FlightAware refuses the login, or piaware cannot start | Tried again every 30 minutes; see Troubleshooting |

## Watchdog

Switch on **Watchdog** on the Info tab. Home Assistant then restarts the app
when a restart can help: when the decoder runs but stopped refreshing its
data for about two minutes, when the web server no longer answers, and when
the app has stopped. It does not restart the app while the app waits for a
stick that is missing, and not for a decoder that runs but receives nothing
(no antenna, an external source that is down): a restart does not help there.
Home Assistant gives up after five attempts; the app then stays stopped until
you start it. See "The app has stopped and stays stopped" under
Troubleshooting.

## Network

No ports are open on the host by default. The map is in the sidebar. On the
**Configuration** tab, under Network, you can open:

| Port | Use |
|---|---|
| 8081 | The maps, the graphs and JSON without logging in to Home Assistant |
| 30005 | Beast output of the decoder |
| 30105 | Beast output of the MLAT results (piaware, while MLAT runs) |
| 30003 | BaseStation (SBS) output |

Port 8081 and port 30105 give MLAT results. FlightAware licenses those for
your own, non-commercial use: do not open these ports to the internet and do
not pass the data on to other sites; see "Licences and sources". The graphs on
port 8081 include the system graphs of the whole machine.

Inside the app more ports listen. They cannot be opened on the host, but
Home Assistant and the other apps on the same machine can reach them, because
all apps share one internal network:

| Port | Listens on | Use |
|---|---|---|
| 8080 | all addresses | The page in the sidebar; the web server refuses every address but that of Home Assistant |
| 30002 | all addresses | Raw output of the decoder |
| 30004 | all addresses | Only with `receiver_type: external`: the input for the Beast data of that receiver |
| 30104 | all addresses | Input of the decoder for the MLAT results of piaware |
| 30106 | all addresses | BaseStation output of the MLAT results (piaware, while MLAT runs) |
| 31004 | this app only | Input of the map decoder |

Anyone on your network can read an opened port. Other apps and Home Assistant
itself reach port 8081 without opening it, at `http://<hostname>:8081`; the
host name is on the Info tab. On that port `/tar1090/` is the map of all
receivers and `/skyaware/` the map of this receiver; `/combined/data/aircraft.json`
has the aircraft of all receivers. `/health` answers 200 while the decoder runs and
refreshes its data, and 503 when it does not: with `"status": "no_decoder"`
while the app waits for a decoder that cannot start (a missing stick), and
`"stale"` when the decoder hangs. The status code does not tell whether
aircraft are received; for that the answer also has the number of messages of
the last minute and the four indicators of piaware (piaware, FlightAware,
MLAT, radio).

`/components` (since 0.15.0) tells what `/health` leaves out: whether the map
of all receivers is refreshed, whether each of your other receivers is
connected and since when, whether the graphs are up to date and when their
statistics were last saved. It always answers 200 and never restarts anything;
the watchdog keeps looking at `/health`. The addresses of your receivers are
not in it: an extra source is named by its place in the option.

## Troubleshooting

**The stick is not found.** The log shows
`rtlsdr: no supported devices found.` or
`rtlsdr: no device matching '...' found.`, then
`dump1090-fa exited with code 1 (failure 1), next attempt in 5 seconds`. The
app keeps running and keeps trying, in the end every 5 minutes; the log then
says `The decoder does not start`. Try another USB port or a powered hub, and
check `device_serial`: with a wrong serial number the stick is not found
either. After plugging the stick in, wait 5 minutes or restart the app.

**The app stops right after it starts.** An option is wrong: the log names it
in a line that starts with `Option` (or says that the options file cannot be
read), followed by `The configuration is not valid`. Correct it on the Configuration tab and start the app. With Watchdog
on, Home Assistant first tries to start the app a few times.

**The app has stopped and stays stopped.** With Watchdog on, Home Assistant
starts a stopped app again, up to five times. After that it leaves the app
stopped. Read the last lines of the log for the reason, correct it and start
the app yourself. A line that ends with `stopping the app` means the decoder
was started with options it does not accept; that is an error in the app, to
report.

**The pages do not load while the app runs.** The log shows
`The web server exited ...` or `... was killed by signal ...`, and the web
server is started again after 5 seconds. If that repeats, the memory of the
machine may be full: the app needs about 150 MB. The receiver and the
feed do not depend on the web server.

**A receiver is missing on the map, or its tabs are gone.** The log has
`Option 'extra_sources' entry ... is not used` with the reason, or `Receiver
pages: ...` when the address of that receiver could not be used. When the
entry is right but the other receiver cannot be reached, the log says
`Map: no data from <host>:<port>`: check that its Beast output listens on the
network and not only on the machine itself, and that no firewall is between.

**The graphs stay empty.** The first values take a few minutes. A line that
starts with `Graphs:` in the log says what happened to stored statistics. On a
machine without `/sys/class/thermal/thermal_zone0` or with an unusual disk
name, only those graphs stay empty.

**Claiming does not work.** Use the button on **This receiver**; it is only
there while the feeder is not claimed. If FlightAware says it finds no
receiver, the browser and Home Assistant do not share one internet connection
(a VPN, a mobile connection): then claim with the button, which does not
depend on the address. After claiming, restart the app.

**The position is missing or wrong.** `Home Assistant has no usable location`
or `Could not read the location from Home Assistant` in the log means the app
could not take the location of Home Assistant; it then uses the one you set at
FlightAware. `No receiver position known` means there is none at all: the map
has no range rings and no distances. Fill in `latitude` and `longitude`. MLAT
does not use this position but the one you set at FlightAware.

**The log says the feeder ID was removed or is not valid.** `The feeder ID
stored in /data is not valid; piaware will request a new one` means the stored
ID was damaged; the receiver then appears at FlightAware as a new, unclaimed
feeder. Fill in your own ID as `feeder_id` and restart.

**The tab of another receiver shows a map without aircraft.** The map is that
of this app; the aircraft come from the other receiver. Check `web_port`, and
`web_path` when its data is not at `/data/` (for the PiAware SD card image:
`/skyaware/`). The map says "Problem fetching data from the server" when the
other receiver does not answer.

**The stick is in use.** The log shows `usb_claim_interface error -6` or
`rtlsdr: error opening the RTLSDR device`. Another app has the stick open; two
programs cannot share one stick. Stop the other app, or give each app its own
stick with `device_serial`.

**The kernel driver.** `Detached kernel driver` in the log is normal: the
operating system loads a TV driver for the stick, and the decoder takes the
stick over. Nothing has to be blacklisted. When the app stops, the driver takes
the stick back.

**No aircraft.** After 15 minutes without a single message the log says `No
messages were received in the last 15 minutes`. Check the antenna and its cable first. The log line
`rtlsdr: tuner gain set to ...` shows that the stick works. Indoors and without
a view of the sky the range is small. Try `gain: max` if `autogain` settles
very low.

**No MLAT.** The indicator is red or stays amber: check that MLAT is on at
FlightAware and that position and height are set there, that `allow_mlat` is
on, and that the feeder is claimed. Amber at quiet hours is normal.

**No connection with FlightAware.** The FlightAware indicator in SkyAware is
red, or the log repeats `Connection to adept server at ... failed`. piaware
needs outgoing TCP port 1200 to `piaware.flightaware.com`; MLAT also sends
UDP to a FlightAware server on a port that FlightAware chooses. Check a
firewall and a DNS filter such as Pi-hole or AdGuard.

**FlightAware refuses the login.** The log shows
`FlightAware refused the login of piaware`. The feeder ID is not accepted:
check the option `feeder_id`, and on the FlightAware website whether the
feeder still exists. The app tries again every 30 minutes and at every start;
the maps keep working meanwhile. `piaware could not start (exit code 6)` is
handled the same way.

**The map has no background, or no photo of the aircraft.** The map tiles and
the photos come from the internet, straight to your browser; see "What your
browser fetches from others". A DNS filter or browser extension that blocks
them leaves an empty map with aircraft on it.

**After an update the app does not start.** Read the log and start the app
once more. If it keeps failing, restore the backup that Home Assistant offered
to make before the update.

## Known limitations

- The decoder can open every USB device of the machine, not only the stick:
  Home Assistant gives an app with USB access all of them, and their device
  files have one group. The decoder is an ordinary user without capabilities
  in an AppArmor profile of its own, so an error in it reaches no file of the
  app and not the Supervisor; another USB device it could reach.
- The app may ask Home Assistant for its location (`homeassistant_api`). That
  right is as wide as that of an administrator. Only the start script uses
  it, once; the services cannot.
- 1090 MHz only: no UAT (978 MHz), no second stick, no bias tee switch.
- tar1090 runs on dump1090-fa. Its history of several days and its heatmap
  need another decoder (readsb) and are not available; the tracks of the last
  hour are, and they start again when the app restarts.
- Aircraft types and registrations on the tar1090 map come from a database in
  the image, made from the Mictronics aircraft database alone. It is as old as
  the version of the app; new aircraft show up without type until an update.
  It knows fewer aircraft than the database tar1090 normally uses, mostly in
  the United States, and no markings for aircraft that asked not to be shown
  (LADD, PIA). "Jump to Airport" by airport code does not work; coordinates
  do. Military aircraft are marked only when the database marks them.
- The tabs of another receiver show the map and the graphs page of this app
  with the data of that receiver, not its own pages.
- At most 8 extra receivers.
- The app needs about 150 MB of memory (121 MB measured on a Home Assistant
  Yellow with one extra receiver), of which about 25 MB for the statistics of
  the graphs.
- The graphs have no settings: units (nautical miles, Celsius) and colours are
  the defaults of graphs1090.
- piaware cannot update or restart itself here; updates come as a new version
  of the app.
- A changed position at FlightAware or in Home Assistant is picked up at the
  next start of the app.
- The receiver position is only as private as `json_location_accuracy` and the
  ports you open: on port 8081 everyone on your network can read it, and the
  graphs of the whole machine too.
- The app filters the log: a full feeder ID and the receiver position are
  removed in every form that piaware and the decoders print them today. A
  later version of those programs could print them in a form the filter does
  not know. The log does show
  the FlightAware user name the feeder is claimed by and the address of its
  statistics page, as piaware prints them; `/status.json` on port 8081 has
  that address too. Look for them before you paste a log somewhere.
- Other apps on the same Home Assistant can reach the ports of the decoder
  (see Network). An app that sends Beast data to port 30104, or to 30004 with
  an external receiver, adds it to what this app feeds to FlightAware. Only
  install apps you trust; the same holds for a PiAware installed in the usual
  way.
- The map needs internet for its background.

## What your browser fetches from others

The app itself connects to FlightAware, to the receivers you entered in the
options (`external_host` and `extra_sources`: their Beast ports and, with
`web_port`, their web pages) and, at every start, to Home Assistant for its
location when the options have none. The pages in your browser fetch more, straight from your browser, so those services see your internet address
and what was asked:

- **Map tiles.** Both maps start with OpenStreetMap
  (`tile.openstreetmap.org`). Its usage policy asks for a referrer, so the
  browser tells the tile server the address of the page, without the path:
  for the sidebar page that is the address of your Home Assistant. The tiles
  asked for show roughly where you look, and so where the receiver is.
- **Aircraft photos.** When you select an aircraft on a tar1090 map (**All
  receivers** and the tabs of other receivers), the map asks
  `api.planespotters.net` for a photo, with the address (hex), registration
  and type of that aircraft, and then loads the picture from the address that
  service returns. The app has no setting for this; a browser extension or a
  DNS filter that blocks `planespotters.net` stops it.
- **Only when you choose them in a map:** other map layers and overlays
  (among them `openstreetmap.de`, `openfreemap.org`, `cartocdn.com`,
  `arcgisonline.com`, `rainviewer.com`, `mesonet.agron.iastate.edu`,
  `maps.dwd.de`, NASA GIBS and `raw.githubusercontent.com`), and in tar1090
  the route lookup at `adsb.im` when you switch it on.
- **Links.** SkyAware links to pages of flightaware.com and airframes.org for
  an aircraft; they open only when you click them.

The graphs page fetches nothing from others.

## Removing

1. If you want to keep the receiver's history at FlightAware, note the feeder
   ID first (see above). Uninstalling removes the data of the app, including
   the feeder ID. A backup of the app keeps it too.
2. Stop the app and choose **Uninstall**.
3. Optionally remove the repository from the store, and the site from your
   FlightAware account.

Nothing was changed on the host: the stick works again for other uses as soon
as the app stops.

## Moving from a local install to the repository

The app in the folder for local apps (`/local_apps`, formerly `/addons`) and the app from the GitHub repository are two
different apps for Home Assistant, each with its own data. Only one of them can
use the stick. The feeder ID moves with the option `feeder_id`:

1. Look up the feeder ID on your FlightAware statistics page. The log of the
   app shows the first eight characters, to compare.
2. Make a backup and stop the local app. Switch off **Start on boot** for it.
3. Add the repository and install PiAware from it, as described above.
4. Copy the options from the local app and fill in `feeder_id`.
5. Start the new app. The log must show the same first eight characters, and
   your FlightAware page must show the receiver as online again.
6. Switch on **Watchdog** and uninstall the local app.

The internal host name changes from `local-piaware` to `367a24ff-piaware`.

## Licences and sources

The app itself (this repository) is under the MIT licence. The image contains
software of others. What the build changes in it is listed below the table.

| Software | Licence | Source |
|---|---|---|
| piaware 11.1 | BSD-2-Clause | <https://github.com/flightaware/piaware>, built with <https://github.com/flightaware/piaware_builder> |
| faup978 of dump978 11.1 (in piaware, not used) | BSD-2-Clause | <https://github.com/flightaware/dump978> |
| dump1090-fa 11.1 with SkyAware | GPL-2.0-or-later, parts BSD-3-Clause. Inside SkyAware: OpenLayers (BSD-2-Clause), jQuery and jQuery UI (MIT), the layer switcher (MIT), the flags (CC-BY-SA-3.0) and the aircraft markers (CC-BY-SA-3.0 and CC-BY-3.0); see `/usr/share/doc/dump1090-fa/copyright` | <https://github.com/flightaware/dump1090> |
| mlat-client 0.2.13 (in piaware), a program frozen with cx_Freeze together with the Python runtime | GPL-3.0-or-later; cx_Freeze and the Python runtime under the Python Software Foundation licence | <https://github.com/mutability/mlat-client> |
| tcllauncher 1.10 (in piaware) | BSD-3-Clause | <https://github.com/flightaware/tcllauncher> |
| rtl-sdr and librtlsdr | GPL-2.0-or-later | Debian package `rtl-sdr` |
| tar1090 (a commit of its master branch, see the `Dockerfile`) | GPL-2.0-or-later, bundled libraries under their own licences | <https://github.com/wiedehopf/tar1090> |
| Aircraft database for tar1090 (a commit, see the `Dockerfile`) | Open Data Commons Attribution License. Contains information from the [Mictronics aircraft database](https://github.com/Mictronics/aircraft-database), which is made available under the [ODC Attribution License](https://opendatacommons.org/licenses/by/1-0/); converted to the file layout of tar1090 by `build/aircraft-db.py`, nothing added | <https://github.com/Mictronics/aircraft-database> |
| graphs1090 (a commit of its master branch, see the `Dockerfile`) | MIT | <https://github.com/wiedehopf/graphs1090> |
| collectd | MIT (the daemon) and GPL-2.0-only or GPL-2.0-or-later (the plugins) | Debian package `collectd-core` |
| rrdtool | GPL-2.0-or-later, with an exception for free software | Debian package `rrdtool` |
| DejaVu fonts | Bitstream Vera licence | Debian package `fonts-dejavu-core` |
| lighttpd | BSD-3-Clause | Debian package `lighttpd` |
| procps | GPL-2.0-or-later, LGPL-2.1-or-later | Debian package `procps` |
| socat | GPL-2.0-only, with an exception for OpenSSL | Debian package `socat` |
| Base image with s6-overlay, bashio and tempio | Apache-2.0, ISC, MIT | <https://github.com/home-assistant/docker-base> |
| Debian 13 (trixie) | various | <https://www.debian.org> |

The licence texts are in the image under `/usr/share/doc/<package>/copyright`;
those of tar1090 and graphs1090 are `/usr/local/share/tar1090/LICENSE` and
`/usr/local/share/graphs1090/LICENSE`. The folder of the aircraft database
holds `SOURCE-AND-LICENCE.txt` with its source and `LICENSE` with the text of
its licence.

The exact commit of every source is in the image as
`/usr/share/doc/piaware-app/SOURCES.txt` and, with the list of Debian packages
of each architecture, attached to the
[release](https://github.com/tedsluis/ha-app-piaware/releases) of each version.
If one of those addresses no longer gives the source of a program under the
GPL in the image, open an issue and the maintainer will provide it, up to
three years after the release of that version.

The FlightAware software is built from source by `piaware_builder`, at the
same pinned commits on aarch64 and amd64; both images hold the same Debian
packages. The build makes two changes to SkyAware: `status.json` is
requested with a relative address, and the page sends a referrer to the map
tile servers. tar1090 gets that same referrer setting and the folder name of
the aircraft database, and is otherwise unchanged. The three changed files say
so in their last line, with the date of the build. Also: a bitstream for the
bladeRF radio that comes with dump1090-fa and the init scripts of the
FlightAware packages are removed; the settings file and the collectd
configuration of graphs1090 are adapted (statistics in memory, log to the
container log) and the collectd plugins it does not use are removed; and no
program keeps a setuid or setgid bit. All of this is in the `Dockerfile` in
this repository, which is the complete recipe for the image.

MLAT positions come from FlightAware under its
[MLAT results licence](https://github.com/flightaware/piaware/blob/master/MLAT-RESULTS-LICENSE.md).
Read it; in short:

- They are for your personal, non-commercial use, for as long as you feed
  FlightAware.
- You may share the SkyAware page with others. You may not pass the results
  on for commercial use or to the general public in formats such as JSON,
  Beast or BaseStation: so not through port 8081, 30105 or 30106 of this app.
- Combining them with other data sources is allowed for your personal,
  non-commercial purposes only. The map **All receivers** and
  `/combined/data/` are such a combination.
- Nothing but Mode A/C/S and ADS-B that your own receiver heard may be fed to
  FlightAware: no MLAT results and no data of third parties. The app keeps
  both away from what it feeds.

The MLAT results of an extra source come under the terms of the network that
computed them.

FlightAware, PiAware and SkyAware are trademarks of FlightAware, LLC
(FlightAware's terms of use list them as FlightAware®, FlightAware PiAware™
and SkyAware®); this app is not made, endorsed or supported by FlightAware.
Feeding is subject to FlightAware's terms.

## Support

This app is maintained by one person, in spare time, and is tried on one Home
Assistant Yellow. "Experimental" means: a new version can change behaviour,
and the changelog says so when it does.

- Questions and bugs: <https://github.com/tedsluis/ha-app-piaware/issues>.
  Mention the version of the app, the machine (aarch64 or amd64), the receiver
  type and the relevant part of the log. The log hides the feeder ID and the
  position, but does show your FlightAware user name; read it before you post.
- A security problem: report it privately, see
  <https://github.com/tedsluis/ha-app-piaware/security/policy>.
