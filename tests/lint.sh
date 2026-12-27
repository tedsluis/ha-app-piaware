#!/usr/bin/env bash
# Run all linters in containers. Usage: tests/lint.sh
set -euo pipefail

cd "$(dirname "$0")/.."

ENGINE="${CONTAINER_ENGINE:-podman}"
HADOLINT_IMAGE="docker.io/hadolint/hadolint:v2.17.0-debian"
SHELLCHECK_IMAGE="docker.io/koalaman/shellcheck:v0.12.0"
YAMLLINT_IMAGE="docker.io/cytopia/yamllint:1.26"
ACTIONLINT_IMAGE="docker.io/rhysd/actionlint:1.7.12"
APP_LINTER_REPO="https://github.com/frenck/action-addon-linter.git"
APP_LINTER_COMMIT="479f4f053b96ed00a83ce2c7d8f858e22475aa98" # v2.21.3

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
        keys="$(grep -E '^(  |    )?[A-Za-z0-9_/]+:( .*)?$' "${file}" | sed 's/:.*//' | grep -v -E '^ +(name|description)$')"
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
    if ! grep -q "you manage yourself" piaware/translations/en.yaml \
        || ! grep -q "die je zelf beheert" piaware/translations/nl.yaml; then
        echo "    a translation lacks the warning about the pages of other receivers"
        ok=1
    fi
    return "${ok}"
}
run translations translations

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
