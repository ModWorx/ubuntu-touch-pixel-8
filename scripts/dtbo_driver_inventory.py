#!/usr/bin/env python3
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path, PurePosixPath

sys.dont_write_bytecode = True

import module_load_order as load_order

SOURCE_SUFFIXES = {'.c', '.h', '.cc', '.cpp', '.s'}
EXCLUDED_DIRS = {
    '.git', 'out', 'prebuilts', 'build', 'tools', 'scripts', 'Documentation',
    'docs', 'samples', 'bazel-out', 'bazel-bin', 'bazel-testlogs',
}


def c_string_literals(text):
    state = 'code'
    position = 0
    start = 0
    while position < len(text):
        char = text[position]
        following = text[position + 1] if position + 1 < len(text) else ''
        if state == 'code':
            if char == '/' and following == '/':
                state = 'line_comment'
                position += 2
            elif char == '/' and following == '*':
                state = 'block_comment'
                position += 2
            elif char == '"':
                state = 'string'
                start = position + 1
                position += 1
            elif char == "'":
                state = 'character'
                position += 1
            else:
                position += 1
        elif state == 'line_comment':
            if char == '\n':
                state = 'code'
            position += 1
        elif state == 'block_comment':
            if char == '*' and following == '/':
                state = 'code'
                position += 2
            else:
                position += 1
        elif state == 'string':
            if char == '\\':
                position += 2
            elif char == '"':
                yield start, text[start:position]
                state = 'code'
                position += 1
            elif char == '\n':
                state = 'code'
                position += 1
            else:
                position += 1
        else:
            if char == '\\':
                position += 2
            elif char == "'" or char == '\n':
                state = 'code'
                position += 1
            else:
                position += 1


def canonical_module(value):
    return load_order.canonical_module(value)


def read_json(path):
    return json.loads(path.read_text())


def boot_metadata(dist, inventory):
    image = dist / 'vendor_kernel_boot.img'
    archive_report = read_json(inventory / 'kmi/kmi-archives.json')
    details = archive_report['archives']['boot_ramdisk_image']['details']
    fragments = details['fragments']
    load_order.require(
        load_order.sha256_file(image) == details['image_sha256'],
        'boot image differs from inventory input',
    )
    load_order.require(len(fragments) == 1, f'expected one fresh fragment, got {len(fragments)}')
    derived = Path(archive_report['archives']['boot_ramdisk_derived_cpio']['path'])
    load_order.require(
        load_order.sha256_file(derived) == fragments[0]['cpio_sha256'],
        'derived CPIO differs from fresh boot image fragment',
    )
    files = load_order.read_newc(derived.read_bytes())
    alias_entries = [
        (name, data) for name, data in files.items()
        if PurePosixPath(name).name == 'modules.alias'
    ]
    load_order.require(len(alias_entries) == 1, f'expected one boot modules.alias, got {len(alias_entries)}')
    name, payload = alias_entries[0]
    release = PurePosixPath(name).parent.name
    load_order.require(
        re.fullmatch(r'[A-Za-z0-9._-]+', release) is not None,
        f'invalid kernel release in boot modules.alias path: {release!r}',
    )
    return payload.decode('utf-8'), release, {
        'input_image_match': True,
        'derived_cpio_byte_match': True,
        'image_sha256': load_order.sha256_file(image),
    }


def raw_image(image, temporary):
    with image.open('rb') as handle:
        handle.seek(1080)
        magic = handle.read(2)
    if magic == b'\x53\xef':
        return image
    simg2img = shutil.which('simg2img')
    load_order.require(simg2img is not None, f'simg2img required for sparse image: {image}')
    raw = temporary / f'{image.name}.raw'
    result = subprocess.run(
        [simg2img, str(image), str(raw)], capture_output=True, text=True, timeout=180,
    )
    load_order.require(result.returncode == 0, f'simg2img failed for {image}: {result.stderr[-1000:]}')
    return raw


def debugfs_cat(image, path, work):
    debugfs = shutil.which('debugfs')
    load_order.require(debugfs is not None, 'debugfs is required for DLKM metadata')
    with tempfile.TemporaryDirectory(prefix='dtbo-driver-', dir=work) as temporary_name:
        temporary = Path(temporary_name)
        raw = raw_image(image, temporary)
        result = subprocess.run(
            [debugfs, '-R', f'cat {path}', str(raw)],
            capture_output=True,
            timeout=120,
        )
        error = result.stderr.decode('utf-8', 'replace')
        load_order.require(
            result.returncode == 0 and bool(result.stdout) and 'File not found' not in error,
            f'could not read {path} from {image}: {error[-1000:]}',
        )
        return result.stdout.decode('utf-8')


