#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
repo="${TEST_ROOT}/repo"
build="${TEST_ROOT}/build"
dist="${build}/kernel/out/shusky/dist"
target="${build}/halium/device/google/shusky-kernels/6.1"
mkdir -p "${repo}/scripts" "${build}/halium/build" "${target}" "${dist}/nested"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/prepare-shiba-kernel.sh" "${repo}/scripts/"
cp "${REPO_ROOT}/versions.env" "${repo}/"
touch "${build}/halium/build/envsetup.sh"

cat >"${repo}/scripts/verify-kernel-artifacts.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'called\n' >>"${VERIFY_LOG}"
exit "${VERIFY_RESULT:-0}"
EOF
chmod +x "${repo}/scripts/verify-kernel-artifacts.sh"

required_artifacts=(
    boot.img
    dtbo.img
    vendor_kernel_boot.img
    system_dlkm.img
    vendor_dlkm.img
    hci_vhci.ko
    vendor_dlkm.modules.load
)
for artifact in "${required_artifacts[@]}" Image; do
    printf '%s\n' "${artifact}" >"${dist}/${artifact}"
done
printf 'nested module\n' >"${dist}/nested/other.ko"
printf 'generated module list\n' >"${dist}/system_dlkm.modules.load"
printf 'kernel/drivers/bluetooth/hci_vhci.ko\n' >"${dist}/vendor_dlkm.modules.load"
find "${dist}" -type f -exec chmod 755 {} +
printf 'preserve this file\n' >"${target}/keep.txt"
printf 'pinned module list\n' >"${target}/system_dlkm.modules.load"
printf 'pinned vendor list\n' >"${target}/vendor_dlkm.modules.load"
chmod 755 "${target}/keep.txt"

export VERIFY_LOG="${TEST_ROOT}/verify.log"
run_prepare() {
    BUILD_ROOT="${build}" VERIFY_RESULT="$1" "${repo}/scripts/prepare-shiba-kernel.sh"
}
snapshot() {
    find "${target}" -type f -exec stat -c '%a %n' {} + | sort
    find "${target}" -type f -exec sha256sum {} + | sort
}

run_prepare 0 >/dev/null
for artifact in "${required_artifacts[@]}" Image system_dlkm.modules.load nested/other.ko; do
    cmp "${dist}/${artifact}" "${target}/${artifact}"
done
[[ ! -x "${target}/boot.img" && ! -x "${target}/vendor_dlkm.modules.load" && -x "${target}/keep.txt" ]] || {
    printf 'staging did not normalize copied modes or preserve unrelated modes\n' >&2
    exit 1
}
grep -Fx 'preserve this file' "${target}/keep.txt" >/dev/null
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "1" ]]

snapshot >"${TEST_ROOT}/before-rerun"
run_prepare 0 >/dev/null
snapshot >"${TEST_ROOT}/after-rerun"
cmp "${TEST_ROOT}/before-rerun" "${TEST_ROOT}/after-rerun"
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "2" ]]

for artifact in init_boot.img fips140.ko; do
    printf 'unexpected stock artifact\n' >"${target}/${artifact}"
    snapshot >"${TEST_ROOT}/before-unexpected-${artifact}"
    verify_calls="$(grep -c '^called$' "${VERIFY_LOG}")"
    if run_prepare 0 >"${TEST_ROOT}/unexpected-${artifact}.log" 2>&1; then
        printf 'staging succeeded with unexpected binary %s\n' "${artifact}" >&2
        exit 1
    fi
    snapshot >"${TEST_ROOT}/after-unexpected-${artifact}"
    cmp "${TEST_ROOT}/before-unexpected-${artifact}" "${TEST_ROOT}/after-unexpected-${artifact}"
    [[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "${verify_calls}" ]]
    grep -F 'outside the verified Kleaf dist' "${TEST_ROOT}/unexpected-${artifact}.log" >/dev/null
    rm "${target}/${artifact}"
done

printf 'changed after staging\n' >"${dist}/boot.img"
snapshot >"${TEST_ROOT}/before-verifier-failure"
if run_prepare 1 >"${TEST_ROOT}/verifier-failure.log" 2>&1; then
    printf 'staging succeeded despite verifier failure\n' >&2
    exit 1
fi
snapshot >"${TEST_ROOT}/after-verifier-failure"
cmp "${TEST_ROOT}/before-verifier-failure" "${TEST_ROOT}/after-verifier-failure"

rm "${dist}/dtbo.img"
snapshot >"${TEST_ROOT}/before-missing-artifact"
verify_calls="$(grep -c '^called$' "${VERIFY_LOG}")"
if run_prepare 0 >"${TEST_ROOT}/missing-artifact.log" 2>&1; then
    printf 'staging succeeded with a missing artifact\n' >&2
    exit 1
fi
snapshot >"${TEST_ROOT}/after-missing-artifact"
cmp "${TEST_ROOT}/before-missing-artifact" "${TEST_ROOT}/after-missing-artifact"
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "${verify_calls}" ]]

cp "${target}/dtbo.img" "${dist}/dtbo.img"
printf 'kernel/drivers/bluetooth/other.ko\n' >"${dist}/vendor_dlkm.modules.load"
snapshot >"${TEST_ROOT}/before-invalid-module-list"
verify_calls="$(grep -c '^called$' "${VERIFY_LOG}")"
if run_prepare 0 >"${TEST_ROOT}/invalid-module-list.log" 2>&1; then
    printf 'staging succeeded without the hci_vhci load entry\n' >&2
    exit 1
fi
snapshot >"${TEST_ROOT}/after-invalid-module-list"
cmp "${TEST_ROOT}/before-invalid-module-list" "${TEST_ROOT}/after-invalid-module-list"
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "${verify_calls}" ]]
grep -F 'does not include hci_vhci.ko' "${TEST_ROOT}/invalid-module-list.log" >/dev/null
printf 'Prepare script tests passed\n'
