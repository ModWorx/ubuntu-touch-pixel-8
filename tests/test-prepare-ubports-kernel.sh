#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
repo="${TEST_ROOT}/repo"
build="${TEST_ROOT}/build"
dist="${build}/kernel/out/shusky/dist"
tools="${TEST_ROOT}/tools"
bootimg_tools="${BOOTIMG_TOOLS:-${TEST_ROOT}/bootimg-tools}"
real_bootimg_tools="${BOOTIMG_TOOLS:-}"
fixtures="${TEST_ROOT}/fixtures"
mkdir -p "${repo}/scripts" "${TEST_ROOT}/bin"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/prepare-ubports-kernel.sh" "${repo}/scripts/"
cp "${REPO_ROOT}/versions.env" "${repo}/"
source "${REPO_ROOT}/versions.env"
export MOCK_BOOTIMG_ACTUAL_REVISION="${UBPORTS_BOOTIMG_TOOLS_REVISION}"
export MOCK_BOOTIMG_ACTUAL_URL="${UBPORTS_BOOTIMG_TOOLS_URL}"

cat >"${TEST_ROOT}/bin/git" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
case " $* " in
    *" rev-parse HEAD "*)
        printf '%s\n' "${MOCK_BOOTIMG_ACTUAL_REVISION}"
        ;;
    *" remote get-url origin "*)
        printf '%s\n' "${MOCK_BOOTIMG_ACTUAL_URL}"
        ;;
    *)
        printf 'unexpected git command: %s\n' "$*" >&2
        exit 1
        ;;
esac
EOF
chmod +x "${TEST_ROOT}/bin/git"

cat >"${repo}/scripts/verify-kernel-artifacts.sh" <<'EOF'
#!/usr/bin/env bash
printf 'verify-kernel\n' >>"${MOCK_VALIDATOR_LOG}"
exit "${MOCK_VERIFY_RESULT:-0}"
EOF
cat >"${repo}/scripts/validate-adaptation-tools.sh" <<'EOF'
#!/usr/bin/env bash
printf 'validate-tools %s\n' "$1" >>"${MOCK_VALIDATOR_LOG}"
exit "${MOCK_TOOLS_RESULT:-0}"
EOF
chmod +x "${repo}/scripts/prepare-ubports-kernel.sh" \
    "${repo}/scripts/verify-kernel-artifacts.sh" \
    "${repo}/scripts/validate-adaptation-tools.sh"

for command_name in make repo; do
    cat >"${TEST_ROOT}/bin/${command_name}" <<'EOF'
#!/usr/bin/env bash
printf 'forbidden %s\n' "$0" >>"${FORBIDDEN_LOG}"
exit 99
EOF
    chmod +x "${TEST_ROOT}/bin/${command_name}"
done

export MOCK_VALIDATOR_LOG="${TEST_ROOT}/validators.log"
export MOCK_BOOTIMG_LOG="${TEST_ROOT}/bootimg.log"
export FORBIDDEN_LOG="${TEST_ROOT}/forbidden.log"
if [[ -n "${real_bootimg_tools}" ]]; then
    mkdir -p "${TEST_ROOT}/real-bin"
    cp "${TEST_ROOT}/bin/make" "${TEST_ROOT}/bin/repo" "${TEST_ROOT}/real-bin/"
    export PATH="${TEST_ROOT}/real-bin:${PATH}"
else
    export PATH="${TEST_ROOT}/bin:${PATH}"
fi
: >"${FORBIDDEN_LOG}"

make_source() {
    local fragment_name="$1"
    python3 "${bootimg_tools}/mkbootimg.py" \
        --header_version 4 \
        --pagesize 0x800 \
        --base 0x0 \
        --kernel_offset 0x10008000 \
        --ramdisk_offset 0x11000000 \
        --tags_offset 0x10000100 \
        --dtb_offset 0x11f00000 \
        --vendor_cmdline 'console=tty0 androidboot.hardware=shiba' \
        --board shiba \
        --dtb "${fixtures}/dtb" \
        --vendor_bootconfig "${fixtures}/bootconfig" \
        --ramdisk_type platform \
        --ramdisk_name "${fragment_name}" \
        --board_id0 0x1 \
        --board_id15 0x10 \
        --vendor_ramdisk_fragment "${fixtures}/vendor_ramdisk00" \
        --vendor_boot "${dist}/vendor_kernel_boot.img"
}

