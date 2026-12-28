#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

python3 - "${REPO_ROOT}" "${TEST_ROOT}" <<'PY'
import hashlib
import json
import os
import runpy
import struct
import subprocess
import sys
import tarfile
from pathlib import Path

repo = Path(sys.argv[1])
root = Path(sys.argv[2])
script = repo / 'scripts/kernel_inventory.py'
inventory = runpy.run_path(str(script))
sample_dts = root / 'string-list.dts'
sample_dts.write_text(r'/ { node { compatible = "one\0two"; }; };')
assert inventory['dts_inventory'](sample_dts)['compatible_values'] == ['one', 'two']
comparison = inventory['compare_compatible_sets'](
    {'base', 'old'}, {'overlay'}, {'base', 'overlay', 'new'},
)
assert comparison['input_union_count'] == 3, comparison
assert comparison['input_values_absent_from_merged'] == ['old'], comparison
assert comparison['merged_values_absent_from_inputs'] == ['new'], comparison
dist = root / 'dist'
bin_dir = root / 'bin'
dist.mkdir()
bin_dir.mkdir()

ELF_HEADER = struct.Struct('<16sHHIQQQIHHHHHH')
ELF_SECTION = struct.Struct('<IIQQQQIIQQ')
ELF_SYMBOL = struct.Struct('<IBBHQQ')
MODVERSION = struct.Struct('<Q56s')


def make_elf(path, vermagic, depends, versions, undefined, import_ns='', softdep=''):
    names = ['', '.modinfo', '__versions', '.symtab', '.strtab', '.shstrtab']
    shstr = b'\0'.join(name.encode() for name in names) + b'\0'
    name_offsets = {}
    offset = 0
    for name in names:
        name_offsets[name] = offset
        offset += len(name.encode()) + 1
    modinfo = f'vermagic={vermagic}\0depends={depends}\0'.encode()
    if import_ns:
        modinfo += f'import_ns={import_ns}\0'.encode()
    if softdep:
        modinfo += f'softdep={softdep}\0'.encode()
    version_data = b''.join(MODVERSION.pack(int(crc, 16), symbol.encode()) for symbol, crc in versions)
    strings = b'\0'
    string_offsets = {}
    for symbol in undefined:
        string_offsets[symbol] = len(strings)
        strings += symbol.encode() + b'\0'
    symbols = [ELF_SYMBOL.pack(0, 0, 0, 0, 0, 0)]
    for symbol in undefined:
        symbols.append(ELF_SYMBOL.pack(string_offsets[symbol], 0x10, 0, 0, 0, 0))
    symtab = b''.join(symbols)
    payloads = [b'', modinfo, version_data, symtab, strings, shstr]
    types = [0, 1, 1, 2, 3, 3]
    links = [0, 0, 0, 4, 0, 0]
    entsizes = [0, 0, 0, ELF_SYMBOL.size, 0, 0]
    ident = b'\x7fELF' + bytes([2, 1, 1]) + bytes(9)
    header_size = ELF_HEADER.size
    cursor = header_size
    offsets = []
    for payload in payloads:
        cursor = (cursor + 7) & ~7
        offsets.append(cursor)
        cursor += len(payload)
    shoff = (cursor + 7) & ~7
    header = ELF_HEADER.pack(
        ident, 1, 183, 1, 0, 0, shoff, 0, header_size, 0, 0,
        ELF_SECTION.size, len(payloads), len(payloads) - 1,
    )
    data = bytearray(header)
    for payload, position in zip(payloads, offsets):
        data.extend(bytes(position - len(data)))
        data.extend(payload)
    data.extend(bytes(shoff - len(data)))
    for index, payload in enumerate(payloads):
        data.extend(ELF_SECTION.pack(
            name_offsets[names[index]], types[index], 0, 0, offsets[index], len(payload),
            links[index], 0, 1, entsizes[index],
        ))
    path.write_bytes(data)


def symvers_line(crc, symbol, provider='vmlinux', namespace=''):
    return f'0x{crc}\t{symbol}\t{provider}\tEXPORT_SYMBOL\t{namespace}\n'


