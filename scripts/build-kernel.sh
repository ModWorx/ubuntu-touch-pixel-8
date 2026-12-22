#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands java python3 patch
"${REPO_ROOT}/scripts/apply-kernel-patches.sh"
[[ -x "${KERNEL_DIR}/build_shusky.sh" ]] || die "build_shusky.sh not found; run scripts/sync-kernel.sh first"
cd "${KERNEL_DIR}" || die "cannot enter kernel tree: ${KERNEL_DIR}"
./build_shusky.sh \
  --kernel_package=@//aosp \
  --use_prebuilt_gki=false \
  --use_signed_prebuilts=false \
  --download_prebuilt_gki_fips140=false \
  --jobs="${BUILD_JOBS}" \
  --local_ram_resources=4096
for image in boot.img dtbo.img vendor_kernel_boot.img system_dlkm.img vendor_dlkm.img; do
    [[ -f "${KERNEL_DIR}/${KERNEL_DIST_DIR}/${image}" ]] || die "expected kernel artifact is missing: ${image}"
done
printf 'Kernel artifacts: %s\n' "${KERNEL_DIR}/${KERNEL_DIST_DIR}"
