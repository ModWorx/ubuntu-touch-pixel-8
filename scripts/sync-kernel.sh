#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands git repo
mkdir -p "${KERNEL_DIR}"
cd "${KERNEL_DIR}" || die "cannot enter kernel tree: ${KERNEL_DIR}"
if [[ ! -d .repo ]]; then
    repo init -u "${KERNEL_MANIFEST_URL}" -b "${KERNEL_MANIFEST_BRANCH}" --depth=1 --no-clone-bundle
fi
verify_manifest_revision "${KERNEL_DIR}" "${KERNEL_MANIFEST_REVISION}"
repo sync -c --no-tags --prune -j"${BUILD_JOBS}"
repo --no-pager manifest -r -o "${BUILD_ROOT}/kernel-pinned.xml"