release = '6.1.124-test'
vermagic = f'{release} SMP preempt mod_unload modversions aarch64'
make_elf(
    dist / 'alpha.ko', vermagic, 'beta',
    [
        ('module_layout', '11111111'), ('alpha_dep', '22222222'), ('missing', '33333333'),
        ('namespaced', '88888888'), ('bad_namespaced', '99999999'),
    ],
    ['alpha_dep', 'missing', 'unversioned', 'namespaced', 'bad_namespaced'],
    import_ns='TEST_NS',
    softdep='pre: optional_dep optional_builtin',
)
make_elf(
    dist / 'beta.ko', vermagic, 'missing_dep',
    [('module_layout', '11111111'), ('beta_dep', '55555555'), ('conflict', '66666666'), ('ghost', '44444444')],
    ['module_layout', 'beta_dep', 'conflict'],
)
(dist / 'vmlinux').write_bytes(b'prefix Linux version 6.1.124-test SMP PREEMPT suffix')
base_lines = (
    symvers_line('11111111', 'module_layout')
    + symvers_line('44444444', 'beta_dep')
    + symvers_line('66666666', 'conflict')
    + symvers_line('44444444', 'ghost')
    + symvers_line('88888888', 'namespaced', namespace='TEST_NS')
    + symvers_line('99999999', 'bad_namespaced', namespace='OTHER_NS')
)
mixed_lines = (
    symvers_line('11111111', 'module_layout')
    + symvers_line('44444444', 'beta_dep')
    + symvers_line('77777777', 'conflict')
    + symvers_line('44444444', 'ghost')
)
base_path = bin_dir / 'aosp/kernel_aarch64/Module.symvers'
mixed_path = bin_dir / 'private/devices/google/shusky/kernel/Module.symvers'
base_path.parent.mkdir(parents=True)
mixed_path.parent.mkdir(parents=True)
base_path.write_text(base_lines)
mixed_path.write_text(mixed_lines)
(dist / 'kernel_aarch64_Module.symvers').write_text(base_lines)
(dist / 'vmlinux.symvers').write_text(base_lines)
module_map = bin_dir / 'private/google-modules/beta/Module.symvers'
module_map.parent.mkdir(parents=True)
module_map.write_text(symvers_line('22222222', 'alpha_dep', 'beta'))
for name in ('modules.load', 'vendor_kernel_boot.modules.load', 'system_dlkm.modules.load', 'vendor_dlkm.modules.load'):
    (dist / name).write_text('kernel/alpha.ko\nkernel/beta.ko\n')
(dist / 'modules.builtin').write_text('kernel/optional_builtin.ko\n')


def newc_entry(name, payload, mode=0o100644):
    name_data = name.encode() + b'\0'
    fields = [1, mode, 0, 0, 1, 0, len(payload), 0, 0, 0, 0, len(name_data), 0]
    header = b'070701' + b''.join(f'{value:08x}'.encode() for value in fields)
    result = header + name_data
    result += bytes((-len(result)) % 4)
    result += payload
    result += bytes((-len(result)) % 4)
    return result


cpio = newc_entry('lib/modules/alpha.ko', (dist / 'alpha.ko').read_bytes())
cpio += newc_entry('lib/modules/beta.ko', (dist / 'beta.ko').read_bytes())
cpio += newc_entry('TRAILER!!!', b'', 0)
ramdisk = root / 'ramdisk.cpio'
ramdisk.write_bytes(cpio)
for name in ('system_dlkm_staging_archive.tar.gz', 'vendor_dlkm_staging_archive.tar.gz'):
    with tarfile.open(dist / name, 'w:gz') as archive:
        for module in ('alpha.ko', 'beta.ko'):
            archive.add(dist / module, arcname=f'lib/modules/{module}')

boot_tools = root / 'boot-tools'
boot_tools.mkdir()
(boot_tools / 'unpack_bootimg.py').write_text('''import os
import sys
from pathlib import Path
out = Path(sys.argv[sys.argv.index("--out") + 1])
out.mkdir(parents=True, exist_ok=True)
payload = b"LZ4" + Path(os.environ["FIXTURE_CPIO"]).read_bytes()
(out / "vendor_ramdisk00").write_bytes(payload)
''')
lz4 = root / 'lz4'
lz4.write_text('#!/usr/bin/env bash\nset -euo pipefail\ntail -c +4\n')
lz4.chmod(0o755)
(dist / 'vendor_kernel_boot.img').write_bytes(b'mock vendor boot')
for name in ('system_dlkm.img', 'vendor_dlkm.img'):
    data = bytearray(1082)
    data[1080:1082] = b'\x53\xef'
    (dist / name).write_bytes(data)
