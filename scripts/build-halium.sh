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
breakfast halium_arm64
lunch "${HALIUM_LUNCH}"
mka -j"${BUILD_JOBS}" systemimage
if [[ "${SKIP_VENDOR:-0}" == "1" ]]; then
    printf 'Skipping vendor images because SKIP_VENDOR=1\n'
    exit 0
fi
[[ -d vendor/google/shiba ]] || die "vendor/google/shiba is required; supply authorized proprietary vendor files or set SKIP_VENDOR=1"
breakfast shiba
lunch "${VENDOR_LUNCH}"
mka -j"${BUILD_JOBS}" vendorimage systemextimage productimage
set -u
