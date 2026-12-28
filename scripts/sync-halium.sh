#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands git repo
mkdir -p "${HALIUM_DIR}"
cd "${HALIUM_DIR}" || die "cannot enter Halium tree: ${HALIUM_DIR}"
if [[ ! -d .repo ]]; then
    repo init -u "${HALIUM_MANIFEST_URL}" -b "${HALIUM_MANIFEST_BRANCH}" --depth=1 --git-lfs --no-clone-bundle
fi
verify_manifest_revision "${HALIUM_DIR}" "${HALIUM_MANIFEST_REVISION}"
mkdir -p .repo/local_manifests
cp "${REPO_ROOT}/manifests/shiba.xml" .repo/local_manifests/shiba.xml
repo sync -c --no-tags --prune -j"${BUILD_JOBS}"
repo --no-pager manifest -r -o "${BUILD_ROOT}/halium-pinned.xml"
