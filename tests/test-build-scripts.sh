#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
mkdir -p "${TEST_ROOT}/repo/scripts" "${TEST_ROOT}/build/halium/build" "${TEST_ROOT}/build/halium/vendor/google/shiba" "${TEST_ROOT}/bin"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/build-halium.sh" "${TEST_ROOT}/repo/scripts/"
cp "${REPO_ROOT}/versions.env" "${TEST_ROOT}/repo/"
touch "${TEST_ROOT}/build/halium-patches.applied"
cat >"${TEST_ROOT}/repo/scripts/prepare-shiba-kernel.sh" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf 'prepare-shiba-kernel\n' >>"${BUILD_LOG}"
EOF
chmod +x "${TEST_ROOT}/repo/scripts/prepare-shiba-kernel.sh"

for command_name in java python3 patch; do
    cat >"${TEST_ROOT}/bin/${command_name}" <<'EOF'
#!/usr/bin/env bash
exit 0
EOF
    chmod +x "${TEST_ROOT}/bin/${command_name}"
done

cat >"${TEST_ROOT}/build/halium/build/envsetup.sh" <<'EOF'
breakfast() {
    local target="$1"
    local variant="${2:-userdebug}"
    printf 'breakfast %s %s\n' "${target}" "${variant}" >>"${BUILD_LOG}"
    printf 'kernel-skip %s %s %s\n' "${target}" "${SKIP_KERNEL_BUILD:-unset}" "${SKIP_KERNEL_SYNC:-unset}" >>"${BUILD_LOG}"
    if [[ "${target}" == "shiba" && ( "${SKIP_KERNEL_BUILD:-}" != "1" || "${SKIP_KERNEL_SYNC:-}" != "1" ) ]]; then
        printf 'shiba breakfast attempted an automatic kernel sync or build\n' >&2
        return 1
    fi
    lunch "lineage_${target}-bp4a-${variant}"
}

lunch() {
    printf 'lunch' >>"${BUILD_LOG}"
    printf ' %s' "$@" >>"${BUILD_LOG}"
    printf '\n' >>"${BUILD_LOG}"
    if [[ $# -eq 1 && "$1" == *-* ]]; then
        IFS="-" read -r product release variant <<<"$1"
        if [[ -z "${product}" || -z "${release}" || -z "${variant}" ]]; then
            printf 'Invalid lunch combo: %s\n' "$1" >&2
            return 1
        fi
    fi
}

mka() {
    printf 'mka' >>"${BUILD_LOG}"
    printf ' %s' "$@" >>"${BUILD_LOG}"
    printf '\n' >>"${BUILD_LOG}"
}
EOF

export BUILD_LOG="${TEST_ROOT}/build.log"
run_build() {
    BUILD_ROOT="${TEST_ROOT}/build" BUILD_JOBS=2 SKIP_VENDOR="$1" PATH="${TEST_ROOT}/bin:${PATH}" \
        "${TEST_ROOT}/repo/scripts/build-halium.sh"
}

: >"${BUILD_LOG}"
run_build 1
grep -Fx 'breakfast halium_arm64 userdebug' "${BUILD_LOG}" >/dev/null
grep -Fx 'lunch lineage_halium_arm64-bp4a-userdebug' "${BUILD_LOG}" >/dev/null
grep -Fx 'mka -j2 systemimage' "${BUILD_LOG}" >/dev/null
grep -Fx 'kernel-skip halium_arm64 1 1' "${BUILD_LOG}" >/dev/null
if grep -F 'prepare-shiba-kernel' "${BUILD_LOG}" >/dev/null; then
    printf 'generic build unexpectedly staged Pixel kernel artifacts\n' >&2
    exit 1
fi
if grep -F 'lineage_halium_arm64-userdebug' "${BUILD_LOG}" >/dev/null; then
    printf 'generic build retained the obsolete lunch combo\n' >&2
    exit 1
fi

: >"${BUILD_LOG}"
run_build 0
grep -Fx 'breakfast shiba userdebug' "${BUILD_LOG}" >/dev/null
grep -Fx 'lunch lineage_shiba-bp4a-userdebug' "${BUILD_LOG}" >/dev/null
grep -Fx 'mka -j2 vendorimage systemextimage productimage' "${BUILD_LOG}" >/dev/null
grep -Fx 'kernel-skip shiba 1 1' "${BUILD_LOG}" >/dev/null
prepare_count="$(grep -Fc 'prepare-shiba-kernel' "${BUILD_LOG}" || true)"
[[ "${prepare_count}" == "1" ]] || {
    printf 'vendor build did not stage the kernel exactly once\n' >&2
    exit 1
}
if grep -F 'lineage_shiba-userdebug' "${BUILD_LOG}" >/dev/null; then
    printf 'vendor build retained the obsolete lunch combo\n' >&2
    exit 1
fi
printf 'Build script tests passed\n'
