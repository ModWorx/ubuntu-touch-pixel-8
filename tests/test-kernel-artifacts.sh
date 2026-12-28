#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT
mkdir -p "${TEST_ROOT}/repo/scripts" "${TEST_ROOT}/repo/kernel"
cp "${REPO_ROOT}/scripts/lib.sh" "${REPO_ROOT}/scripts/verify-kernel-artifacts.sh" "${TEST_ROOT}/repo/scripts/"
cp "${REPO_ROOT}/versions.env" "${TEST_ROOT}/repo/"
cp "${REPO_ROOT}"/kernel/halium.config "${REPO_ROOT}"/kernel/halium-modules.config "${REPO_ROOT}"/kernel/halium.symbols "${TEST_ROOT}/repo/kernel/"

run_verifier() {
    BUILD_ROOT="${TEST_ROOT}/repo/workdir" "${TEST_ROOT}/repo/scripts/verify-kernel-artifacts.sh"
}

python3 - "${TEST_ROOT}/repo" <<'PY'
import struct
import sys
from pathlib import Path

repo = Path(sys.argv[1])
kernel = repo / 'workdir/kernel'
bin_dir = kernel / 'out/bazel/output_user_root/test/execroot/__main__/bazel-out/k8-fastbuild/bin'
dist = kernel / 'out/shusky/dist'


def read_assignments(path):
    values = {}
    for line in path.read_text().splitlines():
        if line.startswith('CONFIG_') and '=' in line:
            key, value = line.split('=', 1)
            values[key] = value
    return values


def write_config(path, values):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(''.join(f'{key}={value}\n' for key, value in values.items()))


common = read_assignments(repo / 'kernel/halium.config')
modules = read_assignments(repo / 'kernel/halium-modules.config')
write_config(bin_dir / 'aosp/kernel_aarch64_config/out_dir/.config', common)
write_config(
    bin_dir / 'private/devices/google/shusky/kernel_config/out_dir/.config',
    {**common, **modules},
)
for path in (
    bin_dir / 'aosp/kernel_aarch64_raw_kmi_symbol_list/abi_symbollist.raw',
    bin_dir / 'private/devices/google/shusky/kernel_raw_kmi_symbol_list/abi_symbollist.raw',
):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text((repo / 'kernel/halium.symbols').read_text())

dist.mkdir(parents=True, exist_ok=True)
for name, magic in (
    ('boot.img', b'ANDROID!'),
    ('vendor_kernel_boot.img', b'VNDRBOOT'),
    ('dtbo.img', struct.pack('>I', 0xd7b7ab1e)),
):
    (dist / name).write_bytes(magic + bytes(64))
for name in ('system_dlkm.img', 'vendor_dlkm.img'):
    with (dist / name).open('wb') as handle:
        handle.seek(1080)
        handle.write(b'\x53\xef')
(dist / 'hci_vhci.ko').write_bytes(b'ELF')
for name in (
    'kernel_aarch64_kmi_symbol_list_violations_checked',
    'kernel_kmi_symbol_list_violations_checked',
):
    (dist / name).touch()
PY

run_verifier >"${TEST_ROOT}/pass.log"
grep -F 'Kernel artifact verification passed' "${TEST_ROOT}/pass.log" >/dev/null

expect_failure() {
    local pattern="$1"
    if run_verifier >"${TEST_ROOT}/failure.log" 2>&1; then
        printf 'artifact verifier accepted an invalid fixture: %s\n' "${pattern}" >&2
        exit 1
    fi
    grep -F "${pattern}" "${TEST_ROOT}/failure.log" >/dev/null
}

bin_dir="${TEST_ROOT}/repo/workdir/kernel/out/bazel/output_user_root/test/execroot/__main__/bazel-out/k8-fastbuild/bin"
mixed_config="${bin_dir}/private/devices/google/shusky/kernel_config/out_dir/.config"
cp "${mixed_config}" "${TEST_ROOT}/mixed.config.good"
python3 - "${mixed_config}" <<'PY'
import pathlib
import sys
path = pathlib.Path(sys.argv[1])
path.write_text(path.read_text().replace('CONFIG_USER_NS=y\n', ''))
PY
expect_failure 'CONFIG_USER_NS'
cp "${TEST_ROOT}/mixed.config.good" "${mixed_config}"

base_symbols="${bin_dir}/aosp/kernel_aarch64_raw_kmi_symbol_list/abi_symbollist.raw"
cp "${base_symbols}" "${TEST_ROOT}/base.symbols.good"
python3 - "${base_symbols}" <<'PY'
import pathlib
import sys
path = pathlib.Path(sys.argv[1])
path.write_text(''.join(line for line in path.read_text().splitlines(keepends=True) if line.strip() != 'bt_err'))
PY
expect_failure 'missing symbols: bt_err'
cp "${TEST_ROOT}/base.symbols.good" "${base_symbols}"

dtbo="${TEST_ROOT}/repo/workdir/kernel/out/shusky/dist/dtbo.img"
cp "${dtbo}" "${TEST_ROOT}/dtbo.img.good"
python3 - "${dtbo}" <<'PY'
import pathlib
import sys
path = pathlib.Path(sys.argv[1])
path.write_bytes(b'INVALID!' + path.read_bytes()[8:])
PY
expect_failure 'invalid header at offset 0'
cp "${TEST_ROOT}/dtbo.img.good" "${dtbo}"

run_verifier >/dev/null
printf 'Kernel artifact verifier tests passed\n'
