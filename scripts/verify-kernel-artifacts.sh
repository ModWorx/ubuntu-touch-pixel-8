#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands python3
python3 - "${REPO_ROOT}" "${KERNEL_DIR}" "${KERNEL_DIST_DIR}" <<'PY'
import struct
import sys
from pathlib import Path

repo = Path(sys.argv[1])
kernel = Path(sys.argv[2])
dist = kernel / sys.argv[3]
errors = []


def require_file(path):
    if not path.is_file():
        errors.append(f'missing file: {path}')
        return False
    return True


def read_assignments(path):
    values = {}
    for line in path.read_text().splitlines():
        if line.startswith('CONFIG_') and '=' in line:
            key, value = line.split('=', 1)
            values[key] = value
    return values


def read_symbols(path):
    return {
        line.strip()
        for line in path.read_text().splitlines()
        if line.strip() and not line.startswith('#') and not line.startswith('[')
    }


def check_options(path, expected, label):
    if not require_file(path):
        return None
    actual = read_assignments(path)
    for key, value in expected.items():
        if actual.get(key) != value:
            errors.append(f'{label}: {key}: expected {value}, got {actual.get(key, "<unset>")}')
    return actual


def check_symbols(path, expected, label):
    if not require_file(path):
        return
    missing = sorted(expected - read_symbols(path))
    if missing:
        errors.append(f'{label}: missing symbols: {", ".join(missing)}')


def check_magic(path, offset, expected):
    if not require_file(path):
        return
    with path.open('rb') as handle:
        handle.seek(offset)
        actual = handle.read(len(expected))
    if actual != expected:
        errors.append(f'{path}: invalid header at offset {offset}: expected {expected.hex()}, got {actual.hex()}')


common_options = read_assignments(repo / 'kernel/halium.config')
module_options = read_assignments(repo / 'kernel/halium-modules.config')
expected_symbols = read_symbols(repo / 'kernel/halium.symbols')
artifact_names = [
    'boot.img',
    'dtbo.img',
    'vendor_kernel_boot.img',
    'system_dlkm.img',
    'vendor_dlkm.img',
]
for name in artifact_names + ['hci_vhci.ko']:
    path = dist / name
    if require_file(path) and path.stat().st_size == 0:
        errors.append(f'empty artifact: {path}')

check_magic(dist / 'boot.img', 0, b'ANDROID!')
check_magic(dist / 'vendor_kernel_boot.img', 0, b'VNDRBOOT')
check_magic(dist / 'dtbo.img', 0, struct.pack('>I', 0xd7b7ab1e))
check_magic(dist / 'system_dlkm.img', 1080, b'\x53\xef')
check_magic(dist / 'vendor_dlkm.img', 1080, b'\x53\xef')

for name in (
    'kernel_aarch64_kmi_symbol_list_violations_checked',
    'kernel_kmi_symbol_list_violations_checked',
):
    path = dist / name
    if require_file(path) and path.read_bytes():
        errors.append(f'unexpected content in KMI marker: {path}')

bin_roots = sorted(kernel.glob('out/bazel/output_user_root/*/execroot/__main__/bazel-out/k8-fastbuild/bin'))
if len(bin_roots) != 1:
    errors.append(f'expected one Bazel bin directory, found {len(bin_roots)}')
else:
    bin_dir = bin_roots[0]
    base_config = bin_dir / 'aosp/kernel_aarch64_config/out_dir/.config'
    mixed_config = bin_dir / 'private/devices/google/shusky/kernel_config/out_dir/.config'
    base_actual = check_options(base_config, common_options, 'base kernel config')
    check_options(mixed_config, {**common_options, **module_options}, 'mixed kernel config')
    if base_actual is not None and base_actual.get('CONFIG_BT_HCIVHCI') in {'y', 'm'}:
        errors.append('base kernel config unexpectedly enables CONFIG_BT_HCIVHCI')
    check_symbols(
        bin_dir / 'aosp/kernel_aarch64_raw_kmi_symbol_list/abi_symbollist.raw',
        expected_symbols,
        'base kernel KMI list',
    )
    check_symbols(
        bin_dir / 'private/devices/google/shusky/kernel_raw_kmi_symbol_list/abi_symbollist.raw',
        expected_symbols,
        'mixed kernel KMI list',
    )

if errors:
    print('Kernel artifact verification failed:', file=sys.stderr)
    for error in errors:
        print(f'  {error}', file=sys.stderr)
    raise SystemExit(1)

print(f'Kernel artifact verification passed: {dist}')
print(f'  {len(common_options)} common options checked in base and mixed configs')
print(f'  {len(module_options)} device-only option checked in mixed config and excluded from base')
print(f'  {len(expected_symbols)} symbols checked in both raw KMI lists')
print('  5 image headers, hci_vhci.ko, and both KMI markers checked')
PY
