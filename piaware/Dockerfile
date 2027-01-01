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
ARG TAR1090_COMMIT=2658c46d962361cba11df30083af5d77ae73c21b
# The aircraft database of Mictronics: registration and type for the list on the
# map. A commit of its main branch, which is updated every week.
# renovate: datasource=git-refs packageName=https://github.com/Mictronics/aircraft-database branch=main
ARG AIRCRAFT_DB_COMMIT=a473eeefc0f5e68ee5c7e2e17ba705eccb53c5d3
# graphs1090, the performance graphs; no releases either
# renovate: datasource=git-refs packageName=https://github.com/wiedehopf/graphs1090 branch=master
ARG GRAPHS1090_COMMIT=2f9631489b8686773d62037159003ee283465940

# ------------------------------------------------------------------------------
# Common base
# ------------------------------------------------------------------------------
# hadolint ignore=DL3006
FROM ${BUILD_FROM} AS base

# The packages of the base image are as old as that image. Bring them up to
# date, so that a release carries the security updates of Debian of that day.
# APT_DAY makes a build with a cache do this again on another day; tests/build.sh
# passes the date, a release is built without a cache.
ARG APT_DAY=none
# hadolint ignore=DL3005
RUN \
    echo "packages as of ${APT_DAY}" \
    && apt-get update \
    && apt-get upgrade -y --no-install-recommends \
    && rm -rf /var/lib/apt/lists/* /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# ------------------------------------------------------------------------------
# tar1090, the aircraft database and graphs1090. They have no releases; each is
# fetched as one commit with git, which checks the content against the commit.
# ------------------------------------------------------------------------------
FROM base AS sources

ARG TAR1090_COMMIT
ARG AIRCRAFT_DB_COMMIT
ARG GRAPHS1090_COMMIT

# hadolint ignore=DL3008
RUN \
    apt-get update \
    && apt-get install -y --no-install-recommends git python3 unzip \
    && rm -rf /var/lib/apt/lists/* \
    && fetch() { \
        git init --quiet "/src/$2" \
        && git -C "/src/$2" fetch --quiet --depth 1 "https://github.com/$1/$2.git" "$3" \
        && git -C "/src/$2" checkout --quiet FETCH_HEAD \
        && [ "$(git -C "/src/$2" rev-parse HEAD)" = "$3" ] \
        && rm -rf "/src/$2/.git"; \
    } \
    && fetch wiedehopf tar1090 "${TAR1090_COMMIT}" \
    && fetch Mictronics aircraft-database "${AIRCRAFT_DB_COMMIT}" \
    && fetch wiedehopf graphs1090 "${GRAPHS1090_COMMIT}"

# The aircraft database in the form the map asks for, made from the export of
# Mictronics alone (see build/aircraft-db.py and decision D40)
COPY build/aircraft-db.py /usr/local/bin/aircraft-db.py
RUN \
    unzip -q /src/aircraft-database/indexedDB_old.zip -d /tmp/old \
    && unzip -q /src/aircraft-database/indexedDB.zip -d /tmp/new \
    && python3 /usr/local/bin/aircraft-db.py /tmp/old /tmp/new /src/aircraft-db \
    && [ -s /src/aircraft-database/LICENSE ] \
    && cp /src/aircraft-database/LICENSE /src/aircraft-db/LICENSE \
    && rm -rf /tmp/old /tmp/new

# ------------------------------------------------------------------------------
# Packages. dump1090-fa and piaware are built here from the official source, at
# pinned commits, for both architectures alike (decision D40).
# ------------------------------------------------------------------------------
FROM base AS packages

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
    && apt-get update \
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
    && chmod 755 /build/check-pin /build/check-version

# dump1090-fa, with RTL-SDR support only
# hadolint ignore=DL3003
RUN \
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
    && rm -rf /var/lib/apt/lists/*

# piaware, with the pinned tcllauncher and mlat-client
# hadolint ignore=DL3003
RUN \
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
    && rm -rf /var/lib/apt/lists/*

# ------------------------------------------------------------------------------
# Runtime image
# ------------------------------------------------------------------------------
FROM base

SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# For the notices in files that this build changes
ARG APP_SOURCE=https://github.com/tedsluis/ha-app-piaware

# The pinned sources, set before the first FROM; written to SOURCES.txt below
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
ARG TAR1090_COMMIT
ARG AIRCRAFT_DB_COMMIT
ARG GRAPHS1090_COMMIT

# hadolint ignore=DL3008
RUN \
    --mount=type=bind,from=packages,source=/out,target=/debs \
    apt-get update \
    && apt-get install -y --no-install-recommends \
        /debs/dump1090-fa_*.deb \
        /debs/piaware_*.deb \
    # procps: tar1090.sh and graphs1090 stop their helpers with pkill
    # collectd-core, rrdtool and a font: the graphs. The Python plugin of
    # collectd needs libpython, which collectd-core only suggests
    && apt-get install -y --no-install-recommends \
        collectd-core \
        fonts-dejavu-core \
        libpython3.13 \
        procps \
        rrdtool \
        rtl-sdr \
        socat \
    # piaware looks for init scripts to restart the decoder; there must be none
    && rm -f /etc/init.d/dump1090* /etc/init.d/piaware* /etc/init.d/skyaware978* \
    # A bitstream for the bladeRF, a radio this app does not support
    && rm -rf /usr/share/dump1090-fa/bladerf \
    # SkyAware asks for /status.json with an absolute path, which breaks behind ingress
    && [ "$(grep -c "ajax('/status.json'" /usr/share/skyaware/html/script.js)" = "2" ] \
    && sed -i "s|ajax('/status.json'|ajax('status.json'|" /usr/share/skyaware/html/script.js \
    # Home Assistant serves ingress pages with "Referrer-Policy: no-referrer";
    # OpenStreetMap refuses map tiles to pages that send no referrer
    && [ "$(grep -c '<meta charset="utf-8"/>' /usr/share/skyaware/html/index.html)" = "1" ] \
    && sed -i 's|<meta charset="utf-8"/>|&<meta name="referrer" content="strict-origin-when-cross-origin"/>|' \
        /usr/share/skyaware/html/index.html \
    # Both files are changed from what FlightAware published; they say so
    && printf '\n%s\n' "// Modified for the Home Assistant app ${APP_SOURCE} ($(date -u +%F)): status.json is requested with a relative address." \
        >> /usr/share/skyaware/html/script.js \
    && printf '\n%s\n' "<!-- Modified for the Home Assistant app ${APP_SOURCE} ($(date -u +%F)): a referrer policy was added. -->" \
        >> /usr/share/skyaware/html/index.html \
    && rm -rf /var/lib/apt/lists/* /var/log/apt /var/log/dpkg.log /var/cache/debconf/*-old

# tar1090: the page and the script that keeps the recent history
RUN \
    --mount=type=bind,from=sources,source=/src,target=/src \
    mkdir -p /usr/local/share/tar1090 \
    && cp -R /src/tar1090/html /src/tar1090/tar1090.sh /src/tar1090/LICENSE /src/tar1090/version \
        /usr/local/share/tar1090/ \
    && echo "${TAR1090_COMMIT}" > /usr/local/share/tar1090/commit \
    # the same referrer policy as for SkyAware, for the map tiles behind ingress
    && [ "$(grep -c '<meta charset="utf-8"/>' /usr/local/share/tar1090/html/index.html)" = "1" ] \
    && sed -i 's|<meta charset="utf-8"/>|&<meta name="referrer" content="strict-origin-when-cross-origin"/>|' \
        /usr/local/share/tar1090/html/index.html \
    # the page must not ask for anything by an absolute path, which breaks behind ingress
    && ! grep -En "(src|href)=\"/[A-Za-z0-9]" /usr/local/share/tar1090/html/index.html \
    && useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin tar1090 \
    # The aircraft database: compressed files in a folder named after the
    # commit of the export, so that a browser never mixes two versions
    && [ -s /src/aircraft-db/A.js ] && [ -s /src/aircraft-db/LICENSE ] \
    && cp -R /src/aircraft-db "/usr/local/share/tar1090/html/db-${AIRCRAFT_DB_COMMIT:0:8}" \
    # Where the database comes from, kept with the database itself
    && printf '%s\n' \
        "Aircraft database for the tar1090 map" \
        "" \
        "Contains information from the Mictronics aircraft database, which is made" \
        "available under the Open Data Commons Attribution License (ODC-By); the text of" \
        "that licence is the file LICENSE in this folder." \
        "  https://github.com/Mictronics/aircraft-database commit ${AIRCRAFT_DB_COMMIT}" \
        "  https://opendatacommons.org/licenses/by/1-0/" \
        "" \
        "Made from the files indexedDB_old.zip and indexedDB.zip of that commit by" \
        "build/aircraft-db.py of ${APP_SOURCE}: the same records in the" \
        "file layout that tar1090 reads. Nothing was added from any other source;" \
        "ranges.js and airport-coords.js are empty." \
        > "/usr/local/share/tar1090/html/db-${AIRCRAFT_DB_COMMIT:0:8}/SOURCE-AND-LICENCE.txt" \
    && [ "$(grep -c 'let databaseFolder = "db2";' /usr/local/share/tar1090/html/index.html)" = "1" ] \
    && sed -i "s|let databaseFolder = \"db2\";|let databaseFolder = \"db-${AIRCRAFT_DB_COMMIT:0:8}\";|" \
        /usr/local/share/tar1090/html/index.html \
    # The page is changed from what tar1090 published; it says so
    && printf '\n%s\n' "<!-- Modified for the Home Assistant app ${APP_SOURCE} ($(date -u +%F)): a referrer policy was added and the folder of the aircraft database was set. -->" \
        >> /usr/local/share/tar1090/html/index.html

# graphs1090: collectd stores the statistics of the receiving decoder and of the
# system, a script draws them. Its scripts expect fixed paths:
#   /usr/share/graphs1090       the scripts (a link; the files are in /usr/local)
#   /usr/share/graphs1090/html  the page, changed at start-up: a link to /tmp
#   /var/lib/collectd/rrd       the stored database: a link to /data/graphs1090
#   /run/collectd, /run/graphs1090   links to /tmp, made at start-up
RUN \
    --mount=type=bind,from=sources,source=/src,target=/src \
    mkdir -p /usr/local/share/graphs1090 /var/lib/collectd /etc/piaware-app \
    && for file in html dump1090.py system_stats.py dump1090.db graphs1090.sh boot.sh \
        service-graphs1090.sh readback.sh writeback.sh scatter.sh LICENSE version; do \
        cp -R "/src/graphs1090/${file}" /usr/local/share/graphs1090/ || exit 1; \
    done \
    && echo "${GRAPHS1090_COMMIT}" > /usr/local/share/graphs1090/commit \
    # its settings name the database on disk; here it is the one in memory
    && [ "$(grep -c '^DB=/var/lib/collectd/rrd$' /src/graphs1090/default)" = "1" ] \
    && sed 's|^DB=/var/lib/collectd/rrd$|DB=/run/collectd|' /src/graphs1090/default > /etc/default/graphs1090 \
    && ln -s /usr/local/share/graphs1090 /usr/share/graphs1090 \
    && mv /usr/local/share/graphs1090/html /usr/local/share/graphs1090/html.dist \
    && ln -s /tmp/graphs1090-html /usr/local/share/graphs1090/html \
    && mkdir /usr/local/share/graphs1090/data-symlink \
    && ln -s /tmp/dump1090-fa /usr/local/share/graphs1090/data-symlink/data \
    && rm -rf /var/lib/collectd/rrd \
    && ln -s /data/graphs1090 /var/lib/collectd/rrd \
    # the page must not ask for anything by an absolute path, which breaks behind ingress
    && ! grep -En "(src|href)=\"/[A-Za-z0-9]" /usr/local/share/graphs1090/html.dist/index.html \
    # collectd: log to the container log, keep the database in memory (written
    # to /data by the app), no Airspy
    # each of the five lines changed below must be there exactly once
    && for pattern in '^LoadPlugin syslog$' '^<Plugin syslog>$' 'DataDir "/var/lib/collectd/rrd"' \
        'URL_AIRSPY' '^Hostname "localhost"$'; do \
        [ "$(grep -c -E "${pattern}" /src/graphs1090/collectd.conf)" = "1" ] \
            || { echo "collectd.conf of graphs1090: '${pattern}' is not there exactly once"; exit 1; }; \
    done \
    && sed -e 's|^LoadPlugin syslog$|LoadPlugin logfile|' \
        -e 's|^<Plugin syslog>$|<Plugin logfile>\n    File STDOUT\n    Timestamp false|' \
        -e 's|DataDir "/var/lib/collectd/rrd"|DataDir "/run/collectd"|' \
        -e '/URL_AIRSPY/d' \
        -e 's|^Hostname "localhost"$|&\nPIDFile "/tmp/collectd/collectd.pid"|' \
        /src/graphs1090/collectd.conf > /etc/piaware-app/collectd.conf \
    # every plugin the configuration loads must find its libraries: collectd
    # does not start otherwise
    && sed -n -E 's/^<?LoadPlugin "?([a-z_]+)"?>?$/\1/p' /etc/piaware-app/collectd.conf > /tmp/plugins \
    && [ "$(wc -l < /tmp/plugins)" = "10" ] \
    && [ "$(grep -c -E '^<?LoadPlugin ' /etc/piaware-app/collectd.conf)" = "10" ] \
    && while read -r plugin; do \
        [ -f "/usr/lib/collectd/${plugin}.so" ] \
            || { echo "collectd plugin ${plugin} is not in the package"; exit 1; }; \
        if ldd "/usr/lib/collectd/${plugin}.so" | grep "not found"; then \
            echo "collectd plugin ${plugin} misses a library"; exit 1; \
        fi; \
    done < /tmp/plugins \
    # the other plugins of the package are not used, and a third of them
    # cannot load here for want of their libraries
    && for file in /usr/lib/collectd/*.so; do \
        grep -qx "$(basename "${file}" .so)" /tmp/plugins || rm -f "${file}"; \
    done \
    && [ "$(find /usr/lib/collectd -name '*.so' | wc -l)" = "10" ] \
    && rm -f /tmp/plugins \
    && useradd --system --no-create-home --home-dir /nonexistent --shell /usr/sbin/nologin graphs1090

# No program in the image gets the rights of its owner when another user runs
# it. Nothing here needs that: the services are started by root and change
# user themselves, each with no-new-privileges.
RUN find / -xdev -type f -perm /6000 -exec chmod a-s {} + \
    && [ -z "$(find / -xdev -type f -perm /6000)" ]

# Where the source of everything in this image is, by exact commit
RUN \
    mkdir -p /usr/share/doc/piaware-app \
    && printf '%s\n' \
        "Sources of the software in this image" \
        "" \
        "The app itself (its scripts, its configuration and the recipe of the image)" \
        "is under the MIT licence: the file LICENSE in this folder." \
        "" \
        "The recipe of the image is piaware/Dockerfile in ${APP_SOURCE}," \
        "at the tag of this version. It builds the following from source, each at" \
        "exactly this commit:" \
        "" \
        "piaware ${PIAWARE_VERSION} (BSD-2-Clause)" \
        "  https://github.com/flightaware/piaware commit ${PIAWARE_COMMIT}" \
        "  built with https://github.com/flightaware/piaware_builder commit ${PIAWARE_BUILDER_COMMIT}" \
        "dump1090-fa ${DUMP1090_VERSION} with SkyAware (GPL-2.0-or-later, parts BSD-3-Clause)" \
        "  https://github.com/flightaware/dump1090 commit ${DUMP1090_COMMIT}" \
        "faup978 of dump978 ${DUMP978_VERSION}, inside the piaware package (BSD-2-Clause)" \
        "  https://github.com/flightaware/dump978 commit ${DUMP978_COMMIT}" \
        "mlat-client ${MLAT_CLIENT_VERSION}, inside the piaware package (GPL-3.0-or-later)" \
        "  https://github.com/mutability/mlat-client commit ${MLAT_CLIENT_COMMIT}" \
        "tcllauncher ${TCLLAUNCHER_VERSION}, inside the piaware package (BSD-3-Clause)" \
        "  https://github.com/flightaware/tcllauncher commit ${TCLLAUNCHER_COMMIT}" \
        "tar1090 (GPL-2.0-or-later; bundled libraries under their own licences)" \
        "  https://github.com/wiedehopf/tar1090 commit ${TAR1090_COMMIT}" \
        "graphs1090 (MIT)" \
        "  https://github.com/wiedehopf/graphs1090 commit ${GRAPHS1090_COMMIT}" \
        "Aircraft database (ODC-By)" \
        "  https://github.com/Mictronics/aircraft-database commit ${AIRCRAFT_DB_COMMIT}" \
        "" \
        "Three files are changed by the build and say so in their last line:" \
        "/usr/share/skyaware/html/script.js, /usr/share/skyaware/html/index.html and" \
        "/usr/local/share/tar1090/html/index.html. The changes are the sed commands in" \
        "the Dockerfile." \
        "" \
        "Everything else is a Debian 13 (trixie) package or comes with the base image" \
        "(https://github.com/home-assistant/docker-base). The packages with their" \
        "versions are listed in the files packages-amd64.txt and packages-aarch64.txt" \
        "of the release of this version; the source of each is available with" \
        "'apt-get source <package>=<version>' and at https://snapshot.debian.org." \
        "The licence of each package is /usr/share/doc/<package>/copyright." \
        "" \
        "Should any of these addresses no longer give the source of a program under" \
        "the GPL in this image, open an issue at ${APP_SOURCE}/issues" \
        "and the maintainer will provide it. This offer holds for three years after" \
        "the release of this version." \
        > /usr/share/doc/piaware-app/SOURCES.txt

# Services, scripts and configuration
COPY rootfs /

# The app version, reported by /health
ARG BUILD_VERSION=dev
RUN echo "${BUILD_VERSION}" > /etc/piaware-app/version

# Unhealthy when the web server does not answer, or when the decoder runs but
# stops refreshing aircraft.json (see /usr/local/bin/healthcheck)
HEALTHCHECK --interval=30s --timeout=5s --start-period=60s --retries=2 \
    CMD ["/usr/local/bin/healthcheck"]

LABEL \
    org.opencontainers.image.title="Home Assistant App: PiAware" \
    org.opencontainers.image.description="Unofficial app: an ADS-B receiver (dump1090-fa) that feeds FlightAware, with the SkyAware and tar1090 maps and graphs1090." \
    org.opencontainers.image.source="https://github.com/tedsluis/ha-app-piaware" \
    org.opencontainers.image.licenses="MIT AND GPL-2.0-or-later AND GPL-2.0-only AND GPL-3.0-or-later AND LGPL-2.1-or-later AND BSD-2-Clause AND BSD-3-Clause AND Apache-2.0 AND ISC AND MPL-2.0 AND PSF-2.0 AND ODC-By-1.0 AND CC-BY-SA-3.0 AND CC-BY-3.0 AND Bitstream-Vera"