reset_fixture() {
    rm -rf "${build}" "${tools}" "${fixtures}"
    mkdir -p "${dist}" "${tools}" "${fixtures}"
    if [[ -z "${real_bootimg_tools}" ]]; then
        rm -rf "${bootimg_tools}"
        mkdir -p "${bootimg_tools}/.git"
        cp "${REPO_ROOT}/tests/fixtures/ubports_bootimg_mock.py" "${bootimg_tools}/mkbootimg.py"
        cp "${REPO_ROOT}/tests/fixtures/ubports_bootimg_mock.py" "${bootimg_tools}/unpack_bootimg.py"
    else
        [[ -d "${bootimg_tools}/.git" ]] || {
            printf 'BOOTIMG_TOOLS is not a Git checkout: %s\n' "${bootimg_tools}" >&2
            exit 1
        }
        [[ "$(git -C "${bootimg_tools}" rev-parse HEAD)" == "${UBPORTS_BOOTIMG_TOOLS_REVISION}" ]] || {
            printf 'BOOTIMG_TOOLS does not match the reviewed revision\n' >&2
            exit 1
        }
    fi
    printf 'mock-dtb' >"${fixtures}/dtb"
    : >"${fixtures}/bootconfig"
    printf 'mock-platform-ramdisk' >"${fixtures}/vendor_ramdisk00"
    printf 'mock-ubports-ramdisk' >"${fixtures}/ubports.img"
    printf 'preserve-this-dist-file' >"${dist}/keep.ko"
    make_source ''
    export MOCK_BOOTIMG_ACTUAL_REVISION="${UBPORTS_BOOTIMG_TOOLS_REVISION}"
    export MOCK_BOOTIMG_ACTUAL_URL="${UBPORTS_BOOTIMG_TOOLS_URL}"
    : >"${MOCK_VALIDATOR_LOG}"
    : >"${MOCK_BOOTIMG_LOG}"
}

run_wrapper() {
    local output="$1"
    local ramdisk_name="${RAMDISK_NAME:-ubports}"
    shift
    "${repo}/scripts/prepare-ubports-kernel.sh" \
        --build-root "${build}" \
        --tools "${tools}" \
        --bootimg-tools "${bootimg_tools}" \
        --output-dir "${output}" \
        --ramdisk-type platform \
        --ramdisk-name "${ramdisk_name}" \
        --ramdisk-file "${fixtures}/ubports.img" \
        "$@"
}

expect_failure() {
    local expected="$1"
    shift
    if "$@" >"${TEST_ROOT}/failure.log" 2>&1; then
        printf 'wrapper unexpectedly passed: %s\n' "${expected}" >&2
        exit 1
    fi
    grep -F "${expected}" "${TEST_ROOT}/failure.log" >/dev/null
}

call_count() {
    local mode="$1"
    grep -c "\"mode\": \"${mode}\"" "${MOCK_BOOTIMG_LOG}" || true
}

reset_fixture
before="$(sha256sum "${dist}/vendor_kernel_boot.img")"
run_wrapper "${build}/plan" >"${TEST_ROOT}/plan.log"
[[ ! -e "${build}/plan/vendor_kernel_boot.img" ]]
if [[ -z "${real_bootimg_tools}" ]]; then
    [[ "$(call_count mkbootimg)" == "0" ]]
    [[ "$(call_count unpack)" == "1" ]]
fi
[[ "$(sha256sum "${dist}/vendor_kernel_boot.img")" == "${before}" ]]
grep -F -- '--ramdisk_name ubports' "${build}/plan/command.txt" >/dev/null
python3 - "${build}/plan/command.args" <<'PY'
import os
import sys
from pathlib import Path
raw = Path(sys.argv[1]).read_bytes()
args = [os.fsdecode(value) for value in raw[:-1].split(b'\0')]
assert int(args[args.index('--board_id0') + 1], 0) == 1
assert int(args[args.index('--board_id15') + 1], 0) == 0x10
PY
grep -F 'Plan only; no image generated' "${TEST_ROOT}/plan.log" >/dev/null
grep -F 'verify-kernel' "${MOCK_VALIDATOR_LOG}" >/dev/null
grep -F "validate-tools ${tools}" "${MOCK_VALIDATOR_LOG}" >/dev/null

reset_fixture
before="$(sha256sum "${dist}/vendor_kernel_boot.img")"
run_wrapper "${build}/execute" --execute >"${TEST_ROOT}/execute.log"
[[ -s "${build}/execute/vendor_kernel_boot.img" ]]
if [[ -z "${real_bootimg_tools}" ]]; then
    [[ "$(call_count mkbootimg)" == "1" ]]
    [[ "$(call_count unpack)" == "2" ]]
