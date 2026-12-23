# PiAware

Receives ADS-B on 1090 MHz with an RTL-SDR stick (dump1090-fa 11.1), sends the
data to FlightAware (piaware 11.1) and shows the SkyAware map in the sidebar.

**Status: experimental.** This version has only been tested without hardware.
Installation, claiming the feeder and troubleshooting are described in a later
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
