#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${REPO_ROOT}/versions.env"
export PATH="${HOME}/bin:${PATH}"
BUILD_ROOT="$(realpath -m "${BUILD_ROOT:-${REPO_ROOT}/workdir}")"
KERNEL_DIR="${BUILD_ROOT}/kernel"
HALIUM_DIR="${BUILD_ROOT}/halium"
SHIBA_KERNEL_DIR="${HALIUM_DIR}/${SHIBA_KERNEL_PATH}"
UBPORTS_TOOLS_DIR="${BUILD_ROOT}/${UBPORTS_ADAPTATION_TOOLS_ROOT}"
export BUILD_ROOT KERNEL_DIR HALIUM_DIR SHIBA_KERNEL_DIR UBPORTS_TOOLS_DIR

die() {
    printf 'error: %s\n' "$*" >&2
    exit 1
}

need_commands() {
    local command_name
    for command_name in "$@"; do
        command -v "${command_name}" >/dev/null 2>&1 || die "required command not found: ${command_name}"
    done
}

verify_manifest_revision() {
    local tree="$1"
    local expected="$2"
    local actual
    actual="$(git -C "${tree}/.repo/manifests" rev-parse HEAD)"
    [[ "${actual}" == "${expected}" ]] || die "manifest revision ${actual} does not match pinned revision ${expected}; update the pin deliberately"
}
