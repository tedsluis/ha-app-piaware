# Changelog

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
