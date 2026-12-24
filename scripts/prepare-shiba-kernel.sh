#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands cp cmp
[[ -f "${HALIUM_DIR}/build/envsetup.sh" ]] || die "Halium tree not found; run scripts/sync-halium.sh first"
[[ -d "${SHIBA_KERNEL_DIR}" ]] || die "pinned kernel module-list directory not found: ${SHIBA_KERNEL_DIR}; run scripts/sync-halium.sh first"
kernel_dist="${KERNEL_DIR}/${KERNEL_DIST_DIR}"
[[ -d "${kernel_dist}" ]] || die "kernel artifact directory not found: ${kernel_dist}; run scripts/build-kernel.sh first"
required_artifacts=(
    boot.img
    dtbo.img
    vendor_kernel_boot.img
    system_dlkm.img
    vendor_dlkm.img
    hci_vhci.ko
)
for artifact in "${required_artifacts[@]}"; do
    [[ -s "${kernel_dist}/${artifact}" ]] || die "required kernel artifact is missing or empty: ${kernel_dist}/${artifact}"
done
"${REPO_ROOT}/scripts/verify-kernel-artifacts.sh"
cp -a "${kernel_dist}/." "${SHIBA_KERNEL_DIR}/"
for artifact in "${required_artifacts[@]}"; do
    cmp "${kernel_dist}/${artifact}" "${SHIBA_KERNEL_DIR}/${artifact}"
done
printf 'Staged verified kernel artifacts in %s\n' "${SHIBA_KERNEL_DIR}"
