#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands patch
[[ -d "${KERNEL_DIR}/private/devices/google/shusky" ]] || die "kernel tree not found; run scripts/sync-kernel.sh first"

apply_patch() {
    local patch_file="$1"
    if patch --dry-run --forward -d "${KERNEL_DIR}" -p1 < "${patch_file}" >/dev/null 2>&1; then
        patch --forward --batch -d "${KERNEL_DIR}" -p1 < "${patch_file}"
    elif patch --dry-run --reverse -d "${KERNEL_DIR}" -p1 < "${patch_file}" >/dev/null 2>&1; then
        printf 'Already applied: %s\n' "${patch_file}"
    else
        die "patch does not match the pinned kernel tree: ${patch_file}"
    fi
}

shusky_build="${KERNEL_DIR}/private/devices/google/shusky/BUILD.bazel"
shusky_camera_dtsi="${KERNEL_DIR}/private/devices/google/shusky/dts/zuma-shiba-camera.dtsi"
shusky_battery_dtsi="${KERNEL_DIR}/private/devices/google/shusky/dts/zuma-shusky-battery.dtsi"
zuma_udfps_dtsi="${KERNEL_DIR}/private/devices/google/zuma/dts/zuma-board-udfps.dtsi"
if grep -q 'name = "halium_defconfig"' "${shusky_build}"; then
    printf 'Already applied: %s\n' "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch"
else
    apply_patch "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch"
fi
apply_patch "${REPO_ROOT}/patches/kernel/0002-zuma-add-hci-vhci-module.patch"
if grep -q 'name = "halium_defconfig"' "${shusky_build}"; then
    printf 'Already applied: %s\n' "${REPO_ROOT}/patches/kernel/0003-shusky-export-halium-defconfig.patch"
else
    apply_patch "${REPO_ROOT}/patches/kernel/0003-shusky-export-halium-defconfig.patch"
fi
apply_patch "${REPO_ROOT}/patches/kernel/0004-shusky-add-halium-module-defconfig.patch"
apply_patch "${REPO_ROOT}/patches/kernel/0005-shusky-add-halium-symbol-list.patch"
apply_patch "${REPO_ROOT}/patches/kernel/0006-shusky-document-shared-lwis-i2c.patch"
apply_patch "${REPO_ROOT}/patches/kernel/0007-shusky-fix-interrupt-specifiers.patch"
install -m 0644 "${REPO_ROOT}/kernel/halium.config" "${KERNEL_DIR}/private/devices/google/shusky/halium.config"
install -m 0644 "${REPO_ROOT}/kernel/halium-modules.config" "${KERNEL_DIR}/private/devices/google/shusky/halium-modules.config"
install -m 0644 "${REPO_ROOT}/kernel/halium.symbols" "${KERNEL_DIR}/private/devices/google/shusky/halium.symbols"
grep -q 'name = "halium_defconfig"' "${shusky_build}"
grep -q 'name = "halium_symbols"' "${shusky_build}"
grep -q '^        "halium-modules.config",$' "${shusky_build}"
grep -q 'additional_kmi_symbol_lists = \["//build/kernel/kleaf:user_kmi_symbol_lists"\]' "${shusky_build}"
grep -q '"drivers/bluetooth/hci_vhci.ko"' "${KERNEL_DIR}/private/devices/google/zuma/constants.bzl"
grep -Fq '/* Shares hsi2c_1 address 0x24 with ois-djinn; keep node-name distinct. */' "${shusky_camera_dtsi}"
grep -Fq '/* Shares hsi2c_1 address 0x24 with eeprom-djinn; keep node-name distinct. */' "${shusky_camera_dtsi}"
grep -Fq 'interrupts = <5 IRQ_TYPE_NONE 0>,' "${shusky_battery_dtsi}"
grep -Fq '<6 IRQ_TYPE_NONE 0>;' "${shusky_battery_dtsi}"
grep -Fq '#interrupt-cells = <2>;' "${shusky_battery_dtsi}"
grep -Fq 'interrupts = <3 0 0>;' "${zuma_udfps_dtsi}"
grep -Fq 'fp-gpio-irq = <&gpa7 3 GPIO_ACTIVE_HIGH>;' "${zuma_udfps_dtsi}"
