#!/usr/bin/env bash
# Run all linters in containers. Usage: tests/lint.sh
set -euo pipefail

cd "$(dirname "$0")/.."

ENGINE="${CONTAINER_ENGINE:-podman}"
# Pinned to a digest; Renovate updates the tag together with its digest
HADOLINT_IMAGE="docker.io/hadolint/hadolint:v2.17.0-debian@sha256:60a367c4f6679361127a2ab02bf783bbcea8f08bc6abc244416824423861c92b"
SHELLCHECK_IMAGE="docker.io/koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149"
YAMLLINT_IMAGE="docker.io/cytopia/yamllint:1.26@sha256:1bf8270a671a2e5f2fea8ac2e80164d627e0c5fa083759862bbde80628f942b2"
ACTIONLINT_IMAGE="docker.io/rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667"
APP_LINTER_REPO="https://github.com/frenck/action-addon-linter.git"
# The same commit as in .github/workflows/lint.yaml; Renovate updates both
# renovate: datasource=github-tags depName=frenck/action-addon-linter
# shellcheck disable=SC2034  # read by Renovate, which updates the commit with it
APP_LINTER_VERSION="v2.21.3"
APP_LINTER_COMMIT="479f4f053b96ed00a83ce2c7d8f858e22475aa98"

failed=0
run() {
    local name="$1"
    shift
    echo "==> ${name}"
    if "$@"; then
        echo "    ok"
    else
        echo "    FAILED"
        failed=1
    fi
}

# Shell scripts: everything with a shell or bashio shebang
mapfile -t scripts < <(grep -rlE '^#!.*(bash|bashio|/sh)' piaware/rootfs tests | sort)

run hadolint "${ENGINE}" run --rm -v "${PWD}:/work:ro,z" -w /work \
    "${HADOLINT_IMAGE}" hadolint --config .hadolint.yaml piaware/Dockerfile

run shellcheck "${ENGINE}" run --rm -v "${PWD}:/work:ro,z" -w /work \
    "${SHELLCHECK_IMAGE}" --shell=bash "${scripts[@]}"

run yamllint "${ENGINE}" run --rm -v "${PWD}:/work:ro,z" -w /work \
    "${YAMLLINT_IMAGE}" -c .yamllint .

run actionlint "${ENGINE}" run --rm -v "${PWD}:/work:ro,z" -w /work \
    "${ACTIONLINT_IMAGE}" -color

run fixtures tests/fixtures.sh

# Every translation names the same options and ports, and describes every
# field of extra_sources, with the warning that belongs to web_port
# shellcheck disable=SC2329  # called through run
translations() {
    local file keys reference="" field block ok=0
    for file in piaware/translations/*.yaml; do
        keys="$(grep -E '^(  |    |      )?[A-Za-z0-9_/]+:( .*)?$' "${file}" | sed 's/:.*//' | grep -v -E '^ +(name|description)$')"
        if [[ -z "${reference}" ]]; then
            reference="${keys}"
        elif [[ "${keys}" != "${reference}" ]]; then
            echo "    ${file} does not have the same keys as the first translation"
            ok=1
        fi
        for field in host port mlat_port name web_port web_path; do
            block="$(sed -n '/^  extra_sources:/,/^[a-z]/p' "${file}")"
            if ! grep -qw "${field}" <<<"${block}"; then
                echo "    ${file}: extra_sources does not describe '${field}'"
                ok=1
            fi
        done
    done
    if ! grep -q "The pages$" piaware/translations/en.yaml \
        || ! grep -q "are those of this app; only data" piaware/translations/en.yaml \
        || ! grep -q "De pagina's zijn die van deze app; alleen gegevens" piaware/translations/nl.yaml; then
        echo "    a translation does not say that the tabs show pages of this app with data of the other receiver"
        ok=1
    fi
    return "${ok}"
}
run translations translations

# The page in the sidebar stays for administrators only (decisions D34 and D38). The app
# linter refuses the key with its default value, so it can only be absent.
# shellcheck disable=SC2329  # called through run
admin_panel() {
    if grep -q '^panel_admin:' piaware/config.yaml; then
        echo "    config.yaml sets panel_admin; it must be left out (default: administrators only)"
        return 1
    fi
}
run "panel for administrators" admin_panel

# The build only sees the folder piaware/, so the licence of the app is there a
# second time, for the image
# shellcheck disable=SC2329  # called through run
same_licence() {
    cmp -s LICENSE piaware/rootfs/usr/share/doc/piaware-app/LICENSE \
        || { echo "    LICENSE and piaware/rootfs/usr/share/doc/piaware-app/LICENSE differ"; return 1; }
}
run "licence of the app in the image" same_licence

# The app linter is named twice: here and in the Lint workflow
# shellcheck disable=SC2329  # called through run
same_app_linter() {
    grep -q "frenck/action-addon-linter@${APP_LINTER_COMMIT} # ${APP_LINTER_VERSION}\$" .github/workflows/lint.yaml \
        || { echo "    tests/lint.sh and lint.yaml name another commit or version of the app linter"; return 1; }
}
run "app linter pin" same_app_linter

if [[ -z "${LINT_SKIP_APP_LINTER:-}" ]]; then
    image="localhost/action-addon-linter:${APP_LINTER_COMMIT:0:12}"
    if ! "${ENGINE}" image exists "${image}" 2>/dev/null; then
        tmp="$(mktemp -d)"
        trap 'rm -rf "${tmp}"' EXIT
        git clone -q "${APP_LINTER_REPO}" "${tmp}/linter"
        git -C "${tmp}/linter" checkout -q "${APP_LINTER_COMMIT}"
        "${ENGINE}" build -q -t "${image}" "${tmp}/linter/src" >/dev/null
    fi
    run "app linter" "${ENGINE}" run --rm -v "${PWD}:/work:ro,z" -w /work \
        -e INPUT_PATH=./piaware -e INPUT_COMMUNITY=false "${image}"
fi

exit "${failed}"
