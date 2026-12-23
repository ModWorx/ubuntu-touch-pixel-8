#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
mkdir -p "${TEST_ROOT}/repo/scripts" "${TEST_ROOT}/repo/manifests" "${TEST_ROOT}/bin"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/sync-halium.sh" "${TEST_ROOT}/repo/scripts/"
cp "${REPO_ROOT}/versions.env" "${TEST_ROOT}/repo/"
cp "${REPO_ROOT}/manifests/shiba.xml" "${TEST_ROOT}/repo/manifests/"

cat >"${TEST_ROOT}/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
[[ " $* " == *" rev-parse HEAD "* ]] || exit 1
printf '%s\n' "${EXPECTED_MANIFEST_REVISION}"
EOF

cat >"${TEST_ROOT}/bin/repo" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"${REPO_LOG}"
case "${1:-}" in
    init)
        mkdir -p .repo/manifests
        ;;
    sync)
        for argument in "${@:2}"; do
            if [[ "${argument}" == "--git-lfs" ]]; then
                printf 'main.py: error: no such option: --git-lfs\n' >&2
                exit 1
            fi
        done
        ;;
    manifest)
        ;;
    *)
        printf 'unexpected repo command: %s\n' "$*" >&2
        exit 1
        ;;
esac
EOF
chmod +x "${TEST_ROOT}/bin/git" "${TEST_ROOT}/bin/repo"

export EXPECTED_MANIFEST_REVISION="73b00cf758d9be18c85d8f9d42f3c7a235e07b59"
export REPO_LOG="${TEST_ROOT}/repo.log"
BUILD_ROOT="${TEST_ROOT}/build" BUILD_JOBS=2 PATH="${TEST_ROOT}/bin:${PATH}" \
    "${TEST_ROOT}/repo/scripts/sync-halium.sh"

init_args="$(grep '^init ' "${REPO_LOG}")"
[[ "${init_args}" == *" --git-lfs "* ]] || {
    printf 'repo init lost Git LFS support: %s\n' "${init_args}" >&2
    exit 1
}
sync_args="$(grep '^sync ' "${REPO_LOG}")"
[[ "${sync_args}" == "sync -c --no-tags --prune -j2" ]] || {
    printf 'unexpected repo sync arguments: %s\n' "${sync_args}" >&2
    exit 1
}
grep -F -- "manifest -r -o ${TEST_ROOT}/build/halium-pinned.xml" "${REPO_LOG}" >/dev/null
cmp "${REPO_ROOT}/manifests/shiba.xml" "${TEST_ROOT}/build/halium/.repo/local_manifests/shiba.xml"
printf 'Sync script tests passed\n'
