#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
export HOME="${TEST_ROOT}/home"
mkdir -p "${HOME}/bin" "${TEST_ROOT}/repo/scripts" "${TEST_ROOT}/repo/manifests" "${TEST_ROOT}/bin"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/sync-halium.sh" "${REPO_ROOT}/scripts/sync-kernel.sh" "${TEST_ROOT}/repo/scripts/"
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
if [[ "${1:-}" == "manifest" ]]; then
    printf 'sh: 1: less: not found\n' >&2
    exit 1
fi
if [[ "${1:-}" == "--no-pager" ]]; then
    shift
fi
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
HALIUM_REPO_LOG="${TEST_ROOT}/halium.repo.log"
KERNEL_REPO_LOG="${TEST_ROOT}/kernel.repo.log"
export REPO_LOG="${HALIUM_REPO_LOG}"
BUILD_ROOT="${TEST_ROOT}/build" BUILD_JOBS=2 PATH="${TEST_ROOT}/bin:${PATH}" \
    "${TEST_ROOT}/repo/scripts/sync-halium.sh"

export REPO_LOG="${KERNEL_REPO_LOG}"
EXPECTED_MANIFEST_REVISION="e33231175e227ee733489d45e3aae3fb9cf159aa" \
BUILD_ROOT="${TEST_ROOT}/build" BUILD_JOBS=2 PATH="${TEST_ROOT}/bin:${PATH}" \
    "${TEST_ROOT}/repo/scripts/sync-kernel.sh"

init_args="$(grep '^init ' "${HALIUM_REPO_LOG}")"
[[ "${init_args}" == *" --git-lfs "* ]] || {
    printf 'repo init lost Git LFS support: %s\n' "${init_args}" >&2
    exit 1
}
for log in "${HALIUM_REPO_LOG}" "${KERNEL_REPO_LOG}"; do
    sync_args="$(grep '^sync ' "${log}")"
    [[ "${sync_args}" == "sync -c --no-tags --prune -j2" ]] || {
        printf 'unexpected repo sync arguments: %s\n' "${sync_args}" >&2
        exit 1
    }
    grep -F -- '--no-pager manifest -r -o ' "${log}" >/dev/null
done
grep -F -- "--no-pager manifest -r -o ${TEST_ROOT}/build/halium-pinned.xml" "${HALIUM_REPO_LOG}" >/dev/null
grep -F -- "--no-pager manifest -r -o ${TEST_ROOT}/build/kernel-pinned.xml" "${KERNEL_REPO_LOG}" >/dev/null
cmp "${REPO_ROOT}/manifests/shiba.xml" "${TEST_ROOT}/build/halium/.repo/local_manifests/shiba.xml"
printf 'Sync script tests passed\n'
