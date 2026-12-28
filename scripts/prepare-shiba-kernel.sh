#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands cp cmp find chmod grep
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
    vendor_dlkm.modules.load
)
for artifact in "${required_artifacts[@]}"; do
    [[ -s "${kernel_dist}/${artifact}" ]] || die "required kernel artifact is missing or empty: ${kernel_dist}/${artifact}"
done
grep -Fx 'kernel/drivers/bluetooth/hci_vhci.ko' "${kernel_dist}/vendor_dlkm.modules.load" >/dev/null ||
    die "kernel dist vendor_dlkm.modules.load does not include hci_vhci.ko"
while IFS= read -r -d '' staged; do
    relative="${staged#"${SHIBA_KERNEL_DIR}/"}"
    [[ -f "${kernel_dist}/${relative}" ]] && continue
    case "${relative}" in
        *.img|*.ko|*.dtb|*.dtbo|*.apk|*.so|*.so.*|*.bin|*.zip|*.gz|*.lz4|*.elf|*.map|*.o|*.a|Image|*/Image|Image.gz|*/Image.gz|Image.lz4|*/Image.lz4|vmlinux|*/vmlinux)
            die "unexpected binary outside the verified Kleaf dist: ${relative}"
            ;;
    esac
done < <(find "${SHIBA_KERNEL_DIR}" -type f -print0)
"${REPO_ROOT}/scripts/verify-kernel-artifacts.sh"
cp -a "${kernel_dist}/." "${SHIBA_KERNEL_DIR}/"
while IFS= read -r -d '' artifact; do
    relative="${artifact#"${kernel_dist}/"}"
    staged="${SHIBA_KERNEL_DIR}/${relative}"
    chmod a-x "${staged}"
    cmp "${artifact}" "${staged}"
done < <(find "${kernel_dist}" -type f -print0)
printf 'Staged verified kernel artifacts in %s\n' "${SHIBA_KERNEL_DIR}"
