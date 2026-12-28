#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
source "${REPO_ROOT}/versions.env"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
repo="${TEST_ROOT}/repo"
tools="${TEST_ROOT}/tools"
mkdir -p "${repo}/scripts" "${TEST_ROOT}/bin"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/validate-adaptation-tools.sh" "${repo}/scripts/"
cp "${REPO_ROOT}/versions.env" "${repo}/"

cat >"${TEST_ROOT}/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case " $* " in
    *" rev-parse HEAD "*)
        printf '%s\n' "${MOCK_REVISION}"
        ;;
    *" remote get-url origin "*)
        printf '%s\n' "${MOCK_URL}"
        ;;
    *)
        printf 'unexpected git command: %s\n' "$*" >&2
        exit 1
        ;;
esac
EOF
chmod +x "${TEST_ROOT}/bin/git"

write_valid_tools() {
    rm -rf "${tools}"
    mkdir -p "${tools}/.git"
    printf 'Apache License\nVersion 2.0, January 2004\n' >"${tools}/LICENSE"
    cat >"${tools}/setup_repositories.sh" <<'EOF'
case "$deviceinfo_halium_version" in
    15|16)
        CLANG_BRANCH="main-kernel-build-2024"
        ;;
esac
EOF
    cat >"${tools}/build-tarball-mainline.sh" <<'EOF'
deviceinfo_ubuntu_touch_release=${deviceinfo_ubuntu_touch_release:-24.04-2.x}
if [ ! -f "$dir/partitions/boot.img" ]; then
    exit 1
fi
tar -cJf "$output/$output_name.tar.xz" -C "$dir" partitions/ system/
EOF
    cat >"${tools}/build-kernel.sh" <<'EOF'
make O="$OUT" $deviceinfo_kernel_defconfig
make O="$OUT" modules_install
EOF
    cat >"${tools}/make-bootimage.sh" <<'EOF'
if [ "$deviceinfo_bootimg_header_version" -eq 4 ]; then
    EXTRA_VENDOR_ARGS+=" --vendor_bootconfig ${HERE}/$deviceinfo_vendor_bootconfig_path"
fi
INIT_BOOT_IMAGE="$(dirname "$OUT")/init_$(basename "$OUT")"
VENDOR_BOOT_IMAGE="$(dirname "$OUT")/vendor_$(basename "$OUT")"
EOF
    touch "${tools}/build.sh" "${tools}/common_functions.sh" "${tools}/deviceinfo.sample"
}

run_validator() {
    MOCK_REVISION="$1" MOCK_URL="$2" PATH="${TEST_ROOT}/bin:${PATH}" \
        "${repo}/scripts/validate-adaptation-tools.sh" "${tools}"
}
expect_failure() {
    local expected="$1"
    shift
    if "$@" >"${TEST_ROOT}/failure.log" 2>&1; then
        printf 'validator unexpectedly passed: %s\n' "${expected}" >&2
        exit 1
    fi
    grep -F "${expected}" "${TEST_ROOT}/failure.log" >/dev/null
}

write_valid_tools
run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" "${UBPORTS_ADAPTATION_TOOLS_URL}" \
    >"${TEST_ROOT}/valid.log" 2>"${TEST_ROOT}/valid.err"
grep -F 'Adaptation tools source prerequisites passed' "${TEST_ROOT}/valid.log" >/dev/null
grep -F 'shiba Kleaf integration is not validated' "${TEST_ROOT}/valid.err" >/dev/null
grep -F 'do not emit vendor_kernel_boot.img' "${TEST_ROOT}/valid.err" >/dev/null

expect_failure 'does not match pinned revision' \
    run_validator '0000000000000000000000000000000000000000' "${UBPORTS_ADAPTATION_TOOLS_URL}"
expect_failure 'origin' \
    run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" 'https://example.invalid/tools.git'

write_valid_tools
printf "case \"\$deviceinfo_halium_version\" in\n    14)\n        ;;\nesac\n" >"${tools}/setup_repositories.sh"
expect_failure 'Halium 15/16' \
    run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" "${UBPORTS_ADAPTATION_TOOLS_URL}"

write_valid_tools
printf "deviceinfo_ubuntu_touch_release=\${deviceinfo_ubuntu_touch_release:-20.04}\n" \
    >"${tools}/build-tarball-mainline.sh"
expect_failure '24.04-2.x' \
    run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" "${UBPORTS_ADAPTATION_TOOLS_URL}"

write_valid_tools
printf 'License Ref-Proprietary\n' >"${tools}/LICENSE"
expect_failure 'Apache-2.0' \
    run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" "${UBPORTS_ADAPTATION_TOOLS_URL}"

write_valid_tools
rm "${tools}/build.sh"
expect_failure 'missing required file: build.sh' \
    run_validator "${UBPORTS_ADAPTATION_TOOLS_REVISION}" "${UBPORTS_ADAPTATION_TOOLS_URL}"

printf 'Adaptation tools validator tests passed\n'