mock_bin = root / 'mock-bin'
mock_bin.mkdir()
debugfs = mock_bin / 'debugfs'
debugfs.write_text('''#!/usr/bin/env bash
set -euo pipefail
[[ "$1" == "-R" ]]
command=$2
root=${command#rdump / }
mkdir -p "$root/lib/modules"
cp "$FIXTURE_DIST/alpha.ko" "$root/lib/modules/alpha.ko"
cp "$FIXTURE_DIST/beta.ko" "$root/lib/modules/beta.ko"
''')
debugfs.chmod(0o755)
environment = os.environ.copy()
environment['FIXTURE_CPIO'] = str(ramdisk)
environment['FIXTURE_DIST'] = str(dist)
environment['PATH'] = f'{mock_bin}:{environment["PATH"]}'

output = root / 'kmi-output'
result = subprocess.run([
    sys.executable, str(script), 'kmi', '--dist', str(dist), '--bazel-bin', str(bin_dir),
    '--ramdisk-cpio', str(ramdisk), '--boot-tools', str(boot_tools), '--lz4', str(lz4),
    '--output', str(output),
], capture_output=True, text=True, env=environment)
if result.returncode:
    print(result.stdout)
    print(result.stderr, file=sys.stderr)
    raise SystemExit('KMI fixture failed')
summary = json.loads((output / 'kmi-summary.json').read_text())
assert summary['module_files'] == 2, summary
assert summary['parsed_modules'] == 2, summary
assert summary['status_counts'] == {
    'conflicting_crcs': 1,
    'crc_mismatch': 1,
    'missing_provider': 1,
    'ok': 6,
}, summary['status_counts']
assert summary['vermagic_mismatches'] == [], summary['vermagic_mismatches']
assert len(summary['dependency_issues']) == 1, summary['dependency_issues']
assert len(summary['softdep_review']) == 2, summary['softdep_review']
assert summary['softdep_status_counts'] == {
    'optional_softdep_listed_in_modules_builtin': 1,
    'optional_softdep_not_in_dist_or_modules_builtin': 1,
}, summary['softdep_status_counts']
assert summary['builtin_errors'] == [], summary['builtin_errors']
assert summary['modpost_synthesized_version_symbols'] == ['module_layout'], summary
assert summary['versioned_not_undefined'] == [{'module': 'beta.ko', 'symbols': ['ghost']}], summary['versioned_not_undefined']
assert len(summary['namespace_issues']) == 1, summary['namespace_issues']
assert summary['namespace_issues'][0]['symbol'] == 'bad_namespaced', summary['namespace_issues']
assert summary['map_conflict_count'] >= 1, summary['map_conflict_count']
assert summary['issue_record_count'] == 4, summary['issue_record_count']
assert len((output / 'kmi-issues.jsonl').read_text().splitlines()) == 4
assert all(not item['missing_from_dist'] for item in summary['load_lists'].values()), summary['load_lists']
archives = json.loads((output / 'kmi-archives.json').read_text())['archives']
assert len(archives) == 6, archives
assert all(not item['hash_mismatches'] and not item['errors'] for item in archives.values()), archives
assert archives['boot_ramdisk_image']['source_type'] == 'fresh read-only vendor_kernel_boot extraction', archives
assert archives['system_dlkm_image']['source_type'] == 'fresh read-only debugfs extraction', archives
assert archives['vendor_dlkm_image']['source_type'] == 'fresh read-only debugfs extraction', archives
assert summary['archive_error_count'] == 0, summary
assert summary['archive_hash_mismatch_count'] == 0, summary
assert summary['input_hash_changes'] == [], summary['input_hash_changes']
records = [json.loads(line) for line in (output / 'kmi-records.jsonl').read_text().splitlines()]
conflict_row = next(row for row in records if row['symbol'] == 'conflict')
assert conflict_row['base_kernel_map_status'] == 'ok', conflict_row
assert conflict_row['mixed_kernel_map_status'] == 'crc_mismatch', conflict_row
assert any(row['symbol'] == 'unversioned' for row in records) is False
modules = json.loads((output / 'kmi-modules.json').read_text())
assert any('unversioned' in module['undefined'] for module in modules), modules

