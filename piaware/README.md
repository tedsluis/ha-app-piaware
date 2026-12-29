# PiAware

Receives ADS-B on 1090 MHz with an RTL-SDR stick (dump1090-fa), feeds
FlightAware (piaware) and shows the aircraft on a map in Home Assistant
(tar1090 and SkyAware), with graphs of the reception (graphs1090). Other
receivers on your network can be added to the map, and each can get tabs of
its own with a map of its aircraft and its graphs.

Plug in the stick, start the app and claim the feeder at FlightAware. The
Documentation tab describes every step.

**Status: experimental.**

Aircraft types and registrations on the map: contains information from the
[Mictronics aircraft database](https://github.com/Mictronics/aircraft-database),
which is made available under the
[ODC Attribution License](https://opendatacommons.org/licenses/by/1-0/).
