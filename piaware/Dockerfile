# https://contributors.home-assistant.io/apps/guides/dockerfile/
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie@sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e

# ------------------------------------------------------------------------------
# Common base
# ------------------------------------------------------------------------------
# hadolint ignore=DL3006
FROM ${BUILD_FROM} AS base

# ------------------------------------------------------------------------------
# Packages. FlightAware publishes packages for arm64 only, so for amd64 they are
# built here from the official source. On arm64 this stage only creates an empty
# /out. One stage with a condition, instead of one stage per architecture, so
# that every build engine does the same amount of work.
# ------------------------------------------------------------------------------
FROM base AS packages

ARG TARGETARCH
# renovate: datasource=github-tags depName=flightaware/piaware_builder
ARG PIAWARE_VERSION=11.1
# renovate: datasource=github-tags depName=flightaware/dump1090
ARG DUMP1090_VERSION=11.1
# renovate: datasource=github-tags depName=flightaware/tcllauncher
ARG TCLLAUNCHER_VERSION=1.10
# renovate: datasource=github-tags depName=mutability/mlat-client
ARG MLAT_CLIENT_VERSION=0.2.13

WORKDIR /build

# Build tools
# hadolint ignore=DL3008
RUN \
    mkdir /out \
    && if [ "${TARGETARCH}" = "amd64" ]; then \
        apt-get update \
        && apt-get install -y --no-install-recommends \
            build-essential \
            debhelper \
            devscripts \
            git \
            patch \
            wget \
        && rm -rf /var/lib/apt/lists/*; \
    fi

# dump1090-fa, with RTL-SDR support only
# hadolint ignore=DL3003
RUN \
    if [ "${TARGETARCH}" = "amd64" ]; then \
        git clone --quiet --depth 1 --branch "v${DUMP1090_VERSION}" \
            https://github.com/flightaware/dump1090.git dump1090 \
        && dump1090/prepare-build.sh trixie /build/package-dump1090 \
        && cd /build/package-dump1090 \
        && export DEB_BUILD_PROFILES="custom rtlsdr" \
        && apt-get update \
        && apt-get build-dep -y --no-install-recommends . \
        && dpkg-buildpackage -b --no-sign \
        && cp /build/dump1090-fa_*.deb /out/ \
        && rm -rf /var/lib/apt/lists/*; \
    fi

# piaware, with the pinned tcllauncher and mlat-client
# hadolint ignore=DL3003
RUN \
    if [ "${TARGETARCH}" = "amd64" ]; then \
        git clone --quiet --depth 1 --branch "v${PIAWARE_VERSION}" \
            https://github.com/flightaware/piaware_builder.git piaware_builder \
        && grep -q "piaware.git v${PIAWARE_VERSION} " piaware_builder/sensible-build.sh \
        && grep -q "tcllauncher.git v${TCLLAUNCHER_VERSION} " piaware_builder/sensible-build.sh \
        && grep -q "mlat-client.git v${MLAT_CLIENT_VERSION} " piaware_builder/sensible-build.sh \
        && piaware_builder/sensible-build.sh trixie /build/package-piaware \
        && cd /build/package-piaware \
        && apt-get update \
        && apt-get build-dep -y --no-install-recommends . \
        && dpkg-buildpackage -b --no-sign \
        && cp /build/piaware_*.deb /out/ \
        && rm -rf /var/lib/apt/lists/*; \
    fi

# ------------------------------------------------------------------------------
# Runtime image
# ------------------------------------------------------------------------------
FROM base

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

ARG TARGETARCH
# renovate: datasource=github-tags depName=flightaware/piaware_builder
ARG PIAWARE_VERSION=11.1
# renovate: datasource=github-tags depName=flightaware/dump1090
ARG DUMP1090_VERSION=11.1
ARG FLIGHTAWARE_APT_REPOSITORY_VERSION=1.3
ARG FLIGHTAWARE_APT_REPOSITORY_SHA256=20bdb73536845d9d95bc4659973e7ed07bc0fbdda7491045b82a66d5361046cc
ARG FLIGHTAWARE_APT_URL=https://www.flightaware.com/adsb/piaware/files/packages

# hadolint ignore=DL3008
RUN \
    --mount=type=bind,from=packages,source=/out,target=/debs \
    apt-get update \
    && case "${TARGETARCH}" in \
        arm64) \
            curl -sSLf -o /tmp/fa-repo.deb \
                "${FLIGHTAWARE_APT_URL}/pool/piaware/f/flightaware-apt-repository/flightaware-apt-repository_${FLIGHTAWARE_APT_REPOSITORY_VERSION}_all.deb" \
            && echo "${FLIGHTAWARE_APT_REPOSITORY_SHA256}  /tmp/fa-repo.deb" | sha256sum -c - \
            && apt-get install -y --no-install-recommends /tmp/fa-repo.deb \
            && rm /tmp/fa-repo.deb \
            && apt-get update \
            && apt-get install -y --no-install-recommends \
                "dump1090-fa=${DUMP1090_VERSION}" \
                "piaware=${PIAWARE_VERSION}" \
            ;; \
        amd64) \
            apt-get install -y --no-install-recommends \
                /debs/dump1090-fa_*.deb \
                /debs/piaware_*.deb \
            ;; \
        *) echo "Unsupported TARGETARCH: ${TARGETARCH}" && exit 1 ;; \
    esac \
    && apt-get install -y --no-install-recommends \
        rtl-sdr \
        socat \
    # piaware looks for init scripts to restart the decoder; there must be none
    && rm -f /etc/init.d/dump1090* /etc/init.d/piaware* /etc/init.d/skyaware978* \
    # SkyAware asks for /status.json with an absolute path, which breaks behind ingress
    && [ "$(grep -c "ajax('/status.json'" /usr/share/skyaware/html/script.js)" = "2" ] \
    && sed -i "s|ajax('/status.json'|ajax('status.json'|" /usr/share/skyaware/html/script.js \
    # Home Assistant serves ingress pages with "Referrer-Policy: no-referrer";
    # OpenStreetMap refuses map tiles to pages that send no referrer
    && [ "$(grep -c '<meta charset="utf-8"/>' /usr/share/skyaware/html/index.html)" = "1" ] \
    && sed -i 's|<meta charset="utf-8"/>|&<meta name="referrer" content="strict-origin-when-cross-origin"/>|' \
        /usr/share/skyaware/html/index.html \
    && rm -rf /var/lib/apt/lists/* /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# Services, scripts and configuration
COPY rootfs /

# The app version, reported by /health
ARG BUILD_VERSION=dev
RUN echo "${BUILD_VERSION}" > /etc/piaware-app/version

# Unhealthy when the decoder stops refreshing aircraft.json
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=2 \
    CMD ["/usr/local/bin/healthcheck"]

LABEL \
    org.opencontainers.image.title="Home Assistant App: PiAware" \
    org.opencontainers.image.description="ADS-B receiver (dump1090-fa) that feeds FlightAware, with the SkyAware map." \
    org.opencontainers.image.source="https://github.com/tedsluis/ha-app-piaware" \
    org.opencontainers.image.licenses="MIT"
