#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

python3 - "${REPO_ROOT}" "${TEST_ROOT}" <<'PY'
import hashlib
import json
import shutil
import subprocess
import sys
from pathlib import Path

repo = Path(sys.argv[1])
root = Path(sys.argv[2])
script = repo / 'scripts/dtbo_driver_inventory.py'
release = '6.1.124-test'
dist = root / 'dist'
inventory = root / 'inventory'
source = root / 'source'
work = root / 'work'
for path in (dist, inventory / 'dtbo', inventory / 'kmi', source, work):
    path.mkdir(parents=True, exist_ok=True)
for tool in ('debugfs', 'mkfs.ext2'):
    assert shutil.which(tool), f'{tool} is required for this test'


def entry(name, data, mode=0o100644):
    encoded = name.encode() + b'\0'
    fields = [0, mode, 0, 0, 1, 0, len(data), 0, 0, 0, 0, len(encoded), 0]
    value = b'070701' + b''.join(f'{field:08x}'.encode() for field in fields) + encoded
    value += b'\0' * ((-len(value)) % 4) + data
    value += b'\0' * ((-len(value)) % 4)
    return value


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def make_ext_image(name, alias_text):
    image = dist / name
    subprocess.run(
        ['mkfs.ext2', '-q', '-F', '-b', '1024', str(image), '1024'],
        check=True, capture_output=True,
    )
    for directory in ('/lib', '/lib/modules', f'/lib/modules/{release}'):
        result = subprocess.run(
            ['debugfs', '-w', '-R', f'mkdir {directory}', str(image)],
            capture_output=True,
        )
        assert result.returncode == 0, result.stderr
    alias_file = root / f'{name}.alias'
    alias_file.write_text(alias_text)
    result = subprocess.run(
        [
            'debugfs', '-w', '-R',
            f'write {alias_file} /lib/modules/{release}/modules.alias',
            str(image),
        ],
        capture_output=True,
    )
    assert result.returncode == 0, result.stderr
    return image


boot = dist / 'vendor_kernel_boot.img'
boot.write_bytes(b'synthetic-boot')
boot_alias = (
    b'# comment\n'
    b'alias of:N*T*Cgoogle,foo foo_driver\n'
    b'alias of:N*T*Cgoogle,barC* bar_driver\n'
    b'alias platform:s2mpg14 Power key s2mpg14_key\n'
)
payload = (
    entry(f'lib/modules/{release}/modules.alias', boot_alias)
    + entry('TRAILER!!!', b'')
)
derived = root / 'derived.cpio'
derived.write_bytes(payload)
(inventory / 'kmi/kmi-archives.json').write_text(json.dumps({
    'archives': {
        'boot_ramdisk_image': {
            'details': {
                'image_sha256': digest(boot),
                'fragments': [{'cpio_sha256': digest(derived)}],
            },
        },
        'boot_ramdisk_derived_cpio': {'path': str(derived)},
    },
}))
make_ext_image('system_dlkm.img', 'alias of:N*T*Cgoogle,system system_driver\n')
make_ext_image(
    'vendor_dlkm.img',
    'alias of:N*T*Cgoogle,vendor vendor_driver\n'
    'alias of:N*T*Cgoogle,bigsurf bigsurf_driver\n',
)
for module in ('foo_driver', 'bar_driver', 'system_driver', 'vendor_driver', 'bigsurf_driver'):
    path = dist / 'extra' / f'{module}.ko'
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(b'')

base_values = [
    'google,zuma', 'google,foo', 'google,builtin', 'google,reserved',
    'google,macro', 'google,other', 'samsung,s6e3hc3',
]
overlay_values = ['google,bigsurf', 'google,bar', 'google,system', 'google,vendor']
inputs = set(base_values) | set(overlay_values)
merged = inputs - {'google,zuma', 'samsung,s6e3hc3'}
(inventory / 'dtbo/dtbo-merge.json').write_text(json.dumps({
    'overlay_dts_inventory': {'compatible_values': overlay_values},
    'results': [{
        'base': {'index': 0},
        'base_dts_inventory': {'compatible_values': base_values},
        'dts_inventory': {'compatible_values': sorted(merged)},
    }],
}))

