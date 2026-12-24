# PiAware

Receives ADS-B on 1090 MHz with an RTL-SDR stick (dump1090-fa 11.1), sends the
data to FlightAware (piaware 11.1) and shows the SkyAware map in the sidebar.

**Status: experimental.** Tested on a Home Assistant Yellow with an RTL-SDR
stick. Full installation and troubleshooting instructions follow in a later
version.

## Options

| Option | Default | Meaning |
|---|---|---|
| `feeder_id` | empty | An existing FlightAware feeder ID. Empty: the ID stored by this app, or a new one |
| `latitude`, `longitude` | empty | Position of the receiver for the map and distances. Empty: the location of Home Assistant |
| `receiver_type` | `rtlsdr` | `rtlsdr` for an RTL-SDR stick, `external` for a Beast source on the network |
| `external_host`, `external_port` | empty, `30005` | Only for `external`: where the Beast data comes from |
| `device_serial` | empty | Serial number of the stick; empty means the first stick |
| `gain` | `autogain` | `autogain` (adaptive), `max` or a number in dB |
| `ppm` | `0` | Frequency correction of the stick |
| `allow_mlat` | on | Take part in multilateration (MLAT) |
| `mlat_results` | on | Show MLAT results on the map |
| `json_location_accuracy` | `1` | How precise the receiver position is in the JSON: 0 none, 1 approximate, 2 exact |
| `log_level` | `info` | How much the app writes to its log |

The app checks the options when it starts. If one is wrong, it writes what is
wrong to the log and stops.

## Position and MLAT

`latitude` and `longitude` are only used locally, for the map and for distances.
MLAT uses the position and antenna height that you set on the FlightAware
website (My ADS-B). The two are independent.

## Feeder ID

The feeder ID identifies this receiver at FlightAware. The app keeps it in its
own data, so it survives updates, rebuilds and restores from a backup. The log
only shows the first eight characters.

## Watchdog

Switch on **Watchdog** on the Info tab of the app. Home Assistant then restarts
the app when the decoder stops producing data for more than a minute.

## Network

No ports are open on the host by default. The map is available in the sidebar.
On the Network section of the Configuration tab you can open:

| Port | Use |
|---|---|
| 8081 | SkyAware map and JSON without logging in to Home Assistant |
| 30005 | Beast output of the decoder |
| 30105 | Beast output of the MLAT results |
| 30003 | BaseStation (SBS) output |

## Moving from a local install to the repository

The app in the folder `/addons` and the app from the GitHub repository are two
different apps for Home Assistant, each with its own data. Only one of them can
use the stick. The feeder ID moves with the option `feeder_id`:

1. Look up the feeder ID: on flightaware.com under My ADS-B, in the site
   information of your receiver. The log of the app shows the first eight
   characters, to compare.
2. Make a backup and stop the local app. Switch off **Start on boot** for it.
3. Add `https://github.com/tedsluis/ha-app-piaware` under Settings, Apps,
   App store, Repositories, and install PiAware from that repository.
4. Copy the options from the local app and fill in `feeder_id`.
5. Start the new app. The log must show the same first eight characters, and
   your FlightAware page must show the receiver as online again.
6. Switch on **Watchdog** and uninstall the local app.

The internal host name changes from `local-piaware` to `367a24ff-piaware`.
