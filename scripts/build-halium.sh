#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands java python3 patch
[[ -f "${HALIUM_DIR}/build/envsetup.sh" ]] || die "Halium tree not found; run scripts/sync-halium.sh first"
cd "${HALIUM_DIR}" || die "cannot enter Halium tree: ${HALIUM_DIR}"
if [[ ! -f "${BUILD_ROOT}/halium-patches.applied" ]]; then
    bash hybris-patches/apply-patches.sh
    touch "${BUILD_ROOT}/halium-patches.applied"
fi
set +u
source build/envsetup.sh
export SKIP_KERNEL_BUILD=1
export SKIP_KERNEL_SYNC=1
breakfast halium_arm64 userdebug
mka -j"${BUILD_JOBS}" systemimage
if [[ "${SKIP_VENDOR:-0}" == "1" ]]; then
    printf 'Skipping vendor images because SKIP_VENDOR=1\n'
    exit 0
fi
[[ -d vendor/google/shiba ]] || die "vendor/google/shiba is required; supply authorized proprietary vendor files or set SKIP_VENDOR=1"
[[ -f vendor/google/shiba/shiba-vendor.mk ]] || die "vendor/google/shiba/shiba-vendor.mk is missing from the authorized vendor tree"
[[ -f vendor/google/shiba/BoardConfigVendor.mk ]] || die "vendor/google/shiba/BoardConfigVendor.mk is missing from the authorized vendor tree"
[[ -f vendor/lineage/vars/aosp_target_release ]] || die "vendor/lineage/vars/aosp_target_release is missing; rerun scripts/sync-halium.sh"
if [[ ! -f "${BUILD_ROOT}/halium-device-patches.applied" ]]; then
    "${REPO_ROOT}/scripts/apply-halium-patches.sh"
    touch "${BUILD_ROOT}/halium-device-patches.applied"
fi
"${REPO_ROOT}/scripts/prepare-shiba-kernel.sh"
aosp_target_release=""
source vendor/lineage/vars/aosp_target_release
[[ -n "${aosp_target_release}" ]] || die "aosp_target_release is empty"
lunch "${SHIBA_HALIUM_PRODUCT}" "${aosp_target_release}" userdebug
mka -j"${BUILD_JOBS}" vendorimage systemextimage productimage
set -u
