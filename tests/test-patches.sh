#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

make_tree() {
    local root="$1"
    mkdir -p "${root}/kernel/private/devices/google/shusky/dts" "${root}/kernel/private/devices/google/zuma/dts"
    cp "${REPO_ROOT}/tests/fixtures/shusky-BUILD.bazel" "${root}/kernel/private/devices/google/shusky/BUILD.bazel"
    cp "${REPO_ROOT}/tests/fixtures/zuma-constants.bzl" "${root}/kernel/private/devices/google/zuma/constants.bzl"
    cp "${REPO_ROOT}/tests/fixtures/zuma-shiba-camera.dtsi" "${root}/kernel/private/devices/google/shusky/dts/zuma-shiba-camera.dtsi"
    cp "${REPO_ROOT}/tests/fixtures/zuma-shusky-battery.dtsi" "${root}/kernel/private/devices/google/shusky/dts/zuma-shusky-battery.dtsi"
    cp "${REPO_ROOT}/tests/fixtures/zuma-board-udfps.dtsi" "${root}/kernel/private/devices/google/zuma/dts/zuma-board-udfps.dtsi"
}

check_final_tree() {
    local root="$1"
    local build_file="${root}/kernel/private/devices/google/shusky/BUILD.bazel"
    local camera_dtsi="${root}/kernel/private/devices/google/shusky/dts/zuma-shiba-camera.dtsi"
    local battery_dtsi="${root}/kernel/private/devices/google/shusky/dts/zuma-shusky-battery.dtsi"
    local udfps_dtsi="${root}/kernel/private/devices/google/zuma/dts/zuma-board-udfps.dtsi"
    grep -q 'name = "halium_defconfig"' "${build_file}"
    grep -q 'name = "halium_symbols"' "${build_file}"
    grep -q 'visibility = \["//visibility:public"\]' "${build_file}"
    grep -q '^        "halium-modules.config",$' "${build_file}"
    grep -q 'additional_kmi_symbol_lists = \["//build/kernel/kleaf:user_kmi_symbol_lists"\]' "${build_file}"
    if grep -q '^        "halium.config",$' "${build_file}"; then
        printf 'halium.config must only be exported through halium_defconfig\n' >&2
        exit 1
    fi
    cmp "${REPO_ROOT}/kernel/halium.config" "${root}/kernel/private/devices/google/shusky/halium.config"
    cmp "${REPO_ROOT}/kernel/halium-modules.config" "${root}/kernel/private/devices/google/shusky/halium-modules.config"
    cmp "${REPO_ROOT}/kernel/halium.symbols" "${root}/kernel/private/devices/google/shusky/halium.symbols"
    grep -q '"drivers/bluetooth/hci_vhci.ko"' "${root}/kernel/private/devices/google/zuma/constants.bzl"
    [[ "$(grep -Fc 'Shares hsi2c_1 address 0x24 with ois-djinn; keep node-name distinct.' "${camera_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc 'Shares hsi2c_1 address 0x24 with eeprom-djinn; keep node-name distinct.' "${camera_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc 'interrupts = <5 IRQ_TYPE_NONE 0>,' "${battery_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc '<6 IRQ_TYPE_NONE 0>;' "${battery_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc 'interrupts = <3 0 0>;' "${udfps_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc '#interrupt-cells = <2>;' "${battery_dtsi}" || true)" == 1 ]]
    [[ "$(grep -Fc 'fp-gpio-irq = <&gpa7 3 GPIO_ACTIVE_HIGH>;' "${udfps_dtsi}" || true)" == 1 ]]
    ! grep -Fq 'interrupts = <3 0>;' "${udfps_dtsi}"
}

make_tree "${TEST_ROOT}/fresh"
BUILD_ROOT="${TEST_ROOT}/fresh" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/fresh"
cp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/BUILD.bazel.before-rerun"
cp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/dts/zuma-shiba-camera.dtsi" "${TEST_ROOT}/zuma-shiba-camera.dtsi.before-rerun"
cp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/dts/zuma-shusky-battery.dtsi" "${TEST_ROOT}/zuma-shusky-battery.dtsi.before-rerun"
cp "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/dts/zuma-board-udfps.dtsi" "${TEST_ROOT}/zuma-board-udfps.dtsi.before-rerun"
BUILD_ROOT="${TEST_ROOT}/fresh" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
cmp "${TEST_ROOT}/BUILD.bazel.before-rerun" "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel"
cmp "${TEST_ROOT}/zuma-shiba-camera.dtsi.before-rerun" "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/dts/zuma-shiba-camera.dtsi"
cmp "${TEST_ROOT}/zuma-shusky-battery.dtsi.before-rerun" "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/dts/zuma-shusky-battery.dtsi"
cmp "${TEST_ROOT}/zuma-board-udfps.dtsi.before-rerun" "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/dts/zuma-board-udfps.dtsi"
check_final_tree "${TEST_ROOT}/fresh"

make_tree "${TEST_ROOT}/upgrade"
patch --batch -d "${TEST_ROOT}/upgrade/kernel" -p1 < "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch" >/dev/null
patch --batch -d "${TEST_ROOT}/upgrade/kernel" -p1 < "${REPO_ROOT}/patches/kernel/0002-zuma-add-hci-vhci-module.patch" >/dev/null
BUILD_ROOT="${TEST_ROOT}/upgrade" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/upgrade"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/upgrade/kernel/private/devices/google/shusky/BUILD.bazel"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/constants.bzl" "${TEST_ROOT}/upgrade/kernel/private/devices/google/zuma/constants.bzl"

make_tree "${TEST_ROOT}/upgrade-v3"
for patch_file in \
    0001-shusky-add-halium-defconfig.patch \
    0002-zuma-add-hci-vhci-module.patch \
    0003-shusky-export-halium-defconfig.patch; do
    patch --batch -d "${TEST_ROOT}/upgrade-v3/kernel" -p1 < "${REPO_ROOT}/patches/kernel/${patch_file}" >/dev/null
done
BUILD_ROOT="${TEST_ROOT}/upgrade-v3" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/upgrade-v3"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/upgrade-v3/kernel/private/devices/google/shusky/BUILD.bazel"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/constants.bzl" "${TEST_ROOT}/upgrade-v3/kernel/private/devices/google/zuma/constants.bzl"

make_tree "${TEST_ROOT}/upgrade-v4"
for patch_file in \
    0001-shusky-add-halium-defconfig.patch \
    0002-zuma-add-hci-vhci-module.patch \
    0003-shusky-export-halium-defconfig.patch \
    0004-shusky-add-halium-module-defconfig.patch; do
    patch --batch -d "${TEST_ROOT}/upgrade-v4/kernel" -p1 < "${REPO_ROOT}/patches/kernel/${patch_file}" >/dev/null
done
BUILD_ROOT="${TEST_ROOT}/upgrade-v4" "${REPO_ROOT}/scripts/apply-kernel-patches.sh" >/dev/null
check_final_tree "${TEST_ROOT}/upgrade-v4"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/shusky/BUILD.bazel" "${TEST_ROOT}/upgrade-v4/kernel/private/devices/google/shusky/BUILD.bazel"
cmp "${TEST_ROOT}/fresh/kernel/private/devices/google/zuma/constants.bzl" "${TEST_ROOT}/upgrade-v4/kernel/private/devices/google/zuma/constants.bzl"
printf 'Patch tests passed\n'
