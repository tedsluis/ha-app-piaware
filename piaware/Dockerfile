# https://contributors.home-assistant.io/apps/guides/dockerfile/
ARG BUILD_FROM=ghcr.io/home-assistant/base-debian:trixie@sha256:a7e1db1748f4b3c2d5c01d680f5f85ab32bfd3a0d320d1a9647e6a74e049ed9e

# ------------------------------------------------------------------------------
# The FlightAware sources, for both build stages
# ------------------------------------------------------------------------------
# Every source is pinned to a tag and to the commit behind that tag. A tag can
# be moved, a commit cannot: the build stops when a checkout is not exactly
# this commit. Renovate updates each version together with its commit.
# renovate: datasource=github-tags depName=flightaware/piaware_builder
ARG PIAWARE_BUILDER_VERSION=11.1
ARG PIAWARE_BUILDER_COMMIT=27f17b2938322d2e695739aed0ae8b61bbc00f33
# renovate: datasource=github-tags depName=flightaware/piaware
ARG PIAWARE_VERSION=11.1
ARG PIAWARE_COMMIT=8480286b449e88d8446bc56068ef80eb2d8c8c82
# renovate: datasource=github-tags depName=flightaware/dump1090
ARG DUMP1090_VERSION=11.1
ARG DUMP1090_COMMIT=0339a57b89cd6e61856cbb13ae342c31ae7be5ac
# renovate: datasource=github-tags depName=flightaware/dump978
ARG DUMP978_VERSION=11.1
ARG DUMP978_COMMIT=f40aa9a0d2d0a0067c0c628b44ba316f7049b8ce
# These two are chosen by piaware_builder, not by us. Renovate leaves them
# alone; when piaware_builder moves to another version the build says so, and
# tests/update-pins.sh rewrites the four lines.
ARG TCLLAUNCHER_VERSION=1.10
ARG TCLLAUNCHER_COMMIT=191986719758b51d75d2604d5c98193e27d4337d
ARG MLAT_CLIENT_VERSION=0.2.13
ARG MLAT_CLIENT_COMMIT=fe70767be859100176983b948140046b6ecdd34a
# tar1090, the map of all receivers. It has no releases: pinned to a commit of
# its master branch, which Renovate moves forward once a month.
# renovate: datasource=git-refs packageName=https://github.com/wiedehopf/tar1090 branch=master
ARG TAR1090_COMMIT=dd4985207b3b27d587d51ac06c2d0701567ba3cc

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
# The pinned sources, set before the first FROM
ARG PIAWARE_BUILDER_VERSION
ARG PIAWARE_BUILDER_COMMIT
ARG PIAWARE_VERSION
ARG PIAWARE_COMMIT
ARG DUMP1090_VERSION
ARG DUMP1090_COMMIT
ARG DUMP978_VERSION
ARG DUMP978_COMMIT
ARG TCLLAUNCHER_VERSION
ARG TCLLAUNCHER_COMMIT
ARG MLAT_CLIENT_VERSION
ARG MLAT_CLIENT_COMMIT

WORKDIR /build

# Build tools and the two checks used below
# hadolint ignore=DL3008,SC2016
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
        && rm -rf /var/lib/apt/lists/* \
        # check-pin <directory> <commit>: the checkout must be exactly this commit
        && printf '%s\n' '#!/bin/sh' \
            'found="$(git -C "/build/$1" rev-parse HEAD)"' \
            '[ "${found}" = "$2" ] && exit 0' \
            'echo "PIN MISMATCH: $1 is at commit ${found}, the Dockerfile expects $2. Run tests/update-pins.sh." >&2' \
            'exit 1' > /build/check-pin \
        # check-version <repository> <version>: piaware_builder must use this tag
        && printf '%s\n' '#!/bin/sh' \
            'grep -q "/$1.git v$2 " /build/piaware_builder/sensible-build.sh && exit 0' \
            'echo "VERSION MISMATCH: piaware_builder does not build $1 v$2. Run tests/update-pins.sh." >&2' \
            'exit 1' > /build/check-version \
        && chmod 755 /build/check-pin /build/check-version; \
    fi

# dump1090-fa, with RTL-SDR support only
# hadolint ignore=DL3003
RUN \
    if [ "${TARGETARCH}" = "amd64" ]; then \
        git clone --quiet --depth 1 --branch "v${DUMP1090_VERSION}" \
            https://github.com/flightaware/dump1090.git dump1090 \
        && /build/check-pin dump1090 "${DUMP1090_COMMIT}" \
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
        git clone --quiet --depth 1 --branch "v${PIAWARE_BUILDER_VERSION}" \
            https://github.com/flightaware/piaware_builder.git piaware_builder \
        && /build/check-pin piaware_builder "${PIAWARE_BUILDER_COMMIT}" \
        && /build/check-version piaware "${PIAWARE_VERSION}" \
        && /build/check-version dump1090 "${DUMP1090_VERSION}" \
        && /build/check-version dump978 "${DUMP978_VERSION}" \
        && /build/check-version tcllauncher "${TCLLAUNCHER_VERSION}" \
        && /build/check-version mlat-client "${MLAT_CLIENT_VERSION}" \
        && piaware_builder/sensible-build.sh trixie /build/package-piaware \
        && /build/check-pin package-piaware/piaware "${PIAWARE_COMMIT}" \
        && /build/check-pin package-piaware/dump1090 "${DUMP1090_COMMIT}" \
        && /build/check-pin package-piaware/dump978 "${DUMP978_COMMIT}" \
        && /build/check-pin package-piaware/tcllauncher "${TCLLAUNCHER_COMMIT}" \
        && /build/check-pin package-piaware/mlat-client "${MLAT_CLIENT_COMMIT}" \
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
ARG PIAWARE_VERSION
ARG DUMP1090_VERSION
ARG TAR1090_COMMIT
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
    # procps: tar1090.sh stops its helpers with pkill
    && apt-get install -y --no-install-recommends \
        procps \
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

# tar1090: the page and the script that keeps the recent history. GitHub names
# the archive after the commit, so a moved branch cannot change what is built.
RUN \
    mkdir -p /tmp/tar1090 /usr/local/share/tar1090 \
    && curl -sSLf "https://github.com/wiedehopf/tar1090/archive/${TAR1090_COMMIT}.tar.gz" \
        | tar -xz --strip-components=1 -C /tmp/tar1090 \
    && cp -R /tmp/tar1090/html /tmp/tar1090/tar1090.sh /tmp/tar1090/LICENSE /tmp/tar1090/version \
        /usr/local/share/tar1090/ \
    && echo "${TAR1090_COMMIT}" > /usr/local/share/tar1090/commit \
    # the same referrer policy as for SkyAware, for the map tiles behind ingress
    && [ "$(grep -c '<meta charset="utf-8"/>' /usr/local/share/tar1090/html/index.html)" = "1" ] \
    && sed -i 's|<meta charset="utf-8"/>|&<meta name="referrer" content="strict-origin-when-cross-origin"/>|' \
        /usr/local/share/tar1090/html/index.html \
    # the page must not ask for anything by an absolute path, which breaks behind ingress
    && ! grep -En "(src|href)=\"/[A-Za-z0-9]" /usr/local/share/tar1090/html/index.html \
    && useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin tar1090 \
    && rm -rf /tmp/tar1090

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
    org.opencontainers.image.description="ADS-B receiver (dump1090-fa) that feeds FlightAware, with the SkyAware and tar1090 maps." \
    org.opencontainers.image.source="https://github.com/tedsluis/ha-app-piaware" \
    org.opencontainers.image.licenses="MIT"
