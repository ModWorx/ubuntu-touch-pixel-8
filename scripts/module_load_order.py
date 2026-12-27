#!/usr/bin/env python3
import argparse
import fnmatch
import hashlib
import json
import sys
from pathlib import Path, PurePosixPath


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def canonical_module(value):
    name = PurePosixPath(value).name
    if name.endswith('.ko'):
        name = name[:-3]
    return name.replace('-', '_')


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_newc(payload):
    files = {}
    position = 0
    while position + 110 <= len(payload):
        magic = payload[position:position + 6]
        if magic not in {b'070701', b'070702'}:
            padding = position
            while position < len(payload) and payload[position] == 0:
                position += 1
            if position == len(payload):
                break
            require(
                position > padding and payload[position:position + 6] in {b'070701', b'070702'},
                f'invalid newc magic at {padding}',
            )
            continue
        fields = [
            int(payload[position + 6 + index * 8:position + 14 + index * 8], 16)
            for index in range(13)
        ]
        mode, filesize, namesize, check = fields[1], fields[6], fields[11], fields[12]
        name_start = position + 110
        name_end = name_start + namesize
        data_start = (name_end + 3) & ~3
        data_end = data_start + filesize
        require(namesize >= 1 and data_end <= len(payload), f'truncated newc entry at {position}')
        name = payload[name_start:name_end].rstrip(b'\0').decode('utf-8', 'replace')
        data = payload[data_start:data_end]
        if magic == b'070702':
            require((sum(data) & 0xffffffff) == check, f'newc CRC mismatch for {name}')
        position = (data_end + 3) & ~3
        if name == 'TRAILER!!!':
            continue
        if mode & 0o170000 == 0o100000:
            require(name not in files, f'duplicate newc path: {name}')
            files[name] = data
    return files


def metadata(files, basename):
    matches = [
        (name, data) for name, data in files.items()
        if PurePosixPath(name).name == basename
    ]
    require(len(matches) == 1, f'expected one {basename}, got {[name for name, _ in matches]}')
    return matches[0][1].decode('utf-8')


def data_lines(text):
    for line in text.splitlines():
        line = line.strip()
        if line and not line.startswith('#'):
            yield line


def parse_metadata(files):
    dependencies = {}
    for line in data_lines(metadata(files, 'modules.dep')):
        target, separator, rest = line.partition(':')
        require(bool(separator), f'invalid modules.dep line: {line}')
        module = canonical_module(target)
        require(module not in dependencies, f'duplicate modules.dep module: {module}')
        dependencies[module] = [canonical_module(value) for value in rest.split()]

    load_lines = {}
    for number, raw_line in enumerate(metadata(files, 'modules.load').splitlines(), 1):
        line = raw_line.strip()
        if not line or line.startswith('#'):
            continue
        load_lines.setdefault(canonical_module(line.split()[0]), number)

    softdeps = []
    for line in data_lines(metadata(files, 'modules.softdep')):
        parts = line.split()
        require(len(parts) >= 4 and parts[0] == 'softdep', f'invalid modules.softdep line: {line}')
        module = canonical_module(parts[1])
        state = None
        for token in parts[2:]:
            if token in {'pre:', 'post:'}:
                state = token
            else:
                require(state is not None, f'invalid modules.softdep state: {line}')
                softdeps.append({
                    'module': module,
                    'state': state,
                    'token': token,
                    'dependency': canonical_module(token),
                })

    aliases = []
    skipped_aliases = []
    for line in data_lines(metadata(files, 'modules.alias')):
        parts = line.split()
        if len(parts) != 3 or parts[0] != 'alias':
            reason = (
                f'pinned parser expects three tokens, got {len(parts)}'
                if parts[0] == 'alias' else 'pinned parser expects an alias record'
            )
            skipped_aliases.append({'line': line, 'reason': reason})
            continue
        aliases.append({'pattern': parts[1], 'module': parts[2]})

    return dependencies, load_lines, softdeps, aliases, skipped_aliases