FDT_HEADER = struct.Struct('>10I')


def make_fdt(path, size, marker):
    header = FDT_HEADER.pack(0xd00dfeed, size, 40, 0, 0, 17, 16, 0, 0, size - 40)
    path.write_bytes(header + bytes([marker]) * (size - FDT_HEADER.size))


dtbo_dist = root / 'dtbo-dist'
tools = root / 'tools'
dtbo_dist.mkdir()
tools.mkdir()
make_fdt(dtbo_dist / 'zuma-a0-foplp.dtb', 64, 1)
make_fdt(dtbo_dist / 'zuma-b0-foplp.dtb', 80, 2)
(dtbo_dist / 'dtb.img').write_bytes(
    (dtbo_dist / 'zuma-a0-foplp.dtb').read_bytes()
    + (dtbo_dist / 'zuma-b0-foplp.dtb').read_bytes()
)
make_fdt(dtbo_dist / 'zuma-shiba-mp.dtbo', 64, 3)
ufdt = tools / 'ufdt_apply_overlay'
ufdt.write_text('''#!/usr/bin/env bash
set -euo pipefail
if [[ "${1:-}" == "--help" ]]; then
    printf 'Usage: ufdt_apply_overlay base.dtb overlay.dtbo output.dtb\\n'
    exit 0
fi
[[ "$#" == 3 ]]
cp "$1" "$3"
''')
dtc = tools / 'dtc'
dtc.write_text('''#!/usr/bin/env bash
set -euo pipefail
out=
while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == "-o" ]]; then
        out=$2
        shift 2
    else
        shift
    fi
done
[[ -n "$out" ]]
cat >"$out" <<'EOF'
/dts-v1/;
/ {
    compatible = "google,ZUMA SHIBA\\0google,ZUMA";
    lwis,iommu-best-fit-algo;
    iommu-max-align-shift = <0x08>;
};
EOF
''')
ufdt.chmod(0o755)
dtc.chmod(0o755)
dtbo_output = root / 'dtbo-output'
result = subprocess.run([
    sys.executable, str(script), 'dtbo', '--dist', str(dtbo_dist), '--tools', str(tools),
    '--output', str(dtbo_output),
], capture_output=True, text=True)
if result.returncode:
    print(result.stdout)
    print(result.stderr, file=sys.stderr)
    raise SystemExit('DTBO preflight fixture failed')
preflight = json.loads((dtbo_output / 'dtbo-merge.json').read_text())
assert preflight['apply_overlays'] is False, preflight
assert preflight['results'] == [], preflight
assert preflight['input_hash_changes'] == [], preflight['input_hash_changes']
assert len(preflight['base_pieces']) == 2, preflight
result = subprocess.run([
    sys.executable, str(script), 'dtbo', '--dist', str(dtbo_dist), '--tools', str(tools),
    '--apply-overlays', '--output', str(dtbo_output),
], capture_output=True, text=True)
if result.returncode:
    print(result.stdout)
    print(result.stderr, file=sys.stderr)
    raise SystemExit('DTBO fixture failed')
report = json.loads((dtbo_output / 'dtbo-merge.json').read_text())
assert report['apply_overlays'] is True, report
assert report['input_hash_changes'] == [], report['input_hash_changes']
assert len(report['base_pieces']) == 2, report
assert report['base_pieces'][0]['named_matches'] == ['zuma-a0-foplp.dtb'], report['base_pieces']
assert report['base_pieces'][1]['named_matches'] == ['zuma-b0-foplp.dtb'], report['base_pieces']
assert all(item['apply_returncode'] == 0 and item['dtc_returncode'] == 0 for item in report['results']), report['results']
assert all(item['dts_inventory']['compatible_count'] == 2 for item in report['results']), report['results']
assert report['overlay_decompilation']['returncode'] == 0, report['overlay_decompilation']
assert report['overlay_dts_inventory']['compatible_count'] == 2, report['overlay_dts_inventory']
assert all(item['base_dts_inventory']['compatible_count'] == 2 for item in report['results']), report['results']
assert all(item['compatible_comparison']['input_union_count'] == 2 for item in report['results']), report['results']
assert all(not item['compatible_comparison']['input_values_absent_from_merged'] for item in report['results']), report['results']
assert all(not item['compatible_comparison']['merged_values_absent_from_inputs'] for item in report['results']), report['results']
assert all('iommu-max-align-shift' in item['dts_inventory']['property_hits'] for item in report['results']), report['results']
assert 'Usage:' in report['ufdt_help'], report['ufdt_help']

