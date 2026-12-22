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

apply_patch "${REPO_ROOT}/patches/kernel/0001-shusky-add-halium-defconfig.patch"
apply_patch "${REPO_ROOT}/patches/kernel/0002-zuma-add-hci-vhci-module.patch"
install -m 0644 "${REPO_ROOT}/kernel/halium.config" "${KERNEL_DIR}/private/devices/google/shusky/halium.config"
grep -q '"halium.config"' "${KERNEL_DIR}/private/devices/google/shusky/BUILD.bazel"
grep -q '"drivers/bluetooth/hci_vhci.ko"' "${KERNEL_DIR}/private/devices/google/zuma/constants.bzl"
