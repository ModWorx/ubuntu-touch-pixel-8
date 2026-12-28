#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
repo="${TEST_ROOT}/repo"
build="${TEST_ROOT}/build"
device="${build}/halium/device/google/shusky"
mkdir -p "${repo}/scripts" "${repo}/patches/halium" "${device}"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/apply-halium-patches.sh" "${repo}/scripts/"
cp "${REPO_ROOT}/versions.env" "${repo}/"
cp "${REPO_ROOT}/patches/halium/0001-shusky-add-halium-shiba-product.patch" "${repo}/patches/halium/"
cp "${REPO_ROOT}/tests/fixtures/shusky-AndroidProducts.mk" "${device}/AndroidProducts.mk"

run_apply() {
    BUILD_ROOT="$1" "${repo}/scripts/apply-halium-patches.sh"
}
snapshot() {
    find "$1" -type f -exec stat -c '%a %n' {} + | sort
    find "$1" -type f -exec sha256sum {} + | sort
}

run_apply "${build}" >/dev/null
product="${device}/lineage_halium_shiba.mk"
grep -Fq "\$(LOCAL_DIR)/lineage_halium_shiba.mk" "${device}/AndroidProducts.mk"
validate_product() {
    python3 - "$1" <<'PY'
from pathlib import Path
import sys

text = Path(sys.argv[1]).read_text()
required = [
    '$(call inherit-product, vendor/halium/config/halium.mk)',
    'DEVICE_CODENAME := shiba',
    'DEVICE_PATH := device/google/shusky',
    'VENDOR_PATH := vendor/google/shiba',
    '$(call inherit-product, $(DEVICE_PATH)/device-$(DEVICE_CODENAME).mk)',
    '$(call inherit-product, $(VENDOR_PATH)/$(DEVICE_CODENAME)-vendor.mk)',
    'PRODUCT_NAME := lineage_halium_$(DEVICE_CODENAME)',
    'PRODUCT_DEVICE := $(DEVICE_CODENAME)',
    'PRODUCT_BRAND := google',
    'PRODUCT_MODEL := Pixel 8',
]
for line in required:
    if line not in text:
        raise SystemExit(f'missing product definition line: {line}')
for forbidden in ('common_full_phone.mk', 'aosp_shiba.mk', 'TARGET_KERNEL_DIR', 'TARGET_NO_KERNEL', 'TARGET_KERNEL_PLATFORM_SOURCE'):
    if forbidden in text:
        raise SystemExit(f'unexpected product inheritance or kernel override: {forbidden}')
for deferred in ('miniafservice', 'libaudioflingerglue', 'libhybris'):
    if deferred in text:
        raise SystemExit(f'deferred package requires new Halium 16 evidence: {deferred}')
halium = text.index('vendor/halium/config/halium.mk')
device = text.index('device-$(DEVICE_CODENAME).mk')
vendor = text.index('$(VENDOR_PATH)/$(DEVICE_CODENAME)-vendor.mk')
if not halium < device < vendor:
    raise SystemExit('product inheritance order is incorrect')
PY
}

validate_product "${product}"
patch --dry-run --batch --reverse -d "${device}" -p1 <"${repo}/patches/halium/0001-shusky-add-halium-shiba-product.patch" >/dev/null

cp "${product}" "${TEST_ROOT}/deferred-product.mk"
printf '\nPRODUCT_PACKAGES += miniafservice\n' >>"${TEST_ROOT}/deferred-product.mk"
if validate_product "${TEST_ROOT}/deferred-product.mk" >"${TEST_ROOT}/deferred.log" 2>&1; then
    printf 'deferred miniafservice package was accepted\n' >&2
    exit 1
fi
grep -F 'deferred package requires new Halium 16 evidence: miniafservice' "${TEST_ROOT}/deferred.log" >/dev/null

snapshot "${device}" >"${TEST_ROOT}/before-rerun"
run_apply "${build}" >"${TEST_ROOT}/rerun.log"
grep -F 'Already applied:' "${TEST_ROOT}/rerun.log" >/dev/null
snapshot "${device}" >"${TEST_ROOT}/after-rerun"
cmp "${TEST_ROOT}/before-rerun" "${TEST_ROOT}/after-rerun"

partial_build="${TEST_ROOT}/partial-build"
partial_device="${partial_build}/halium/device/google/shusky"
mkdir -p "${partial_device}"
cp "${REPO_ROOT}/tests/fixtures/shusky-AndroidProducts.mk" "${partial_device}/AndroidProducts.mk"
printf '    %s\n' "\$(LOCAL_DIR)/lineage_halium_shiba.mk" >>"${partial_device}/AndroidProducts.mk"
snapshot "${partial_device}" >"${TEST_ROOT}/before-partial"
if run_apply "${partial_build}" >"${TEST_ROOT}/partial.log" 2>&1; then
    printf 'partial patch state was accepted\n' >&2
    exit 1
fi
snapshot "${partial_device}" >"${TEST_ROOT}/after-partial"
cmp "${TEST_ROOT}/before-partial" "${TEST_ROOT}/after-partial"
grep -F 'does not match the pinned shusky device tree' "${TEST_ROOT}/partial.log" >/dev/null
printf 'Halium patch tests passed\n'