def make_root_fdt(path, board_id, board_rev, compatible, include_selection=True):
    names = ['compatible', 'board_id', 'board_rev']
    strings = b''
    name_offsets = {}
    for name in names:
        name_offsets[name] = len(strings)
        strings += name.encode() + b'\0'

    def aligned(value):
        return value + bytes((-len(value)) % 4)

    def begin_node(name):
        return struct.pack('>I', 1) + aligned(name.encode() + b'\0')

    def prop(name, value):
        return (
            struct.pack('>III', 3, len(value), name_offsets[name])
            + aligned(value)
        )

    compatible_data = b'\0'.join(value.encode() for value in compatible) + b'\0'
    root_properties = [prop('compatible', compatible_data)]
    if include_selection:
        root_properties.extend([
            prop('board_id', struct.pack('>I', board_id)),
            prop('board_rev', struct.pack('>I', board_rev)),
        ])
    structure = b''.join([
        begin_node(''),
        *root_properties,
        begin_node('child'),
        prop('board_id', struct.pack('>I', 0xdeadbeef)),
        struct.pack('>I', 2),
        struct.pack('>I', 2),
        struct.pack('>I', 9),
    ])
    struct_offset = FDT_HEADER.size + 16
    strings_offset = struct_offset + len(structure)
    total_size = strings_offset + len(strings)
    header = FDT_HEADER.pack(
        0xd00dfeed, total_size, struct_offset, strings_offset,
        FDT_HEADER.size, 17, 16, 0, len(strings), len(structure),
    )
    data = header + bytes(16) + structure + strings
    assert len(data) == total_size
    path.write_bytes(data)
    return data


def make_container(path, entries):
    table_end = 32 + 32 * len(entries)
    offset = table_end
    encoded_entries = []
    payloads = []
    for payload, entry_id, revision, custom in entries:
        encoded_entries.append(struct.pack(
            '>8I', len(payload), offset, entry_id, revision, *custom,
        ))
        payloads.append(payload)
        offset += len(payload)
    header = struct.pack(
        '>8I', 0xd7b7ab1e, offset, 32, 32, len(entries), 32, 2048, 0,
    )
    data = header + b''.join(encoded_entries) + b''.join(payloads)
    path.write_bytes(data)
    return data