(source / 'drivers/misc').mkdir(parents=True)
(source / 'drivers/misc/aaa.c').write_text(
    '\n'.join(f'const char *text_{index} = "google,builtin";' for index in range(12)) + '\n'
)
(source / 'drivers/misc/builtin.c').write_text(
    '/* unmatched " in block comment */\n'
    '// unmatched " in line comment\n'
    "const char quote = '\"';\n"
    'static const struct of_device_id matches[] = {\n'
    '    { },\n'
    '    { },\n'
    '    { },\n'
    '    { },\n'
    '    { .compatible = "google,builtin" },\n'
    '};\n'
)
(source / 'drivers/misc/reserved.c').write_text(
    'RESERVEDMEM_OF_DECLARE(google_reserved, "google,reserved", setup);\n'
)
(source / 'drivers/misc/panel.c').write_text(
    'static const struct of_device_id matches[] = {\n'
    '    { .compatible = "samsung,s6e3hc3" },\n'
    '};\n'
)
(source / 'drivers/misc/other.c').write_text('const char *text = "google,other";\n')
(source / 'drivers/misc/macro.c').write_text('const char *text = "google," "macro";\n')
(source / 'out').mkdir()
(source / 'out/generated.c').write_text('const char *text = "google,macro";\n')

output = root / 'output/driver-inventory.json'
command = [
    sys.executable,
    str(script),
    '--dist', str(dist),
    '--inventory', str(inventory),
    '--source-root', str(source),
    '--output', str(output),
    '--work', str(work),
]
result = subprocess.run(command, capture_output=True, text=True)
assert result.returncode == 0, result.stderr
report = json.loads(output.read_text())
assert report['input_union_count'] == 11
assert report['bases'][0]['input_count'] == 11
assert report['bases'][0]['merged_count'] == 9
assert report['bases'][0]['retained_count'] == 9
assert report['bases'][0]['input_not_merged'] == ['google,zuma', 'samsung,s6e3hc3']
assert report['bases'][0]['merged_not_input'] == []
assert report['status_counts'] == {
    'artifact_alias': 5,
    'review_literal': 1,
    'source_candidate': 3,
    'unresolved': 2,
}, report['status_counts']
records = {record['value']: record for record in report['records']}
assert records['google,foo']['status'] == 'artifact_alias'
assert records['google,foo']['alias_matches'][0]['module_paths'] == ['extra/foo_driver.ko']
assert records['google,bar']['status'] == 'artifact_alias'
assert records['google,system']['alias_matches'][0]['image'] == 'system_dlkm'
assert records['google,vendor']['alias_matches'][0]['image'] == 'vendor_dlkm'
assert records['google,bigsurf']['status'] == 'artifact_alias'
assert records['google,builtin']['status'] == 'source_candidate'
assert records['google,builtin']['source_occurrence_count'] == 13
assert [item['context_kind'] for item in records['google,builtin']['source_occurrences']].count('other_literal') == 2
assert any(
    item['context_kind'] == 'of_match_table'
    and item['path'] == 'drivers/misc/builtin.c'
    and item['line'] == 9
    for item in records['google,builtin']['source_occurrences']
)
assert records['google,reserved']['status'] == 'source_candidate'
assert records['google,reserved']['source_occurrences'][0]['context_kind'] == 'reserved_memory'
assert records['samsung,s6e3hc3']['status'] == 'source_candidate'
assert records['samsung,s6e3hc3']['merged_presence'] == {'0': False}
assert records['google,other']['status'] == 'review_literal'
assert records['google,macro']['status'] == 'unresolved'
assert records['google,macro']['source_occurrence_count'] == 0
assert records['google,zuma']['status'] == 'unresolved'
assert records['google,zuma']['merged_presence'] == {'0': False}
assert report['input_hash_changes'] == []
assert not list(work.iterdir())

boot.write_bytes(b'changed-boot')
result = subprocess.run(command, capture_output=True, text=True)
assert result.returncode == 1
assert 'boot image differs from inventory input' in result.stderr

print('DTBO driver inventory tests passed')
PY
