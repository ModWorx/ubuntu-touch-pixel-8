#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

python3 - "${REPO_ROOT}" "${TEST_ROOT}" <<'PY'
import hashlib
import json
import runpy
import subprocess
import sys
from pathlib import Path

repo = Path(sys.argv[1])
root = Path(sys.argv[2])
script = repo / 'scripts/module_load_order.py'


def entry(name, data, mode=0o100644):
    encoded = name.encode() + b'\0'
    fields = [0, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(encoded), 0]
    value = b'070701' + b''.join(f'{field:08x}'.encode() for field in fields) + encoded
    value += b'\0' * ((-len(value)) % 4) + data
    value += b'\0' * ((-len(value)) % 4)
    return value


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def make_case(name, alias_extra=''):
    case = root / name
    inventory = case / 'inventory'
    (inventory / 'kmi').mkdir(parents=True)
    image = case / 'vendor_kernel_boot.img'
    image.write_bytes(b'test-image')
    first = (
        entry(
            'lib/modules/test/modules.dep',
            b'  # comment\n'
            b'a/eh.ko: b/pkvm-s2mpu-v9.ko\n'
            b'b/pkvm-s2mpu-v9.ko: c/phy.ko\n'
            b'c/phy.ko:\n'
            b'd/gsa.ko: e/trusty-ipc.ko\n'
            b'e/trusty-ipc.ko:\n'
            b'f/later.ko:\n',
        )
        + entry('TRAILER!!!', b'')
    )
    first += b'\0' * ((-len(first)) % 512)
    second = (
        entry(
            'lib/modules/test/modules.load',
            b'# comment\n'
            b'a/eh.ko\n'
            b'd/gsa.ko\n'
            b'c/phy.ko\n'
            b'b/pkvm-s2mpu-v9.ko\n'
            b'e/trusty-ipc.ko\n'
            b'f/later.ko\n',
        )
        + entry(
            'lib/modules/test/modules.softdep',
            b'# Soft dependencies extracted from modules themselves.\n'
            b'softdep gsa pre: pkvm-s2mpu\n'
            b'softdep later pre: pkvm-s2mpu-v9\n',
        )
        + entry(
            'lib/modules/test/modules.alias',
            b'# comment\n'
            b'alias of:N*T*Cgoogle,s2mpu-v9 pkvm_s2mpu_v9\n'
            b'alias platform:s2mpg14 Power key s2mpg14_key\n'
            + alias_extra.encode(),
        )
        + entry('TRAILER!!!', b'')
    )
    derived = case / 'derived.cpio'
    derived.write_bytes(first + second)
    report = {
        'archives': {
            'boot_ramdisk_image': {
                'details': {
                    'image_sha256': digest(image),
                    'fragments': [{'cpio_sha256': digest(derived)}],
                },
            },
            'boot_ramdisk_derived_cpio': {'path': str(derived)},
        },
    }
    (inventory / 'kmi/kmi-archives.json').write_text(json.dumps(report))
    return image, inventory, derived


def run(image, inventory):
    return subprocess.run(
        [
            sys.executable,
            str(script),
            '--image',
            str(image),
            '--inventory',
            str(inventory),
            '--target',
            'pkvm-s2mpu-v9',
            '--consumer',
            'gsa',
        ],
        capture_output=True,
        text=True,
    )


image, inventory, derived = make_case('baseline')
result = run(image, inventory)
assert result.returncode == 0, result.stderr
report = json.loads(result.stdout)
assert report['input_image_match'] is True
assert report['derived_cpio_byte_match'] is True
assert report['consumer_load_line'] == 3, report
assert report['target_load_line'] == 5, report
assert report['consumer_hard_dependencies'] == ['trusty_ipc']
assert report['early_reverse_consumers_before_consumer'] == [
    {'module': 'eh', 'load_line': 2},
]
assert report['direct_target_softdeps'] == [
    {'module': 'later', 'state': 'pre:', 'token': 'pkvm-s2mpu-v9', 'load_line': 7},
]
assert report['consumer_softdeps'][0]['canonical_target'] == 'pkvm_s2mpu'
assert report['consumer_softdeps'][0]['target_in_modules_dep'] is False
assert report['consumer_softdeps'][0]['alias_matches'] == []
assert report['skipped_alias_count'] == 1
assert report['skipped_alias_samples'] == [
    {
        'line': 'alias platform:s2mpg14 Power key s2mpg14_key',
        'reason': 'pinned parser expects three tokens, got 5',
    },
]

namespace = runpy.run_path(str(script))
alias_image, alias_inventory, _ = make_case(
    'alias',
    'alias pkvm-s2mpu pkvm_s2mpu_legacy\n',
)
alias_report = namespace['analyze'](alias_image, alias_inventory, 'pkvm_s2mpu_v9', 'gsa')
assert alias_report['consumer_softdeps'][0]['alias_matches'] == [
    {'pattern': 'pkvm-s2mpu', 'module': 'pkvm_s2mpu_legacy'},
]

image.write_bytes(b'changed-image')
result = run(image, inventory)
assert result.returncode == 1
assert 'image differs from inventory input' in result.stderr
image.write_bytes(b'test-image')
derived.write_bytes(b'changed-cpio')
result = run(image, inventory)
assert result.returncode == 1
assert 'derived CPIO differs from fresh image fragment' in result.stderr

print('Module load-order analysis tests passed')
PY