container_dist = root / 'container-dist'
container_dist.mkdir()
base0 = make_root_fdt(container_dist / 'base-a.dtb', 0x100, 0x200, ['google,base-a'])
base1 = make_root_fdt(container_dist / 'base-b.dtb', 0x100, 0x201, ['google,base-b'])
(container_dist / 'dtb.img').write_bytes(base0 + base1)
overlay_data = make_root_fdt(
    container_dist / 'overlay.dtbo', 0x100, 0x200, ['google,overlay'],
)
other_data = make_root_fdt(container_dist / 'other.dtbo', 1, 1, ['google,other'])
container_data = make_container(container_dist / 'dtbo.img', [
    (other_data, 1, 1, [0, 0, 0, 0]),
    (overlay_data, 0x100, 0x200, [0xabc, 2, 3, 4]),
])
container_merge = root / 'container-merge.json'
container_merge.write_text(json.dumps({
    'overlay': str(container_dist / 'overlay.dtbo'),
    'overlay_sha256': hashlib.sha256(overlay_data).hexdigest(),
    'dtb_image': str(container_dist / 'dtb.img'),
    'dtb_image_sha256': hashlib.sha256(base0 + base1).hexdigest(),
    'base_pieces': [
        {
            'index': 0, 'offset': 0, 'size': len(base0),
            'sha256': hashlib.sha256(base0).hexdigest(),
            'path': str(container_dist / 'base-a.dtb'),
            'named_matches': ['base-a.dtb'],
        },
        {
            'index': 1, 'offset': len(base0), 'size': len(base1),
            'sha256': hashlib.sha256(base1).hexdigest(),
            'path': str(container_dist / 'base-b.dtb'),
            'named_matches': ['base-b.dtb'],
        },
    ],
}))
container_output = root / 'container-output/report.json'
container_command = [
    sys.executable, str(script), 'dtbo-container',
    '--image', str(container_dist / 'dtbo.img'),
    '--merge-report', str(container_merge),
    '--expect-entries', '2', '--require-overlay-selection-match',
    '--output', str(container_output),
]
before_hashes = {
    path: hashlib.sha256(path.read_bytes()).hexdigest()
    for path in (container_dist / 'dtbo.img', container_merge)
}
result = subprocess.run(container_command, capture_output=True, text=True)
assert result.returncode == 0, (result.stdout, result.stderr)
container_report = json.loads(container_output.read_text())
assert container_report['header']['dt_entry_count'] == 2, container_report
assert container_report['layout_contiguous'] is True, container_report
assert container_report['gaps'] == [], container_report
assert container_report['entries'][1]['offset'] % 4 != 0, container_report
assert container_report['entries'][1]['offset_4byte_aligned'] is False, container_report
assert container_report['overlay_match_indices'] == [1], container_report
assert container_report['overlay_byte_match'] is True, container_report
assert container_report['overlay_root_selection_match'] == {
    'id_matches_root_board_id': True,
    'rev_matches_root_board_rev': True,
}, container_report
assert container_report['base_image_byte_match'] is True, container_report
assert container_report['base_selection_metadata_complete'] is True, container_report
assert container_report['base_id_rev_match_indices'] == [0], container_report
assert container_report['base_selection_status'] == 'static_id_rev_matches_only', container_report
assert container_report['input_hash_changes'] == [], container_report
assert container_report['entries'][1]['custom'] == [0xabc, 2, 3, 4], container_report
assert container_report['entries'][1]['root']['board_id'] == 0x100, container_report
assert container_report['entries'][1]['root']['compatible'] == ['google,overlay'], container_report
assert container_report['base_pieces'][0]['named_matches'] == ['base-a.dtb'], container_report
for path, expected in before_hashes.items():
    assert hashlib.sha256(path.read_bytes()).hexdigest() == expected, path

analysis_a = make_root_fdt(
    container_dist / 'analysis-a.dtb', 0, 0, ['google,zuma'], include_selection=False,
)
analysis_b = make_root_fdt(
    container_dist / 'analysis-b.dtb', 0, 0, ['google,zuma'], include_selection=False,
)
(container_dist / 'analysis-dtb.img').write_bytes(analysis_a + analysis_b)
analysis_merge = root / 'analysis-merge.json'
analysis_merge.write_text(json.dumps({
    'overlay': str(container_dist / 'overlay.dtbo'),
    'overlay_sha256': hashlib.sha256(overlay_data).hexdigest(),
    'dtb_image': str(container_dist / 'analysis-dtb.img'),
    'dtb_image_sha256': hashlib.sha256(analysis_a + analysis_b).hexdigest(),
    'base_pieces': [
        {
            'index': 0, 'offset': 0, 'size': len(analysis_a),
            'sha256': hashlib.sha256(analysis_a).hexdigest(),
            'path': str(container_dist / 'analysis-a.dtb'),
            'named_matches': ['analysis-a.dtb'],
        },
        {
            'index': 1, 'offset': len(analysis_a), 'size': len(analysis_b),
            'sha256': hashlib.sha256(analysis_b).hexdigest(),
            'path': str(container_dist / 'analysis-b.dtb'),
            'named_matches': ['analysis-b.dtb'],
        },
    ],
}))
analysis_output = root / 'analysis-output/report.json'
result = subprocess.run([
    sys.executable, str(script), 'dtbo-container',
    '--image', str(container_dist / 'dtbo.img'),
    '--merge-report', str(analysis_merge),
    '--require-overlay-selection-match', '--output', str(analysis_output),
], capture_output=True, text=True)
assert result.returncode == 0, (result.stdout, result.stderr)
analysis_report = json.loads(analysis_output.read_text())
assert analysis_report['overlay_root_selection_match'] == {
    'id_matches_root_board_id': True,
    'rev_matches_root_board_rev': True,
}, analysis_report
assert analysis_report['base_selection_metadata_complete'] is False, analysis_report
assert analysis_report['base_id_rev_match_indices'] == [], analysis_report
assert analysis_report['base_selection_status'] == 'unproven_base_roots_lack_selection_metadata', analysis_report
assert analysis_report['base_pieces'][0]['root']['board_id'] is None, analysis_report


