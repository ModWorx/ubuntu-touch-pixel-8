#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

make_tree() {
    local root="$1"
    mkdir -p "${root}/kernel/private/devices/google/shusky" "${root}/kernel/private/devices/google/zuma"
    cp "${REPO_ROOT}/tests/fixtures/shusky-BUILD.bazel" "${root}/kernel/private/devices/google/shusky/BUILD.bazel"
    cp "${REPO_ROOT}/tests/fixtures/zuma-constants.bzl" "${root}/kernel/private/devices/google/zuma/constants.bzl"
}

check_final_tree() {
    local root="$1"
    local build_file="${root}/kernel/private/devices/google/shusky/BUILD.bazel"
    grep -q 'name = "halium_defconfig"' "${build_file}"
    grep -q 'visibility = \["//visibility:public"\]' "${build_file}"
    if grep -q '^        "halium.config",$' "${build_file}"; then
        printf 'halium.config must only be exported through halium_defconfig\n' >&2
        exit 1
    fi
    grep -q '"drivers/bluetooth/hci_vhci.ko"' "${root}/kernel/private/devices/google/zuma/constants.bzl"
}

make_tree "${TEST_ROOT}/fresh"
BUILD_ROOT="${TEST_ROOT}/fresh" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/fresh"
cp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/BUILD.bazel.before-rerun"
BUILD_ROOT="${TEST_ROOT}/fresh" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
cmp "${TEST_ROOT}/BUILD.bazel.before-rerun" "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel"

make_tree "${TEST_ROOT}/upgrade"
patch --batch -d "${TEST_ROOT}/upgrade/kernel" -p1 < "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch" >/dev/null
patch --batch -d "${TEST_ROOT}/upgrade/kernel" -p1 < "${REPO_ROOT}/patches/kernel/0002-zuma-add-hci-vhci-module.patch" >/dev/null
BUILD_ROOT="${TEST_ROOT}/upgrade" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/upgrade"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/upgrade/kernel/private/devices/google/shusky/BUILD.bazel"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/constants.bzl" "${TEST_ROOT}/upgrade/kernel/private/devices/google/zuma/constants.bzl"
printf 'Patch tests passed\n'
