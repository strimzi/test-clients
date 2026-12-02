#!/usr/bin/env bash
set -euo pipefail

# Verifies that every reference to the Strimzi test-clients container image points at the version
# that is being released - and not at a floating tag such as `latest`.
#
# The examples are expected to point at RELEASE_VERSION, while the default image compiled into the
# builders is expected to point at DEFAULT_IMAGE_VERSION. The two differ for release candidates:
# the default image always points at the GA release, so that the JARs published for the release
# candidates and for the GA release are identical. When testing a release candidate, the builders
# can be pointed at the RC image using the STRIMZI_TEST_CLIENTS_DEFAULT_IMAGE environment variable.
#
# The Makefile owns both versions, this script only verifies the result. It is meant to run after
# `make release` and before any artifact leaves the runner, because a release published to Maven
# Central cannot be taken back.
#
# Usage: make check_release_version RELEASE_VERSION=0.16.0-rc1

IMAGE="quay.io/strimzi-test-clients/test-clients"
DEFAULT_IMAGE_FILE="builders/src/main/java/io/strimzi/testclients/configuration/Image.java"

RELEASE_VERSION="${RELEASE_VERSION:-}"
DEFAULT_IMAGE_VERSION="${DEFAULT_IMAGE_VERSION:-}"

cd "$(dirname "$0")/../.."

require_version() {
    local name="$1"
    local value="$2"

    if [ -z "${value}" ] || [ "${value}" = "latest" ]; then
        echo "[ERROR] ${name} has to be set to the version being released, got: '${value}'"
        exit 1
    fi
}

require_version "RELEASE_VERSION" "${RELEASE_VERSION}"
require_version "DEFAULT_IMAGE_VERSION" "${DEFAULT_IMAGE_VERSION}"

# Guards against the RC suffix stripping in the Makefile silently breaking.
if printf '%s' "${DEFAULT_IMAGE_VERSION}" | grep -qiE -- '-rc[0-9]+$'; then
    echo "[ERROR] DEFAULT_IMAGE_VERSION is '${DEFAULT_IMAGE_VERSION}', but the default image in the builders has to point at the GA release"
    exit 1
fi

FAILED=0

# Checks all image tags used in the given file. The last argument says how many references to the
# image the file has to contain - it guards against the Makefile targets silently stopping to match
# the file after it was renamed or refactored.
check_file() {
    local file="$1"
    local expected_version="$2"
    local minimum_references="$3"
    local expected_tag
    local references
    local count
    local tag

    if [ ! -f "${file}" ]; then
        echo "[ERROR] ${file} does not exist - this check has to be updated"
        FAILED=1
        return
    fi

    expected_tag="^$(printf '%s' "${expected_version}" | sed 's/\./\\./g')-kafka-[0-9.]+$"

    references=$(grep -oE "${IMAGE}:[A-Za-z0-9_.-]+" "${file}" | cut -d ':' -f 2 | sort -u || true)
    count=$(printf '%s\n' "${references}" | grep -c . || true)

    if [ "${count}" -lt "${minimum_references}" ]; then
        echo "[ERROR] ${file} contains ${count} reference(s) to ${IMAGE}, expected at least ${minimum_references}"
        echo "        The release targets in the Makefile most likely do not match this file anymore."
        FAILED=1
        return
    fi

    # shellcheck disable=SC2086 # the tags are known not to contain whitespace
    for tag in ${references}; do
        if printf '%s' "${tag}" | grep -qE "${expected_tag}"; then
            echo "[OK]    ${file} -> ${IMAGE}:${tag}"
        else
            echo "[ERROR] ${file} -> ${IMAGE}:${tag} does not point at ${expected_version}-kafka-<kafka-version>"
            FAILED=1
        fi
    done
}

# The default image in the builders is compiled into the published JAR, so it has to be there.
check_file "${DEFAULT_IMAGE_FILE}" "${DEFAULT_IMAGE_VERSION}" 1

# Not every example has to reference the image, so no minimum is required for them.
while IFS= read -r example; do
    check_file "${example}" "${RELEASE_VERSION}" 0
done < <(find ./examples -name '*.yaml' -type f | sort)

echo

if [ "${FAILED}" -ne 0 ]; then
    echo "[ERROR] Some image references do not point at the version being released."
    echo "        Run 'make release RELEASE_VERSION=${RELEASE_VERSION}' and check the release targets in the Makefile."
    exit 1
fi

echo "[OK] All image references point at the version being released."