def reverse_triggers(dependencies, softdeps, target):
    consumers = {target}
    changed = True
    while changed:
        changed = False
        for module, hard_dependencies in dependencies.items():
            if module not in consumers and any(dep in consumers for dep in hard_dependencies):
                consumers.add(module)
                changed = True
        for softdep in softdeps:
            if softdep['module'] not in consumers and softdep['dependency'] in consumers:
                consumers.add(softdep['module'])
                changed = True
    return consumers


def analyze(image, inventory, target, consumer):
    target = canonical_module(target)
    consumer = canonical_module(consumer)
    report_path = inventory / 'kmi/kmi-archives.json'
    archive_report = json.loads(report_path.read_text())
    details = archive_report['archives']['boot_ramdisk_image']['details']
    fragments = details['fragments']
    image_digest = sha256_file(image)
    require(image_digest == details['image_sha256'], 'image differs from inventory input')
    require(len(fragments) == 1, f'expected one fresh fragment, got {len(fragments)}')
    derived = Path(archive_report['archives']['boot_ramdisk_derived_cpio']['path'])
    require(
        sha256_file(derived) == fragments[0]['cpio_sha256'],
        'derived CPIO differs from fresh image fragment',
    )

    files = read_newc(derived.read_bytes())
    dependencies, load_lines, softdeps, aliases, skipped_aliases = parse_metadata(files)
    require(consumer in dependencies, f'consumer missing from modules.dep: {consumer}')
    require(target in dependencies, f'target missing from modules.dep: {target}')
    require(consumer in load_lines, f'consumer missing from modules.load: {consumer}')
    consumers = reverse_triggers(dependencies, softdeps, target)
    consumer_line = load_lines[consumer]

    def softdep_report(item):
        return {
            'module': item['module'],
            'state': item['state'],
            'token': item['token'],
            'load_line': load_lines.get(item['module']),
        }

    consumer_softdeps = []
    for item in softdeps:
        if item['module'] != consumer:
            continue
        matches = [
            alias for alias in aliases
            if fnmatch.fnmatchcase(item['token'], alias['pattern'])
        ]
        consumer_softdeps.append({
            **softdep_report(item),
            'canonical_target': item['dependency'],
            'target_in_modules_dep': item['dependency'] in dependencies,
            'alias_matches': matches,
        })

    return {
        'image_sha256': image_digest,
        'input_image_match': True,
        'derived_cpio_byte_match': True,
        'target': target,
        'consumer': consumer,
        'consumer_load_line': consumer_line,
        'target_load_line': load_lines.get(target),
        'consumer_hard_dependencies': dependencies[consumer],
        'reverse_trigger_consumers': [
            {
                'module': module,
                'load_line': load_lines.get(module),
                'hard_dependencies': dependencies.get(module, []),
            }
            for module in sorted(
                consumers,
                key=lambda value: (load_lines.get(value, 10**9), value),
            )
        ],
        'direct_target_softdeps': [
            softdep_report(item) for item in softdeps if item['dependency'] == target
        ],
        'consumer_softdeps': consumer_softdeps,
        'skipped_alias_count': len(skipped_aliases),
        'skipped_alias_samples': skipped_aliases[:10],
        'early_reverse_consumers_before_consumer': [
            {'module': module, 'load_line': load_lines[module]}
            for module in sorted(consumers)
            if module in load_lines and load_lines[module] < consumer_line
        ],
        'limitations': [
            'Load-list lines are not effective load order; hard dependencies can load a module earlier.',
            'Reverse trigger closure identifies possible earlier loads, not successful insmod or driver probing.',
            'Static metadata does not validate runtime power management or hardware behavior.',
            'Alias records rejected by the pinned three-token callback are reported as skipped; pinned ParseCfg ignores callback failure.',
        ],
    }


def main():
    parser = argparse.ArgumentParser(description='Read-only Android module load-order analysis')
    parser.add_argument('--image', type=Path, required=True)
    parser.add_argument('--inventory', type=Path, required=True)
    parser.add_argument('--target', required=True)
    parser.add_argument('--consumer', required=True)
    args = parser.parse_args()
    try:
        report = analyze(args.image, args.inventory, args.target, args.consumer)
    except (OSError, ValueError, KeyError) as error:
        print(f'module load-order analysis failed: {error}', file=sys.stderr)
        return 1
    print(json.dumps(report, indent=2, sort_keys=True))
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
