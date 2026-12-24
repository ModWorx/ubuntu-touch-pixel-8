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
)
for artifact in "${required_artifacts[@]}" Image; do
    printf '%s\n' "${artifact}" >"${dist}/${artifact}"
done
printf 'nested module\n' >"${dist}/nested/other.ko"
printf 'generated module list\n' >"${dist}/system_dlkm.modules.load"
printf 'preserve this file\n' >"${target}/keep.txt"
printf 'pinned module list\n' >"${target}/system_dlkm.modules.load"

export VERIFY_LOG="${TEST_ROOT}/verify.log"
run_prepare() {
    BUILD_ROOT="${build}" VERIFY_RESULT="$1" "${repo}/scripts/prepare-shiba-kernel.sh"
}
snapshot() {
    find "${target}" -type f -exec sha256sum {} + | sort
}

run_prepare 0 >/dev/null
for artifact in "${required_artifacts[@]}" Image system_dlkm.modules.load nested/other.ko; do
    cmp "${dist}/${artifact}" "${target}/${artifact}"
done
grep -Fx 'preserve this file' "${target}/keep.txt" >/dev/null
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "1" ]]

snapshot >"${TEST_ROOT}/before-rerun"
run_prepare 0 >/dev/null
snapshot >"${TEST_ROOT}/after-rerun"
cmp "${TEST_ROOT}/before-rerun" "${TEST_ROOT}/after-rerun"
[[ "$(grep -c '^called$' "${VERIFY_LOG}")" == "2" ]]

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
printf 'Prepare script tests passed\n'