def parse_aliases(text, image):
    records = []
    for line in load_order.data_lines(text):
        parts = line.rsplit(None, 1)
        load_order.require(len(parts) == 2 and parts[0].startswith('alias '), f'invalid alias line in {image}: {line}')
        records.append({
            'image': image,
            'pattern': parts[0][len('alias '):],
            'module': parts[1],
            'canonical_module': canonical_module(parts[1]),
        })
    return records


def alias_matches(value, aliases):
    matches = []
    needle = f'C{value}'
    for alias in aliases:
        pattern = alias['pattern']
        if not pattern.startswith('of:'):
            continue
        start = pattern.find(needle)
        while start >= 0:
            end = start + len(needle)
            if end == len(pattern) or pattern[end] == '*' or pattern[end:end + 2] == 'C*':
                matches.append(alias)
                break
            start = pattern.find(needle, start + 1)
    return matches


def module_paths(dist):
    result = {}
    for path in dist.rglob('*.ko'):
        if path.is_file() and not path.is_symlink():
            result.setdefault(canonical_module(path.name), []).append(path.relative_to(dist).as_posix())
    return {name: sorted(paths) for name, paths in result.items()}


def source_candidates(values, source_root):
    remaining = set(values)
    occurrences = {value: [] for value in values}
    counts = Counter()
    kind_counts = {value: Counter() for value in values}
    kind_limits = {
        'of_match_table': 4,
        'reserved_memory': 4,
        'compatible_api': 4,
        'other_literal': 2,
    }
    if not remaining:
        return occurrences, counts
    for directory, dirnames, filenames in os.walk(source_root, followlinks=False):
        dirnames[:] = sorted(
            name for name in dirnames
            if name not in EXCLUDED_DIRS and not name.startswith('bazel-')
        )
        for filename in sorted(filenames):
            path = Path(directory) / filename
            if path.suffix.lower() not in SOURCE_SUFFIXES or path.is_symlink() or not path.is_file():
                continue
            try:
                if path.stat().st_size > 8 * 1024 * 1024:
                    continue
                text = path.read_text(errors='replace')
            except OSError:
                continue
            lines = text.splitlines()
            for start, literal in c_string_literals(text):
                for value in literal.split(r'\0'):
                    if value not in remaining:
                        continue
                    counts[value] += 1
                    line = text.count('\n', 0, start) + 1
                    context = '\n'.join(lines[max(0, line - 6):line + 5])
                    if 'RESERVEDMEM_OF_DECLARE' in context:
                        kind = 'reserved_memory'
                    elif any(token in context for token in ('of_device_id', 'of_match', 'MODULE_DEVICE_TABLE')):
                        kind = 'of_match_table'
                    elif 'compatible' in context:
                        kind = 'compatible_api'
                    else:
                        kind = 'other_literal'
                    if kind_counts[value][kind] >= kind_limits[kind]:
                        continue
                    kind_counts[value][kind] += 1
                    occurrences[value].append({
                        'path': path.relative_to(source_root).as_posix(),
                        'line': line,
                        'context_kind': kind,
                        'context': context[:2000],
                    })
    return occurrences, counts


def compare_bases(report):
    overlay_values = set(report['overlay_dts_inventory']['compatible_values'])
    bases = []
    for result in report['results']:
        base_values = set(result['base_dts_inventory']['compatible_values'])
        merged_values = set(result['dts_inventory']['compatible_values'])
        inputs = base_values | overlay_values
        bases.append({
            'index': result['base']['index'],
            'input_count': len(inputs),
            'merged_count': len(merged_values),
            'retained_count': len(inputs & merged_values),
            'input_values': sorted(inputs),
            'merged_values': sorted(merged_values),
            'input_not_merged': sorted(inputs - merged_values),
            'merged_not_input': sorted(merged_values - inputs),
        })
    load_order.require(bases, 'no merged base results found')
    return bases


