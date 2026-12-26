#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands patch grep
device_tree="${HALIUM_DIR}/device/google/shusky"
[[ -d "${device_tree}" ]] || die "shusky device tree not found; run scripts/sync-halium.sh first"
patch_file="${REPO_ROOT}/patches/halium/0001-shusky-add-halium-shiba-product.patch"
if patch --dry-run --forward -d "${device_tree}" -p1 < "${patch_file}" >/dev/null 2>&1; then
    patch --forward --batch -d "${device_tree}" -p1 < "${patch_file}"
elif patch --dry-run --reverse -d "${device_tree}" -p1 < "${patch_file}" >/dev/null 2>&1; then
    printf 'Already applied: %s\n' "${patch_file}"
else
    die "patch does not match the pinned shusky device tree: ${patch_file}"
fi
grep -Fq "\$(LOCAL_DIR)/lineage_halium_shiba.mk" "${device_tree}/AndroidProducts.mk"
[[ -f "${device_tree}/lineage_halium_shiba.mk" ]]
