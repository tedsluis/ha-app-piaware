# PiAware

This app is under construction. Version 0.2.0 contains dump1090-fa 11.1 and
piaware 11.1 and starts the decoder, but it does not feed FlightAware yet and
has no web interface.

## Options

| Option | Default | Meaning |
|---|---|---|
| `receiver_type` | `rtlsdr` | `rtlsdr` for an RTL-SDR stick, `external` for a Beast source on the network |
| `external_host`, `external_port` | empty, `30005` | Only for `external`: where the Beast data comes from |
| `device_serial` | empty | Serial number of the stick; empty means the first stick |
| `gain` | `autogain` | `autogain` (adaptive), `max` or a number in dB |
| `ppm` | `0` | Frequency correction |
| `log_level` | `info` | How much the app writes to its log |