def analyze(dist, inventory, source_root, output, work):
    dist = dist.resolve()
    inventory = inventory.resolve()
    source_root = source_root.resolve()
    output = output.resolve()
    work = work.resolve()
    load_order.require(source_root.is_dir(), f'source root not found: {source_root}')
    load_order.require(output != dist and dist not in output.parents, 'output must not be inside verified dist')
    load_order.require(work != dist and dist not in work.parents, 'work must not be inside verified dist')
    load_order.require(output.suffix == '.json', 'output must be a JSON report')
    load_order.require(
        output not in {inventory / 'dtbo/dtbo-merge.json', inventory / 'kmi/kmi-archives.json'},
        'output must not overwrite inventory inputs',
    )
    report = read_json(inventory / 'dtbo/dtbo-merge.json')
    bases = compare_bases(report)
    input_values = sorted({value for base in bases for value in base['input_values']})
    print(f'input values across {len(bases)} bases: {len(input_values)}', file=sys.stderr)
    boot_alias, release, boot_evidence = boot_metadata(dist, inventory)
    aliases = parse_aliases(boot_alias, 'boot_ramdisk')
    image_paths = {
        'system_dlkm': dist / 'system_dlkm.img',
        'vendor_dlkm': dist / 'vendor_dlkm.img',
    }
    watched = [dist / 'vendor_kernel_boot.img', *image_paths.values()]
    before = {str(path): load_order.sha256_file(path) for path in watched}
    for image_name, image in image_paths.items():
        path = f'/lib/modules/{release}/modules.alias'
        aliases.extend(parse_aliases(debugfs_cat(image, path, work), image_name))
    paths_by_module = module_paths(dist)
    unresolved_values = {
        value for value in input_values
        if not any(alias_matches(value, aliases))
    }
    print(
        f'alias records: {len(aliases)}; source search values: {len(unresolved_values)}',
        file=sys.stderr,
    )
    occurrences, occurrence_counts = source_candidates(unresolved_values, source_root)
    print('source search complete', file=sys.stderr)
    records = []
    for value in input_values:
        matches = alias_matches(value, aliases)
        enriched = []
        for match in matches:
            item = dict(match)
            item['module_paths'] = paths_by_module.get(match['canonical_module'], [])
            enriched.append(item)
        literals = occurrences.get(value, [])
        if any(item['module_paths'] for item in enriched):
            status = 'artifact_alias'
        elif enriched:
            status = 'review_alias'
        elif any(item['context_kind'] != 'other_literal' for item in literals):
            status = 'source_candidate'
        elif literals:
            status = 'review_literal'
        else:
            status = 'unresolved'
        presence = {
            str(base['index']): value in base['merged_values']
            for base in bases
        }
        records.append({
            'value': value,
            'status': status,
            'merged_presence': presence,
            'alias_matches': enriched,
            'source_occurrences': literals,
            'source_occurrence_count': occurrence_counts.get(value, 0),
            'source_occurrences_truncated': occurrence_counts.get(value, 0) > len(literals),
        })
    after = {str(path): load_order.sha256_file(path) for path in watched}
    changes = [
        {'path': path, 'before': before[path], 'after': after[path]}
        for path in before if before[path] != after[path]
    ]
    load_order.require(not changes, f'input images changed during analysis: {changes}')
    result = {
        'boot_evidence': boot_evidence,
        'kernel_release': release,
        'bases': bases,
        'input_union_count': len(input_values),
        'status_counts': dict(sorted(Counter(record['status'] for record in records).items())),
        'records': records,
        'input_hash_changes': changes,
        'limitations': [
            'Generated OF aliases and literal source matches are candidates for review, not proof of driver binding or runtime probing.',
            'Alias parsing keeps multi-token modalias patterns visible by using the final token as the module; this does not mirror the pinned init three-token rejection.',
            'Macro-generated compatibles, custom software nodes and binding-only values can require manual classification.',
            'Load-list presence and source matching do not select the bootloader base or verify the 19-entry DTBO container.',
        ],
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    return result


def main():
    parser = argparse.ArgumentParser(description='Read-only DTBO compatible-to-driver inventory')
    parser.add_argument('--dist', type=Path, required=True)
    parser.add_argument('--inventory', required=True, type=Path)
    parser.add_argument('--source-root', required=True, type=Path)
    parser.add_argument('--output', required=True, type=Path)
    parser.add_argument('--work', required=True, type=Path)
    args = parser.parse_args()
    try:
        result = analyze(args.dist, args.inventory, args.source_root, args.output, args.work)
    except (OSError, ValueError, KeyError) as error:
        print(f'DTBO driver inventory failed: {error}', file=sys.stderr)
        return 1
    print(f"input_union={result['input_union_count']}")
    for base in result['bases']:
        print(
            f"base-{base['index']:02d}: input={base['input_count']} merged={base['merged_count']} "
            f"retained={base['retained_count']} replaced={base['input_not_merged']} "
            f"merged_only={base['merged_not_input']}"
        )
    print(f"status_counts={result['status_counts']}")
    review = [record['value'] for record in result['records'] if record['status'] != 'artifact_alias']
    print(f"review_values={review[:50]}")
    if len(review) > 50:
        print(f'... {len(review) - 50} more review values in the full report')
    print(f"input_hash_changes={result['input_hash_changes']}")
    print(f'output={args.output}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
