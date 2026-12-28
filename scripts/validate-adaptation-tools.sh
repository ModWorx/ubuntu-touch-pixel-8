#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

if [[ $# -gt 1 ]]; then
    die "usage: $0 [adaptation-tools-checkout]"
fi
tools_dir="${1:-${UBPORTS_TOOLS_DIR}}"
[[ -d "${tools_dir}/.git" ]] || die "adaptation tools checkout not found: ${tools_dir}"
need_commands git

actual_revision="$(git -C "${tools_dir}" rev-parse HEAD 2>/dev/null)" || die "cannot read adaptation tools revision"
[[ "${actual_revision}" == "${UBPORTS_ADAPTATION_TOOLS_REVISION}" ]] || \
    die "adaptation tools revision ${actual_revision} does not match pinned revision ${UBPORTS_ADAPTATION_TOOLS_REVISION}"
actual_url="$(git -C "${tools_dir}" remote get-url origin 2>/dev/null)" || die "cannot read adaptation tools origin"
normalize_git_url() {
    local url="${1%/}"
    printf '%s\n' "${url%.git}"
}
[[ "$(normalize_git_url "${actual_url}")" == "$(normalize_git_url "${UBPORTS_ADAPTATION_TOOLS_URL}")" ]] || \
    die "adaptation tools origin ${actual_url} does not match ${UBPORTS_ADAPTATION_TOOLS_URL}"

required_files=(
    LICENSE
    build.sh
    build-kernel.sh
    build-tarball-mainline.sh
    common_functions.sh
    deviceinfo.sample
    make-bootimage.sh
    setup_repositories.sh
)
for path in "${required_files[@]}"; do
    [[ -f "${tools_dir}/${path}" ]] || die "missing required file: ${path}"
done

if ! grep -Fq 'Apache License' "${tools_dir}/LICENSE" || ! grep -Fq 'Version 2.0' "${tools_dir}/LICENSE"; then
    die "adaptation tools LICENSE is not Apache-2.0"
fi
grep -Eq '^[[:space:]]*15\|16\)[[:space:]]*$' "${tools_dir}/setup_repositories.sh" || \
    die "pinned adaptation tools do not declare Halium 15/16 toolchain support"
expected_rootfs_default="deviceinfo_ubuntu_touch_release=\${deviceinfo_ubuntu_touch_release:-${UBUNTU_TOUCH_RELEASE}}"
grep -Fq "${expected_rootfs_default}" "${tools_dir}/build-tarball-mainline.sh" || \
    die "Ubuntu Touch ${UBUNTU_TOUCH_RELEASE} default not found"
grep -Fq "if [ ! -f \"\$dir/partitions/boot.img\" ]" "${tools_dir}/build-tarball-mainline.sh" || \
    die "device tarball boot.img prerequisite not found"
grep -Fq "tar -cJf \"\$output/\$output_name.tar.xz\"" "${tools_dir}/build-tarball-mainline.sh" || \
    die "device tarball output not found"
grep -Fq "make O=\"\$OUT\"" "${tools_dir}/build-kernel.sh" || die "expected Make-based kernel build not found"
grep -Fq "if [ \"\$deviceinfo_bootimg_header_version\" -eq 4 ]" "${tools_dir}/make-bootimage.sh" || \
    die "boot header version 4 handling not found"
grep -Fq "INIT_BOOT_IMAGE=\"\$(dirname \"\$OUT\")/init_\$(basename \"\$OUT\")\"" "${tools_dir}/make-bootimage.sh" || \
    die "init_boot image output not found"
grep -Fq "VENDOR_BOOT_IMAGE=\"\$(dirname \"\$OUT\")/vendor_\$(basename \"\$OUT\")\"" "${tools_dir}/make-bootimage.sh" || \
    die "vendor_boot image output not found"

printf 'warning: pinned tools use Make-based kernel builds; shiba Kleaf integration is not validated\n' >&2
if ! grep -Fq 'vendor_kernel_boot.img' "${tools_dir}/make-bootimage.sh"; then
    printf 'warning: pinned tools do not emit vendor_kernel_boot.img; shiba needs separate integration\n' >&2
fi
printf 'Adaptation tools source prerequisites passed: %s\n' "${tools_dir}"
printf 'Revision: %s\n' "${actual_revision}"
printf 'This does not validate shiba deviceinfo, rootfs contents, packaging, boot, or hardware.\n'
