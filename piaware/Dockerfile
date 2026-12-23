# https://contributors.home-assistant.io/apps/guides/dockerfile/
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie@sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e
# hadolint ignore=DL3006
FROM ${BUILD_FROM}

# Services, scripts and configuration
COPY rootfs /

LABEL \
    org.opencontainers.image.title="Home Assistant App: PiAware" \
    org.opencontainers.image.description="ADS-B receiver (dump1090-fa) that feeds FlightAware, with the SkyAware map." \
    org.opencontainers.image.source="https://github.com/tedsluis/ha-app-piaware" \
    org.opencontainers.image.licenses="MIT"