def expect_container_failure(image, merge, output, needle, extra=()):
    result = subprocess.run([
        sys.executable, str(script), 'dtbo-container',
        '--image', str(image), '--merge-report', str(merge),
        '--output', str(output), *extra,
    ], capture_output=True, text=True)
    assert result.returncode != 0, (result.stdout, result.stderr)
    assert needle in result.stderr, (needle, result.stdout, result.stderr)


bad_magic = bytearray(container_data)
bad_magic[0] ^= 1
(container_dist / 'bad-magic.img').write_bytes(bad_magic)
expect_container_failure(
    container_dist / 'bad-magic.img', container_merge,
    root / 'bad-magic-output.json', 'invalid DT table magic',
)
bad_total = bytearray(container_data)
struct.pack_into('>I', bad_total, 4, len(container_data) + 1)
(container_dist / 'bad-total.img').write_bytes(bad_total)
expect_container_failure(
    container_dist / 'bad-total.img', container_merge,
    root / 'bad-total-output.json', 'does not match file size',
)
bad_overlap = bytearray(container_data)
first_offset = struct.unpack_from('>I', bad_overlap, 32 + 4)[0]
struct.pack_into('>I', bad_overlap, 32 + 32 + 4, first_offset)
(container_dist / 'bad-overlap.img').write_bytes(bad_overlap)
expect_container_failure(
    container_dist / 'bad-overlap.img', container_merge,
    root / 'bad-overlap-output.json', 'overlaps',
)
bad_fdt = bytearray(container_data)
second_offset = struct.unpack_from('>I', bad_fdt, 32 + 32 + 4)[0]
struct.pack_into('>I', bad_fdt, second_offset + 4, len(overlay_data) + 4)
(container_dist / 'bad-fdt.img').write_bytes(bad_fdt)
expect_container_failure(
    container_dist / 'bad-fdt.img', container_merge,
    root / 'bad-fdt-output.json', 'totalsize',
)
bad_merge = root / 'bad-overlay-merge.json'
bad_merge_data = json.loads(container_merge.read_text())
bad_merge_data['overlay_sha256'] = '0' * 64
bad_merge.write_text(json.dumps(bad_merge_data))
expect_container_failure(
    container_dist / 'dtbo.img', bad_merge,
    root / 'bad-overlay-output.json', 'overlay hash differs',
)
unmatched_merge = root / 'unmatched-overlay-merge.json'
unmatched_merge_data = json.loads(container_merge.read_text())
unmatched_merge_data['overlay'] = str(container_dist / 'base-a.dtb')
unmatched_merge_data['overlay_sha256'] = hashlib.sha256(base0).hexdigest()
unmatched_merge.write_text(json.dumps(unmatched_merge_data))
expect_container_failure(
    container_dist / 'dtbo.img', unmatched_merge,
    root / 'unmatched-overlay-output.json', 'expected exactly one container payload',
)
bad_overlay_selection = bytearray(container_data)
struct.pack_into('>II', bad_overlay_selection, 32 + 32 + 8, 0x999, 0x999)
(container_dist / 'bad-overlay-selection.img').write_bytes(bad_overlay_selection)
expect_container_failure(
    container_dist / 'bad-overlay-selection.img', container_merge,
    root / 'bad-overlay-selection-output.json',
    'overlay entry id/rev do not match root board_id/board_rev',
    ('--require-overlay-selection-match',),
)
expect_container_failure(
    container_dist / 'dtbo.img', container_merge,
    container_dist / 'forbidden-output.json', 'inside the verified dist',
)

bad_dist = root / 'bad-dtbo-dist'
bad_dist.mkdir()
for path in dtbo_dist.iterdir():
    if path.is_file():
        (bad_dist / path.name).write_bytes(path.read_bytes())
with (bad_dist / 'dtb.img').open('ab') as handle:
    handle.write(b'X')
result = subprocess.run([
    sys.executable, str(script), 'dtbo', '--dist', str(bad_dist), '--tools', str(tools),
    '--output', str(root / 'bad-dtbo-output'),
], capture_output=True, text=True)
assert result.returncode != 0, result
print('Kernel inventory tests passed')
PY
