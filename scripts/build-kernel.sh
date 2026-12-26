#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands java python3 patch
"${REPO_ROOT}/scripts/apply-kernel-patches.sh"
[[ -x "${KERNEL_DIR}/build_shusky.sh" ]] || die "build_shusky.sh not found; run scripts/sync-kernel.sh first"
cd "${KERNEL_DIR}" || die "cannot enter kernel tree: ${KERNEL_DIR}"
./build_shusky.sh \
  --config=use_source_tree_aosp \
  --config=no_download_gki_fips140 \
  --defconfig_fragment=//private/devices/google/shusky:halium_defconfig \
  --user_kmi_symbol_lists=//private/devices/google/shusky:halium_symbols \
  --notrim \
  --nokmi_symbol_list_strict_mode \
  --jobs="${BUILD_JOBS}" \
  --local_ram_resources=4096
for image in boot.img dtbo.img vendor_kernel_boot.img system_dlkm.img vendor_dlkm.img; do
    [[ -f "${KERNEL_DIR}/${KERNEL_DIST_DIR}/${image}" ]] || die "expected kernel artifact is missing: ${image}"
done
printf 'Kernel artifacts: %s\n' "${KERNEL_DIR}/${KERNEL_DIST_DIR}"