fi
[[ "$(sha256sum "${dist}/vendor_kernel_boot.img")" == "${before}" ]]
cmp "${fixtures}/dtb" "${build}/execute/verify/dtb"
cmp "${fixtures}/bootconfig" "${build}/execute/verify/bootconfig"
cmp "${fixtures}/vendor_ramdisk00" "${build}/execute/verify/vendor_ramdisk00"
cmp "${fixtures}/ubports.img" "${build}/execute/verify/vendor_ramdisk01"
grep -F 'Wrapper output verification passed (static only)' "${TEST_ROOT}/execute.log" >/dev/null
python3 - "${build}/execute/verify.args" <<'PY'
import os
import sys
from pathlib import Path
raw = Path(sys.argv[1]).read_bytes()
args = [os.fsdecode(value) for value in raw[:-1].split(b'\0')]
names = [args[index + 1] for index, value in enumerate(args[:-1]) if value == '--ramdisk_name']
assert names == ['', 'ubports'], names
assert args.count('--vendor_ramdisk_fragment') == 2
assert int(args[args.index('--board_id0') + 1], 0) == 1
assert int(args[args.index('--board_id15') + 1], 0) == 0x10
PY

if [[ -n "${real_bootimg_tools}" ]]; then
    [[ ! -s "${FORBIDDEN_LOG}" ]]
    printf 'Real bootimg tools wrapper tests passed (synthetic image only)\n'
    exit 0
fi

reset_fixture
make_source ubports
expect_failure 'duplicate ramdisk name' run_wrapper "${build}/duplicate"
[[ ! -e "${build}/duplicate" ]]

reset_fixture
export RAMDISK_NAME='../ubports'
expect_failure 'unsafe ramdisk name' run_wrapper "${build}/unsafe-name"
unset RAMDISK_NAME

reset_fixture
make_source '../unsafe'
expect_failure 'unsafe ramdisk name' run_wrapper "${build}/unsafe-source-name"
[[ ! -e "${build}/unsafe-source-name" ]]

reset_fixture
printf 'AVBf' >>"${dist}/vendor_kernel_boot.img"
expect_failure 'trailing data or padding' run_wrapper "${build}/trailing-source"

reset_fixture
python3 - "${dist}/vendor_kernel_boot.img" <<'PY'
import struct
import sys
from pathlib import Path
path = Path(sys.argv[1])
data = bytearray(path.read_bytes())
struct.pack_into('<I', data, 8, 3)
path.write_bytes(data)
PY
expect_failure 'header version 4' run_wrapper "${build}/wrong-version"

reset_fixture
expect_failure 'overlaps protected input' run_wrapper "${dist}/output"

reset_fixture
mkdir -p "${build}/nonempty"
touch "${build}/nonempty/stale"
expect_failure 'not empty' run_wrapper "${build}/nonempty"

reset_fixture
export MOCK_VERIFY_RESULT=1
expect_failure 'command failed' run_wrapper "${build}/validator-failure"
unset MOCK_VERIFY_RESULT
[[ ! -e "${build}/validator-failure" ]]
[[ "$(call_count mkbootimg)" == "0" ]]

reset_fixture
export MOCK_BOOTIMG_ACTUAL_REVISION='0000000000000000000000000000000000000000'
expect_failure 'bootimg tools revision' run_wrapper "${build}/wrong-bootimg-revision"

reset_fixture
export MOCK_BOOTIMG_ACTUAL_URL='https://example.invalid/mkbootimg.git'
expect_failure 'bootimg tools origin' run_wrapper "${build}/wrong-bootimg-origin"

reset_fixture
export MOCK_APPEND_TRAILING=1
expect_failure 'trailing data or padding' run_wrapper "${build}/trailing-output" --execute
unset MOCK_APPEND_TRAILING

reset_fixture
export MOCK_MUTATE_SOURCE="${dist}/vendor_kernel_boot.img"
expect_failure 'input artifacts changed during execution' run_wrapper "${build}/mutated" --execute
unset MOCK_MUTATE_SOURCE

reset_fixture
rm "${fixtures}/ubports.img"
expect_failure 'added ramdisk file not found or empty' run_wrapper "${build}/missing-ramdisk"

[[ ! -s "${FORBIDDEN_LOG}" ]]
printf 'Prepare UBports kernel wrapper tests passed\n'
