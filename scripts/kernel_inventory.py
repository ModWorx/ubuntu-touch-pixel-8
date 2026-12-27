#!/usr/bin/env python3
import argparse
import hashlib
import json
import os
import re
import shutil
import struct
import subprocess
import sys
import tarfile
import tempfile
from collections import Counter, defaultdict
from pathlib import Path, PurePosixPath


ELF_HEADER = struct.Struct('<16sHHIQQQIHHHHHH')
ELF_SECTION = struct.Struct('<IIQQQQIIQQ')
ELF_SYMBOL = struct.Struct('<IBBHQQ')
MODVERSION = struct.Struct('<Q56s')
FDT_HEADER = struct.Struct('>10I')
DT_TABLE_HEADER = struct.Struct('>8I')
DT_TABLE_ENTRY = struct.Struct('>8I')
FDT_BEGIN_NODE = 1
FDT_END_NODE = 2
FDT_PROP = 3
FDT_NOP = 4
FDT_END = 9
MODPOST_SYNTHESIZED_VERSION_SYMBOLS = frozenset({'module_layout'})


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def hash_changes(before):
    changes = []
    for name, expected in before.items():
        path = Path(name)
        actual = sha256_file(path) if path.is_file() else None
        if actual != expected:
            changes.append({'path': name, 'before': expected, 'after': actual})
    return changes


def cstring(data, offset=0):
    end = data.find(b'\0', offset)
    if end < 0:
        end = len(data)
    return data[offset:end].decode('utf-8', 'replace')


def read_elf(path):
    data = path.read_bytes()
    if len(data) < ELF_HEADER.size:
        raise ValueError('file is too small for an ELF header')
    header = ELF_HEADER.unpack_from(data)
    ident = header[0]
    if ident[:4] != b'\x7fELF' or ident[4] != 2 or ident[5] != 1:
        raise ValueError('expected a little-endian ELF64 file')
    if header[2] != 183:
        raise ValueError(f'expected ARM64 ELF machine 183, got {header[2]}')
    shoff = header[6]
    shentsize = header[11]
    shnum = header[12]
    shstrndx = header[13]
    if shentsize < ELF_SECTION.size or shnum == 0 or shstrndx >= shnum:
        raise ValueError('unsupported ELF section table')
    if shoff + shentsize * shnum > len(data):
        raise ValueError('ELF section table extends beyond the file')
    sections = []
    for index in range(shnum):
        values = ELF_SECTION.unpack_from(data, shoff + index * shentsize)
        sections.append({
            'name_offset': values[0],
            'type': values[1],
            'offset': values[4],
            'size': values[5],
            'link': values[6],
            'entsize': values[9],
        })

    def section_data(section):
        if section['type'] == 8:
            raise ValueError('NOBITS section has no file data')
        start = section['offset']
        end = start + section['size']
        if start < 0 or end > len(data):
            raise ValueError('section extends beyond the file')
        return data[start:end]

    shstr = section_data(sections[shstrndx])
    for section in sections:
        section['name'] = cstring(shstr, section['name_offset'])
    by_name = {section['name']: section for section in sections}
    modinfo = defaultdict(list)
    if '.modinfo' in by_name:
        for item in section_data(by_name['.modinfo']).split(b'\0'):
            if b'=' in item:
                key, value = item.split(b'=', 1)
                modinfo[key.decode('ascii', 'replace')].append(value.decode('utf-8', 'replace'))
    versions = []
    if '__versions' in by_name:
        raw = section_data(by_name['__versions'])
        if len(raw) % MODVERSION.size:
            raise ValueError(f'__versions size {len(raw)} is not a multiple of {MODVERSION.size}')
        for offset in range(0, len(raw), MODVERSION.size):
            crc, raw_name = MODVERSION.unpack_from(raw, offset)
            name = raw_name.split(b'\0', 1)[0].decode('utf-8', 'replace')
            if not name:
                raise ValueError('empty symbol name in __versions')
            if crc >> 32:
                raise ValueError(f'high CRC bits are set for {name}')
            versions.append({'symbol': name, 'crc': f'{crc:08x}'})
    undefined = []
    for section in sections:
        if section['type'] != 2:
            continue
        if section['link'] >= len(sections):
            raise ValueError('invalid symbol-table string-table link')
        strings = section_data(sections[section['link']])
        raw = section_data(section)
        entsize = section['entsize'] or ELF_SYMBOL.size
        if entsize < ELF_SYMBOL.size or len(raw) % entsize:
            raise ValueError('invalid symbol-table entry size')
        for offset in range(0, len(raw), entsize):
            name_offset, info, other, shndx, value, size = ELF_SYMBOL.unpack_from(raw, offset)
            if shndx == 0 and name_offset:
                undefined.append(cstring(strings, name_offset))
    depends = [
        item
        for value in modinfo.get('depends', [])
        for item in value.split(',')
        if item
    ]
    softdeps = [
        item
        for value in modinfo.get('softdep', [])
        for item in value.split()
        if item
    ]
    import_ns = [
        item
        for value in modinfo.get('import_ns', [])
        for item in re.split(r'[,\s]+', value)
        if item
    ]
    return {
        'path': str(path),
        'sha256': sha256_bytes(data),
        'vermagic': modinfo.get('vermagic', [''])[-1],
        'depends': depends,
        'softdeps': softdeps,
        'import_ns': import_ns,
        'versions': versions,
        'undefined': sorted(set(undefined)),
    }


def read_symvers(path, label):
    records = defaultdict(list)
    errors = []
    if not path.is_file():
        return records, [f'{label}: missing file: {path}']
    try:
        data = path.read_bytes()
    except OSError as error:
        return records, [f'{label}: {error}']
    if b'\0' in data:
        return records, [f'{label}: not a text Module.symvers file: {path}']
    lines = data.decode('utf-8', 'replace').splitlines()
    for line_number, line in enumerate(lines, 1):
        if not line.strip():
            continue
        fields = line.split('\t')
        if len(fields) != 5:
            errors.append(f'{label}:{line_number}: expected 5 tab-separated fields, got {len(fields)}')
            continue
        crc_text, symbol, provider, export, namespace = fields
        try:
            crc = int(crc_text, 16)
        except ValueError:
            errors.append(f'{label}:{line_number}: invalid CRC {crc_text!r}')
            continue
        if not symbol or not provider or export not in {'EXPORT_SYMBOL', 'EXPORT_SYMBOL_GPL'}:
            errors.append(f'{label}:{line_number}: invalid symbol/provider/export fields')
            continue
        if crc < 0 or crc > 0xffffffff:
            errors.append(f'{label}:{line_number}: CRC outside 32 bits')
            continue
        records[symbol].append({
            'crc': f'{crc:08x}',
            'provider': provider,
            'export': export,
            'namespace': namespace,
            'map': label,
            'line': line_number,
        })
    return records, errors


def collect_module_symvers(bin_dir, excluded):
    excluded_resolved = {path.resolve() for path in excluded}
    paths = []
    for root, dirs, files in os.walk(bin_dir, followlinks=False):
        root_path = Path(root)
        dirs[:] = sorted(
            directory for directory in dirs
            if directory != 'dist.runfiles' and not (root_path / directory).is_symlink()
        )
        for name in sorted(files):
            if name != 'Module.symvers':
                continue
            path = root_path / name
            if not path.is_symlink() and path.resolve() not in excluded_resolved:
                paths.append(path)
    return paths


def normalized_module_name(name):
    return PurePosixPath(name).name.removesuffix('.ko').replace('-', '_')


def read_load_list(path):
    entries = []
    errors = []
    if not path.is_file():
        return entries, [f'missing load list: {path}']
    for line_number, line in enumerate(path.read_text(errors='replace').splitlines(), 1):
        value = line.strip()
        if not value or value.startswith('#'):
            continue
        value = value.rsplit('|', 1)[-1].strip()
        if not value.endswith('.ko'):
            errors.append(f'{path}:{line_number}: not a module path: {line!r}')
            continue
        entries.append(value)
    return entries, errors


def read_builtin_modules(path):
    names = set()
    errors = []
    if not path.is_file():
        return names, [f'missing built-in module list: {path}']
    for line_number, line in enumerate(path.read_text(errors='replace').splitlines(), 1):
        value = line.strip()
        if not value or value.startswith('#'):
            continue
        if not value.endswith('.ko'):
            errors.append(f'{path}:{line_number}: not a module path: {line!r}')
            continue
        names.add(normalized_module_name(value))
    return names, errors


def read_cpio_modules(path):
    data = path.read_bytes()
    modules = {}
    duplicates = []
    errors = []
    position = 0
    while position + 110 <= len(data):
        if data[position:position + 6] not in {b'070701', b'070702'}:
            if not any(data[position:]):
                break
            errors.append(f'invalid newc magic at offset {position}')
            break
        magic = data[position:position + 6]
        fields = [int(data[position + 6 + i * 8:position + 14 + i * 8], 16) for i in range(13)]
        mode = fields[1]
        filesize = fields[6]
        namesize = fields[11]
        check = fields[12]
        if namesize < 1:
            errors.append(f'invalid name size at offset {position}')
            break
        name_start = position + 110
        name_end = name_start + namesize
        if name_end > len(data):
            errors.append(f'truncated name at offset {position}')
            break
        name = data[name_start:name_end].rstrip(b'\0').decode('utf-8', 'replace')
        data_start = (name_end + 3) & ~3
        data_end = data_start + filesize
        if data_end > len(data):
            errors.append(f'truncated data for {name}')
            break
        payload = data[data_start:data_end]
        if magic == b'070702' and (sum(payload) & 0xffffffff) != check:
            errors.append(f'newc CRC mismatch for {name}')
        if name == 'TRAILER!!!':
            position = (data_end + 3) & ~3
            break
        normalized = str(PurePosixPath(name))
        if mode & 0o170000 == 0o100000 and normalized.endswith('.ko'):
            if normalized in modules:
                duplicates.append(normalized)
            modules[normalized] = sha256_bytes(payload)
        position = (data_end + 3) & ~3
    return modules, duplicates, errors


def read_tar_modules(path):
    modules = {}
    duplicates = []
    errors = []
    try:
        with tarfile.open(path, 'r:*') as archive:
            for member in archive:
                if not member.isfile() or not member.name.endswith('.ko'):
                    continue
                handle = archive.extractfile(member)
                if handle is None:
                    errors.append(f'cannot read {member.name}')
                    continue
                name = str(PurePosixPath(member.name))
                if name in modules:
                    duplicates.append(name)
                modules[name] = sha256_bytes(handle.read())
    except (OSError, tarfile.TarError) as error:
        errors.append(str(error))
    return modules, duplicates, errors


def compare_archive_modules(label, archived, duplicates, errors, dist_by_basename, report):
    archived_by_basename = defaultdict(list)
    for name, digest in archived.items():
        archived_by_basename[PurePosixPath(name).name].append((name, digest))
    missing = []
    mismatches = []
    duplicate_basenames = []
    for basename, entries in sorted(archived_by_basename.items()):
        if len(entries) > 1:
            duplicate_basenames.append(basename)
        if basename not in dist_by_basename:
            missing.append(basename)
            continue
        expected = dist_by_basename[basename]['sha256']
        for name, digest in entries:
            if digest != expected:
                mismatches.append({'archive_path': name, 'expected': expected, 'actual': digest})
    report['archives'][label] = {
        'module_entries': len(archived),
        'unique_basenames': len(archived_by_basename),
        'missing_from_dist': missing,
        'hash_mismatches': mismatches,
        'duplicate_paths': duplicates,
        'duplicate_basenames': duplicate_basenames,
        'errors': errors,
    }


def merge_archived_modules(destination, source, prefix):
    duplicates = []
    for name, digest in source.items():
        key = f'{prefix}:{name}'
        if key in destination:
            duplicates.append(key)
        destination[key] = digest
    return duplicates


def extract_boot_ramdisk(image, boot_tools, lz4, work):
    archived = {}
    duplicates = []
    errors = []
    metadata = {
        'image': str(image),
        'image_sha256': sha256_file(image),
        'unpack_tool': str(boot_tools / 'unpack_bootimg.py'),
        'lz4': str(lz4),
        'fragments': [],
    }
    unpack_tool = boot_tools / 'unpack_bootimg.py'
    if not unpack_tool.is_file():
        return archived, duplicates, [f'missing unpack tool: {unpack_tool}'], metadata
    if not lz4.is_file() or not os.access(lz4, os.X_OK):
        return archived, duplicates, [f'missing executable: {lz4}'], metadata
    with tempfile.TemporaryDirectory(prefix='kleaf-boot-', dir=work) as temporary:
        temp = Path(temporary)
        unpacked = temp / 'unpacked'
        result = subprocess.run(
            [sys.executable, str(unpack_tool), '--boot_img', str(image), '--out', str(unpacked), '--format', 'info'],
            capture_output=True,
            text=True,
            timeout=120,
        )
        metadata['unpack_returncode'] = result.returncode
        metadata['unpack_stderr'] = result.stderr[-4000:]
        if result.returncode:
            errors.append(f'unpack_bootimg failed with exit {result.returncode}: {result.stderr[-1000:]}')
            return archived, duplicates, errors, metadata
        fragments = sorted(
            path for path in unpacked.glob('vendor_ramdisk[0-9][0-9]')
            if path.is_file() and not path.is_symlink()
        )
        if not fragments and (unpacked / 'vendor_ramdisk').is_file() and not (unpacked / 'vendor_ramdisk').is_symlink():
            fragments = [unpacked / 'vendor_ramdisk']
        if not fragments:
            errors.append('no vendor ramdisk fragments found')
            return archived, duplicates, errors, metadata
        for index, fragment in enumerate(fragments):
            raw = fragment.read_bytes()
            fragment_report = {'name': fragment.name, 'compressed_size': len(raw), 'sha256': sha256_bytes(raw)}
            if raw.startswith((b'070701', b'070702')):
                payload = raw
                fragment_report['compression'] = 'none'
            else:
                decrypted = subprocess.run(
                    [str(lz4), '-d', '-c'],
                    input=raw,
                    capture_output=True,
                    timeout=120,
                )
                fragment_report['lz4_returncode'] = decrypted.returncode
                fragment_report['lz4_stderr'] = decrypted.stderr.decode('utf-8', 'replace')[-2000:]
                if decrypted.returncode:
                    errors.append(f'LZ4 decompression failed for {fragment.name}: {fragment_report["lz4_stderr"]}')
                    metadata['fragments'].append(fragment_report)
                    continue
                payload = decrypted.stdout
                fragment_report['compression'] = 'lz4'
            fragment_report['cpio_size'] = len(payload)
            fragment_report['cpio_sha256'] = sha256_bytes(payload)
            cpio_path = temp / f'fragment-{index}.cpio'
            cpio_path.write_bytes(payload)
            try:
                modules, fragment_duplicates, fragment_errors = read_cpio_modules(cpio_path)
            except (OSError, ValueError, struct.error) as error:
                errors.append(f'{fragment.name}: {error}')
                metadata['fragments'].append(fragment_report)
                continue
            duplicates.extend(merge_archived_modules(archived, modules, fragment.name))
            duplicates.extend(f'{fragment.name}:{name}' for name in fragment_duplicates)
            errors.extend(f'{fragment.name}: {error}' for error in fragment_errors)
            fragment_report['module_entries'] = len(modules)
            metadata['fragments'].append(fragment_report)
    return archived, duplicates, errors, metadata


def extract_ext_image(image, work):
    archived = {}
    errors = []
    metadata = {'image': str(image), 'image_sha256': sha256_file(image)}
    debugfs = shutil.which('debugfs')
    if not debugfs:
        return archived, ['debugfs not found'], metadata
    with tempfile.TemporaryDirectory(prefix='kleaf-ext-', dir=work) as temporary:
        temp = Path(temporary)
        raw_image = image
        with image.open('rb') as handle:
            handle.seek(1080)
            magic = handle.read(2)
        metadata['ext_magic'] = magic.hex()
        if magic != b'\x53\xef':
            simg2img = shutil.which('simg2img')
            if not simg2img:
                return archived, ['image is not raw ext4 and simg2img was not found'], metadata
            raw_image = temp / 'raw.img'
            result = subprocess.run(
                [simg2img, str(image), str(raw_image)],
                capture_output=True,
                text=True,
                timeout=180,
            )
            metadata['simg2img_returncode'] = result.returncode
            metadata['simg2img_stderr'] = result.stderr[-2000:]
            if result.returncode:
                return archived, [f'simg2img failed: {result.stderr[-1000:]}'], metadata
        root = temp / 'root'
        root.mkdir()
        result = subprocess.run(
            [debugfs, '-R', f'rdump / {root}', str(raw_image)],
            capture_output=True,
            text=True,
            timeout=180,
        )
        metadata['debugfs_returncode'] = result.returncode
        metadata['debugfs_stdout'] = result.stdout[-4000:]
        metadata['debugfs_stderr'] = result.stderr[-4000:]
        if result.returncode:
            errors.append(f'debugfs rdump failed: {result.stderr[-1000:]}')
            return archived, errors, metadata
        for path in sorted(root.rglob('*.ko')):
            if path.is_file() and not path.is_symlink():
                archived[path.relative_to(root).as_posix()] = sha256_file(path)
        metadata['extracted_module_entries'] = len(archived)
    return archived, errors, metadata


def find_kernel_release(path):
    if not path.is_file():
        return ''
    overlap = b''
    with path.open('rb') as handle:
        while True:
            chunk = handle.read(1024 * 1024)
            if not chunk:
                return ''
            data = overlap + chunk
            match = re.search(rb'Linux version ([^\s]+)', data)
            if match:
                return match.group(1).decode('ascii', 'replace')
            overlap = data[-128:]


def provider_summary(records):
    identities = sorted({
        (record['provider'], record['export'], record['namespace'])
        for record in records
    })
    return [
        {'provider': provider, 'export': export, 'namespace': namespace}
        for provider, export, namespace in identities
    ]


def classify_providers(providers, required):
    matching = [record for record in providers if record['crc'] == required]
    crcs = sorted({record['crc'] for record in providers})
    identities = provider_summary(providers)
    if not providers:
        status = 'missing_provider'
    elif not matching:
        status = 'crc_mismatch'
    elif len(crcs) > 1:
        status = 'conflicting_crcs'
    elif len(identities) > 1:
        status = 'duplicate_providers'
    else:
        status = 'ok'
    return status, matching, crcs, identities


def run_kmi(args):
    dist = args.dist.resolve()
    bin_dir = args.bazel_bin.resolve()
    output = args.output.resolve()
    if not dist.is_dir() or not bin_dir.is_dir():
        raise ValueError('dist and Bazel bin must be existing directories')
    if output == dist or dist in output.parents:
        raise ValueError('output must not be inside the verified dist')
    output.mkdir(parents=True, exist_ok=True)
    watched_inputs = [
        dist / name
        for name in ('vendor_kernel_boot.img', 'system_dlkm.img', 'vendor_dlkm.img')
        if (dist / name).is_file()
    ]
    if args.ramdisk_cpio:
        watched_inputs.append(args.ramdisk_cpio)
    input_hashes_before = {str(path): sha256_file(path) for path in watched_inputs}
    module_paths = sorted(
        (path for path in dist.rglob('*.ko') if path.is_file() and not path.is_symlink()),
        key=lambda path: str(path),
    )
    if not module_paths:
        raise ValueError(f'no modules found under {dist}')
    base_path = bin_dir / 'aosp/kernel_aarch64/Module.symvers'
    mixed_path = bin_dir / 'private/devices/google/shusky/kernel/Module.symvers'
    kernel_paths = [
        ('base', base_path),
        ('mixed', mixed_path),
        ('dist_base', dist / 'kernel_aarch64_Module.symvers'),
        ('dist_vmlinux', dist / 'vmlinux.symvers'),
    ]
    maps = {}
    map_errors = []
    map_metadata = {}
    for label, path in kernel_paths:
        records, errors = read_symvers(path, label)
        maps[label] = records
        map_errors.extend(errors)
        map_metadata[label] = {
            'path': str(path),
            'symbols': len(records),
            'records': sum(len(items) for items in records.values()),
            'errors': errors,
        }
    module_map_paths = collect_module_symvers(bin_dir, [path for _, path in kernel_paths[:2]])
    for path in module_map_paths:
        label = f'module:{path.relative_to(bin_dir)}'
        records, errors = read_symvers(path, label)
        maps[label] = records
        map_errors.extend(errors)
        map_metadata[label] = {
            'path': str(path),
            'symbols': len(records),
            'records': sum(len(items) for items in records.values()),
            'errors': errors,
        }
    map_conflicts = []
    symbols = set()
    for label in ('base', 'mixed', 'dist_base', 'dist_vmlinux'):
        symbols.update(maps[label])
    for symbol in sorted(symbols):
        records = [record for label in ('base', 'mixed', 'dist_base', 'dist_vmlinux') for record in maps[label].get(symbol, [])]
        crcs = sorted({record['crc'] for record in records})
        providers = provider_summary(records)
        if len(crcs) > 1 or len(providers) > 1:
            map_conflicts.append({'symbol': symbol, 'crcs': crcs, 'providers': providers})
    dist_by_basename = {}
    duplicate_dist_basenames = []
    modules = []
    parse_errors = []
    for path in module_paths:
        try:
            module = read_elf(path)
        except (OSError, ValueError, struct.error) as error:
            parse_errors.append({'path': str(path), 'error': str(error)})
            continue
        module['relative_path'] = str(path.relative_to(dist))
        modules.append(module)
        basename = path.name
        if basename in dist_by_basename:
            duplicate_dist_basenames.append(basename)
        else:
            dist_by_basename[basename] = module
    module_by_name = defaultdict(list)
    for module in modules:
        module_by_name[normalized_module_name(module['relative_path'])].append(module['relative_path'])
    undefined_without_version = []
    versioned_not_undefined = []
    for module in modules:
        version_names = {version['symbol'] for version in module['versions']}
        undefined_names = set(module['undefined'])
        missing_versions = sorted(undefined_names - version_names)
        extra_versions = sorted(version_names - undefined_names - MODPOST_SYNTHESIZED_VERSION_SYMBOLS)
        if missing_versions:
            undefined_without_version.append({'module': module['relative_path'], 'symbols': missing_versions})
        if extra_versions:
            versioned_not_undefined.append({'module': module['relative_path'], 'symbols': extra_versions})
    builtin_modules, builtin_errors = read_builtin_modules(dist / 'modules.builtin')
    status_counts = Counter()
    base_kernel_status_counts = Counter()
    mixed_kernel_status_counts = Counter()
    issue_counts = Counter()
    vermagic_counts = Counter(module['vermagic'] for module in modules)
    dependency_issues = []
    softdep_review = []
    namespace_issues = []
    records_path = output / 'kmi-records.jsonl'
    issues_path = output / 'kmi-issues.jsonl'
    issue_record_count = 0
    with records_path.open('w') as records_file, issues_path.open('w') as issues_file:
        for module in modules:
            module_status = Counter()
            for version in module['versions']:
                symbol = version['symbol']
                required = version['crc']
                providers = []
                for label, symbol_map in maps.items():
                    for record in symbol_map.get(symbol, []):
                        providers.append(record)
                status, matching, crcs, identities = classify_providers(providers, required)
                base_status, _, _, _ = classify_providers(maps['base'].get(symbol, []), required)
                mixed_status, _, _, _ = classify_providers(maps['mixed'].get(symbol, []), required)
                base_kernel_status_counts[base_status] += 1
                mixed_kernel_status_counts[mixed_status] += 1
                missing_namespaces = sorted({
                    record['namespace']
                    for record in matching
                    if record['namespace'] and record['namespace'] not in module['import_ns']
                })
                if missing_namespaces:
                    namespace_issues.append({
                        'module': module['relative_path'],
                        'symbol': symbol,
                        'required_crc': required,
                        'namespaces_not_imported': missing_namespaces,
                        'imported_namespaces': module['import_ns'],
                    })
                status_counts[status] += 1
                module_status[status] += 1
                if status != 'ok':
                    issue_counts[status] += 1
                row = {
                    'module': module['relative_path'],
                    'symbol': symbol,
                    'required_crc': required,
                    'status': status,
                    'base_kernel_map_status': base_status,
                    'mixed_kernel_map_status': mixed_status,
                    'observed_crcs': crcs,
                    'matching_maps': sorted({record['map'] for record in matching}),
                    'providers': identities,
                    'namespaces_not_imported': missing_namespaces,
                }
                serialized = json.dumps(row, sort_keys=True) + '\n'
                records_file.write(serialized)
                if status != 'ok' or missing_namespaces:
                    issues_file.write(serialized)
                    issue_record_count += 1
            module['status_counts'] = dict(sorted(module_status.items()))
            for dependency in module['depends']:
                normalized = normalized_module_name(dependency)
                if normalized not in module_by_name:
                    dependency_issues.append({
                        'module': module['relative_path'],
                        'dependency': dependency,
                        'issue': 'missing_from_dist',
                    })
            for softdep in module['softdeps']:
                if softdep in {'pre:', 'post:'}:
                    continue
                normalized = normalized_module_name(softdep)
                if normalized not in module_by_name:
                    issue = (
                        'optional_softdep_listed_in_modules_builtin'
                        if normalized in builtin_modules
                        else 'optional_softdep_not_in_dist_or_modules_builtin'
                    )
                    softdep_review.append({
                        'module': module['relative_path'],
                        'dependency': softdep,
                        'issue': issue,
                    })
    softdep_status_counts = Counter(item['issue'] for item in softdep_review)
    load_lists = {}
    load_errors = []
    for name in ('modules.load', 'vendor_kernel_boot.modules.load', 'system_dlkm.modules.load', 'vendor_dlkm.modules.load'):
        path = dist / name
        entries, errors = read_load_list(path)
        load_errors.extend(errors)
        missing = sorted({entry for entry in entries if PurePosixPath(entry).name not in dist_by_basename})
        normalized = [normalized_module_name(entry) for entry in entries]
        duplicates = sorted(name for name, count in Counter(normalized).items() if count > 1)
        load_lists[name] = {
            'path': str(path),
            'entries': len(entries),
            'missing_from_dist': missing,
            'duplicate_modules': duplicates,
            'errors': errors,
        }
    archives = {}
    archive_report = {'archives': archives}
    if bool(args.boot_tools) != bool(args.lz4):
        raise ValueError('--boot-tools and --lz4 must be supplied together')
    if args.boot_tools:
        archived, duplicates, errors, metadata = extract_boot_ramdisk(
            dist / 'vendor_kernel_boot.img', args.boot_tools.resolve(), args.lz4.resolve(), output,
        )
        compare_archive_modules('boot_ramdisk_image', archived, duplicates, errors, dist_by_basename, archive_report)
        archive_report['archives']['boot_ramdisk_image']['source_type'] = 'fresh read-only vendor_kernel_boot extraction'
        archive_report['archives']['boot_ramdisk_image']['details'] = metadata
    if args.ramdisk_cpio:
        archived, duplicates, errors = read_cpio_modules(args.ramdisk_cpio)
        label = 'boot_ramdisk_derived_cpio' if args.boot_tools else 'boot_ramdisk_cpio'
        compare_archive_modules(label, archived, duplicates, errors, dist_by_basename, archive_report)
        archive_report['archives'][label]['path'] = str(args.ramdisk_cpio)
        archive_report['archives'][label]['source_type'] = 'derived CPIO supplied by the caller'
    for label, name in (
        ('system_dlkm_staging', 'system_dlkm_staging_archive.tar.gz'),
        ('vendor_dlkm_staging', 'vendor_dlkm_staging_archive.tar.gz'),
    ):
        path = dist / name
        if path.is_file():
            archived, duplicates, errors = read_tar_modules(path)
            compare_archive_modules(label, archived, duplicates, errors, dist_by_basename, archive_report)
            archive_report['archives'][label]['path'] = str(path)
            archive_report['archives'][label]['source_type'] = 'staging archive, not the DLKM image'
    if not args.skip_dlkm_images:
        for label, name in (
            ('system_dlkm_image', 'system_dlkm.img'),
            ('vendor_dlkm_image', 'vendor_dlkm.img'),
        ):
            path = dist / name
            if path.is_file():
                archived, errors, metadata = extract_ext_image(path, output)
                compare_archive_modules(label, archived, [], errors, dist_by_basename, archive_report)
                archive_report['archives'][label]['source_type'] = 'fresh read-only debugfs extraction'
                archive_report['archives'][label]['details'] = metadata
    release = find_kernel_release(dist / 'vmlinux')
    vermagic_mismatches = [
        {'module': module['relative_path'], 'vermagic': module['vermagic']}
        for module in modules
        if release and module['vermagic'].split(' ', 1)[0] != release
    ]
    layout = []
    for module in modules:
        for version in module['versions']:
            if version['symbol'] == 'module_layout':
                layout.append({
                    'module': module['relative_path'],
                    'required_crc': version['crc'],
                    'base_crcs': sorted({r['crc'] for r in maps['base'].get('module_layout', [])}),
                    'mixed_crcs': sorted({r['crc'] for r in maps['mixed'].get('module_layout', [])}),
                })
    input_hash_changes = hash_changes(input_hashes_before)
    summary = {
        'dist': str(dist),
        'bazel_bin': str(bin_dir),
        'module_files': len(module_paths),
        'parsed_modules': len(modules),
        'parse_errors': parse_errors,
        'duplicate_dist_basenames': duplicate_dist_basenames,
        'vermagic_counts': dict(sorted(vermagic_counts.items())),
        'kernel_release_from_vmlinux': release,
        'vermagic_mismatches': vermagic_mismatches,
        'status_counts': dict(sorted(status_counts.items())),
        'base_kernel_map_status_counts': dict(sorted(base_kernel_status_counts.items())),
        'mixed_kernel_map_status_counts': dict(sorted(mixed_kernel_status_counts.items())),
        'issue_counts': dict(sorted(issue_counts.items())),
        'issue_record_count': issue_record_count,
        'dependency_issues': dependency_issues,
        'softdep_review': softdep_review,
        'softdep_status_counts': dict(sorted(softdep_status_counts.items())),
        'modules_builtin_count': len(builtin_modules),
        'builtin_errors': builtin_errors,
        'modpost_synthesized_version_symbols': sorted(MODPOST_SYNTHESIZED_VERSION_SYMBOLS),
        'namespace_issues': namespace_issues,
        'undefined_without_version': undefined_without_version,
        'versioned_not_undefined': versioned_not_undefined,
        'load_lists': load_lists,
        'load_errors': load_errors,
        'map_errors': map_errors,
        'maps': map_metadata,
        'map_conflict_count': len(map_conflicts),
        'module_layout': layout,
        'archive_error_count': sum(len(report['errors']) for report in archives.values()),
        'archive_hash_mismatch_count': sum(len(report['hash_mismatches']) for report in archives.values()),
        'input_hash_changes': input_hash_changes,
        'limitations': [
            'CRC and provider comparison is static and does not prove runtime module loading or hardware probing.',
            'The combined ok status means a match in at least one inspected map; base_kernel_map_status and mixed_kernel_map_status are reported separately and no authoritative map role is assumed.',
            'A provider match does not establish partition availability, load order or runtime binding; review the archive/load-list reports separately.',
            'Each archive report names its source; staging archives are not DLKM images, and derived CPIO is not a fresh image extraction.',
            'Symbols without a __versions record are reported as undefined but are not asserted to require a CRC provider.',
            'Pinned modpost.c:1814-1822 explicitly synthesizes module_layout for modversions, so that record is excluded only from the final-ELF undefined-symbol anomaly check.',
            'Optional softdep targets absent from dist are review entries, not hard dependency failures; modules.builtin classification does not replace source/config review.',
        ],
    }
    (output / 'kmi-summary.json').write_text(json.dumps(summary, indent=2, sort_keys=True) + '\n')
    (output / 'kmi-modules.json').write_text(json.dumps(modules, indent=2, sort_keys=True) + '\n')
    (output / 'kmi-map-conflicts.json').write_text(json.dumps(map_conflicts, indent=2, sort_keys=True) + '\n')
    (output / 'kmi-archives.json').write_text(json.dumps(archive_report, indent=2, sort_keys=True) + '\n')
    print(f'KMI inventory written to {output}')
    print(f'  module files: {len(module_paths)}; parsed: {len(modules)}; parse errors: {len(parse_errors)}')
    print(f'  versioned symbol references: {sum(status_counts.values())}; statuses: {dict(sorted(status_counts.items()))}')
    print(f'  base-kernel-map statuses: {dict(sorted(base_kernel_status_counts.items()))}')
    print(f'  mixed-kernel-map statuses: {dict(sorted(mixed_kernel_status_counts.items()))}')
    print(f'  combined/namespace issue records: {issue_record_count}; kernel/mixed map conflicts: {len(map_conflicts)}; map parse errors: {len(map_errors)}')
    print(f'  vermagic mismatches against vmlinux release {release or "<not found>"}: {len(vermagic_mismatches)}')
    print(f'  input hash changes: {len(input_hash_changes)}')
    print(f'  hard dependency issues: {len(dependency_issues)}; namespace issues: {len(namespace_issues)}; load-list errors: {len(load_errors)}')
    print(f'  optional softdep review: {len(softdep_review)}; statuses: {dict(sorted(softdep_status_counts.items()))}; modules.builtin errors: {len(builtin_errors)}')
    print(f'  undefined without __versions: {len(undefined_without_version)} modules; versioned but not undefined: {len(versioned_not_undefined)} modules')
    for label, report in archives.items():
        print(f'  {label}: {report["module_entries"]} entries, {len(report["hash_mismatches"])} hash mismatches, {len(report["errors"])} errors')
    print('  This is static evidence, not a runtime KMI, boot, or hardware validation.')


def fdt_info(path):
    data = path.read_bytes()
    if len(data) < FDT_HEADER.size:
        raise ValueError(f'FDT header is truncated: {path}')
    header = FDT_HEADER.unpack_from(data)
    if header[0] != 0xd00dfeed:
        raise ValueError(f'invalid FDT magic in {path}: {header[0]:#x}')
    if header[1] != len(data):
        raise ValueError(f'FDT totalsize {header[1]} does not match file size {len(data)}: {path}')
    return {
        'magic': f'{header[0]:08x}',
        'totalsize': header[1],
        'version': header[5],
        'last_comp_version': header[6],
    }


def split_dtb_image(path, output):
    data = path.read_bytes()
    pieces = []
    position = 0
    while position < len(data):
        if position + FDT_HEADER.size > len(data):
            raise ValueError(f'trailing {len(data) - position} bytes at offset {position}')
        header = FDT_HEADER.unpack_from(data, position)
        if header[0] != 0xd00dfeed:
            raise ValueError(f'invalid FDT magic at offset {position}: {header[0]:#x}')
        total_size = header[1]
        if total_size < FDT_HEADER.size or position + total_size > len(data):
            raise ValueError(f'invalid FDT totalsize {total_size} at offset {position}')
        piece = data[position:position + total_size]
        destination = output / f'base-{len(pieces):02d}.dtb'
        destination.write_bytes(piece)
        pieces.append({'index': len(pieces), 'offset': position, 'size': total_size, 'sha256': sha256_bytes(piece), 'path': str(destination)})
        position += total_size
    if not pieces:
        raise ValueError('empty DTB image')
    return pieces


def fdt_root_info(payload):
    if len(payload) < FDT_HEADER.size:
        raise ValueError('FDT header is truncated')
    header = FDT_HEADER.unpack_from(payload)
    magic, total_size, struct_offset, strings_offset, _, version, _, _, strings_size, struct_size = header
    if magic != 0xd00dfeed:
        raise ValueError(f'invalid FDT magic: {magic:#x}')
    if total_size != len(payload):
        raise ValueError(f'FDT totalsize {total_size} does not match payload size {len(payload)}')
    struct_end = struct_offset + struct_size
    strings_end = strings_offset + strings_size
    if struct_offset < FDT_HEADER.size or struct_end > len(payload):
        raise ValueError('FDT structure block is outside the payload')
    if strings_offset < FDT_HEADER.size or strings_end > len(payload):
        raise ValueError('FDT strings block is outside the payload')
    if struct_offset % 4 or strings_offset % 4:
        raise ValueError('FDT structure and strings blocks must be 4-byte aligned')
    if struct_offset < strings_end and strings_offset < struct_end:
        raise ValueError('FDT structure and strings blocks overlap')
    if version < 16:
        raise ValueError(f'unsupported FDT version {version}')
    structure = payload[struct_offset:struct_end]
    strings = payload[strings_offset:strings_end]

    def string_at(offset):
        if offset < 0 or offset >= len(strings):
            raise ValueError(f'FDT string offset {offset} is outside the strings block')
        end = strings.find(b'\0', offset)
        if end < 0:
            raise ValueError(f'unterminated FDT string at offset {offset}')
        return strings[offset:end].decode('utf-8')

    position = 0
    depth = 0
    root_seen = False
    ended = False
    properties = {}
    while position + 4 <= len(structure):
        token = struct.unpack_from('>I', structure, position)[0]
        position += 4
        if token == FDT_BEGIN_NODE:
            end = structure.find(b'\0', position)
            if end < 0:
                raise ValueError('unterminated FDT node name')
            name = structure[position:end].decode('utf-8')
            position = (end + 1 + 3) & ~3
            if position > len(structure):
                raise ValueError('truncated FDT node name padding')
            if depth == 0:
                if root_seen or name:
                    raise ValueError('invalid FDT root node')
                root_seen = True
            depth += 1
        elif token == FDT_END_NODE:
            if depth == 0:
                raise ValueError('unbalanced FDT_END_NODE')
            depth -= 1
        elif token == FDT_PROP:
            if depth == 0 or position + 8 > len(structure):
                raise ValueError('invalid FDT_PROP location or header')
            length, name_offset = struct.unpack_from('>II', structure, position)
            position += 8
            if position + length > len(structure):
                raise ValueError('truncated FDT property value')
            value = structure[position:position + length]
            position = (position + length + 3) & ~3
            if position > len(structure):
                raise ValueError('truncated FDT property padding')
            name = string_at(name_offset)
            if depth == 1:
                if name in properties:
                    raise ValueError(f'duplicate root property {name}')
                properties[name] = value
        elif token == FDT_NOP:
            pass
        elif token == FDT_END:
            ended = True
            break
        else:
            raise ValueError(f'unknown FDT structure token {token} at offset {position - 4}')
    if not root_seen or depth != 0 or not ended:
        raise ValueError('FDT structure has no balanced root and FDT_END')
    if any(structure[position:]):
        raise ValueError('nonzero data follows FDT_END')

    def root_u32(name):
        value = properties.get(name)
        if value is None:
            return None
        if len(value) != 4:
            raise ValueError(f'root property {name} is not a u32')
        return struct.unpack('>I', value)[0]

    compatible_data = properties.get('compatible', b'')
    if compatible_data and not compatible_data.endswith(b'\0'):
        raise ValueError('root compatible is not NUL-terminated')
    compatible = [part.decode('utf-8') for part in compatible_data.split(b'\0') if part]
    return {
        'board_id': root_u32('board_id'),
        'board_rev': root_u32('board_rev'),
        'compatible': compatible,
        'property_names': sorted(properties),
    }


def dtbo_container_info(data):
    if len(data) < DT_TABLE_HEADER.size:
        raise ValueError('DT table header is truncated')
    fields = DT_TABLE_HEADER.unpack_from(data)
    magic, total_size, header_size, entry_size, entry_count, entries_offset, page_size, version = fields
    if magic != 0xd7b7ab1e:
        raise ValueError(f'invalid DT table magic: {magic:#x}')
    if total_size != len(data):
        raise ValueError(f'DT table total_size {total_size} does not match file size {len(data)}')
    if header_size != DT_TABLE_HEADER.size or entry_size != DT_TABLE_ENTRY.size:
        raise ValueError(f'unsupported DT table header/entry sizes {header_size}/{entry_size}')
    if version != 0:
        raise ValueError(f'unsupported DT table version {version}')
    if entry_count == 0 or page_size == 0:
        raise ValueError('DT table entry count and page size must be nonzero')
    if entries_offset < header_size:
        raise ValueError('DT entries overlap the header')
    if entries_offset % 4:
        raise ValueError('DT entries must be 4-byte aligned')
    table_end = entries_offset + entry_count * entry_size
    if table_end > total_size:
        raise ValueError('DT entries extend beyond total_size')
    if any(data[header_size:entries_offset]):
        raise ValueError('nonzero data precedes the DT entries')

    entries = []
    for index in range(entry_count):
        offset = entries_offset + index * entry_size
        entry_fields = DT_TABLE_ENTRY.unpack_from(data, offset)
        dt_size, dt_offset, entry_id, revision = entry_fields[:4]
        custom = list(entry_fields[4:])
        if dt_size < FDT_HEADER.size or dt_offset < table_end or dt_offset + dt_size > total_size:
            raise ValueError(f'entry {index} has invalid payload bounds')
        payload = data[dt_offset:dt_offset + dt_size]
        try:
            root = fdt_root_info(payload)
        except (UnicodeDecodeError, ValueError) as error:
            raise ValueError(f'entry {index} has invalid FDT: {error}') from error
        entries.append({
            'index': index,
            'offset': dt_offset,
            'size': dt_size,
            'offset_4byte_aligned': dt_offset % 4 == 0,
            'sha256': sha256_bytes(payload),
            'id': entry_id,
            'rev': revision,
            'custom': custom,
            'root': root,
        })

    gaps = []
    cursor = table_end
    for entry in sorted(entries, key=lambda item: item['offset']):
        if entry['offset'] < cursor:
            raise ValueError(f'entry {entry["index"]} payload overlaps an earlier payload or table')
        gap = data[cursor:entry['offset']]
        if any(gap):
            raise ValueError(f'nonzero gap before entry {entry["index"]} payload')
        if gap:
            gaps.append({'offset': cursor, 'size': len(gap), 'before_entry': entry['index']})
        cursor = entry['offset'] + entry['size']
    trailing = data[cursor:]
    if any(trailing):
        raise ValueError('nonzero trailing data follows the last payload')
    if trailing:
        gaps.append({'offset': cursor, 'size': len(trailing), 'before_entry': None})
    layout_contiguous = (
        entries_offset == header_size
        and entries[0]['offset'] == table_end
        and all(
            entries[index]['offset'] + entries[index]['size'] == entries[index + 1]['offset']
            for index in range(len(entries) - 1)
        )
        and cursor == total_size
    )
    return {
        'header': {
            'magic': f'{magic:08x}',
            'total_size': total_size,
            'header_size': header_size,
            'dt_entry_size': entry_size,
            'dt_entry_count': entry_count,
            'dt_entries_offset': entries_offset,
            'page_size': page_size,
            'version': version,
        },
        'entries': entries,
        'gaps': gaps,
        'layout_contiguous': layout_contiguous,
    }


def run_dtbo_container(args):
    image = args.image.resolve()
    merge_report_path = args.merge_report.resolve()
    output = args.output.resolve()
    dist = image.parent
    if output == dist or dist in output.parents:
        raise ValueError('output must not be inside the verified dist')
    merge_report = json.loads(merge_report_path.read_text())

    def report_path(value):
        path = Path(value)
        if not path.is_absolute():
            path = merge_report_path.parent / path
        return path.resolve()

    overlay = report_path(merge_report['overlay'])
    dtb_image = report_path(merge_report['dtb_image'])
    base_pieces = merge_report['base_pieces']
    if not base_pieces:
        raise ValueError('merge report has no base pieces')
    named_paths = []
    for piece in base_pieces:
        for name in piece.get('named_matches', []):
            path = (dtb_image.parent / name).resolve()
            if path.parent != dtb_image.parent:
                raise ValueError(f'named base escapes dist: {name}')
            named_paths.append(path)
    inputs = {
        image,
        merge_report_path,
        overlay,
        dtb_image,
        *(report_path(piece['path']) for piece in base_pieces),
        *named_paths,
    }
    if output in inputs:
        raise ValueError('output must not overwrite an input')
    missing = sorted(str(path) for path in inputs if not path.is_file())
    if missing:
        raise ValueError(f'missing inputs: {missing}')
    input_hashes_before = {str(path): sha256_file(path) for path in sorted(inputs)}

    data = image.read_bytes()
    container = dtbo_container_info(data)
    entries = container['entries']
    if args.expect_entries is not None and len(entries) != args.expect_entries:
        raise ValueError(f'expected {args.expect_entries} entries, found {len(entries)}')
    overlay_data = overlay.read_bytes()
    overlay_sha256 = sha256_bytes(overlay_data)
    if overlay_sha256 != merge_report['overlay_sha256']:
        raise ValueError('overlay hash differs from the merge report')
    overlay_matches = [entry for entry in entries if entry['sha256'] == overlay_sha256]
    if len(overlay_matches) != 1:
        raise ValueError(f'expected exactly one container payload matching the overlay, found {len(overlay_matches)}')
    overlay_entry = overlay_matches[0]
    overlay_byte_match = data[
        overlay_entry['offset']:overlay_entry['offset'] + overlay_entry['size']
    ] == overlay_data
    if not overlay_byte_match:
        raise ValueError('overlay payload bytes differ from the merge report overlay')

    dtb_data = dtb_image.read_bytes()
    if sha256_bytes(dtb_data) != merge_report['dtb_image_sha256']:
        raise ValueError('dtb.img hash differs from the merge report')
    position = 0
    checked_bases = []
    base_id_rev_matches = []
    for index, piece in enumerate(base_pieces):
        if piece['index'] != index or piece['offset'] != position:
            raise ValueError(f'base piece {index} has inconsistent index or offset')
        piece_path = report_path(piece['path'])
        piece_data = piece_path.read_bytes()
        if piece['size'] != len(piece_data) or piece['sha256'] != sha256_bytes(piece_data):
            raise ValueError(f'base piece {index} size or hash differs from the merge report')
        if dtb_data[position:position + len(piece_data)] != piece_data:
            raise ValueError(f'base piece {index} bytes differ from dtb.img')
        root = fdt_root_info(piece_data)
        checked_names = []
        for name in piece.get('named_matches', []):
            named_data = (dtb_image.parent / name).read_bytes()
            if named_data != piece_data:
                raise ValueError(f'named base {name} differs from base piece {index}')
            checked_names.append(name)
        if (
            root['board_id'] is not None
            and root['board_rev'] is not None
            and overlay_entry['id'] == root['board_id']
            and overlay_entry['rev'] == root['board_rev']
        ):
            base_id_rev_matches.append(index)
        checked_bases.append({
            'index': index,
            'offset': position,
            'size': len(piece_data),
            'sha256': piece['sha256'],
            'path': str(piece_path),
            'named_matches': checked_names,
            'root': root,
        })
        position += len(piece_data)
    if position != len(dtb_data):
        raise ValueError('base pieces do not cover dtb.img exactly')

    def optional_match(entry_value, root_value):
        return None if root_value is None else entry_value == root_value

    overlay_root_selection_match = {
        'id_matches_root_board_id': optional_match(overlay_entry['id'], overlay_entry['root']['board_id']),
        'rev_matches_root_board_rev': optional_match(overlay_entry['rev'], overlay_entry['root']['board_rev']),
    }
    if args.require_overlay_selection_match and any(
        value is not True for value in overlay_root_selection_match.values()
    ):
        raise ValueError('overlay entry id/rev do not match root board_id/board_rev')
    base_selection_metadata_complete = all(
        base['root']['board_id'] is not None and base['root']['board_rev'] is not None
        for base in checked_bases
    )
    if not base_selection_metadata_complete:
        base_selection_status = 'unproven_base_roots_lack_selection_metadata'
    elif base_id_rev_matches:
        base_selection_status = 'static_id_rev_matches_only'
    else:
        base_selection_status = 'no_static_id_rev_match'
    input_hash_changes = hash_changes(input_hashes_before)
    if input_hash_changes:
        raise ValueError(f'input hashes changed: {input_hash_changes}')
    result = {
        'image': str(image),
        'image_sha256': sha256_bytes(data),
        **container,
        'overlay': str(overlay),
        'overlay_sha256': overlay_sha256,
        'overlay_match_indices': [overlay_entry['index']],
        'overlay_byte_match': overlay_byte_match,
        'overlay_root_selection_match': overlay_root_selection_match,
        'dtb_image': str(dtb_image),
        'dtb_image_sha256': sha256_bytes(dtb_data),
        'base_image_byte_match': True,
        'base_pieces': checked_bases,
        'base_selection_metadata_complete': base_selection_metadata_complete,
        'base_id_rev_match_indices': base_id_rev_matches,
        'base_selection_status': base_selection_status,
        'input_hash_changes': input_hash_changes,
        'limitations': [
            'Static container and FDT validation does not prove the bootloader selection algorithm or runtime choice.',
            'Overlay entry id/rev consistency with its own root does not prove bootloader policy.',
            (
                'The merge-report bases lack root board_id/board_rev; they are overlay-analysis inputs, not a verified bootloader selection set.'
                if not base_selection_metadata_complete else
                'Base id/rev matches are static candidates only; multiple matching bases remain ambiguous.'
            ),
            'Overlay application and compatible presence do not prove compilation, module loading, probing, or hardware support.',
        ],
    }
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    header = container['header']
    print(f'image_sha256={result["image_sha256"]}')
    print(
        f'entries={len(entries)} total_size={header["total_size"]} '
        f'entries_offset={header["dt_entries_offset"]} page_size={header["page_size"]} '
        f'layout_contiguous={container["layout_contiguous"]}'
    )
    for entry in entries:
        root = entry['root']
        compatible = '|'.join(root['compatible']) or '-'
        board_id = '-' if root['board_id'] is None else f'{root["board_id"]:#x}'
        board_rev = '-' if root['board_rev'] is None else f'{root["board_rev"]:#x}'
        custom = ','.join(f'{value:#x}' for value in entry['custom'])
        print(
            f'entry-{entry["index"]:02d}: offset={entry["offset"]} size={entry["size"]} '
            f'aligned4={entry["offset_4byte_aligned"]} id={entry["id"]:#x} '
            f'rev={entry["rev"]:#x} custom=[{custom}] board_id={board_id} '
            f'board_rev={board_rev} compatible={compatible}'
        )
    print(f'overlay_sha256={overlay_sha256}')
    print(f'overlay_match_indices={result["overlay_match_indices"]}')
    print(f'overlay_byte_match={overlay_byte_match}')
    print(f'overlay_root_selection_match={result["overlay_root_selection_match"]}')
    print(f'base_image_byte_match=True base_pieces={len(checked_bases)}')
    for base in checked_bases:
        root = base['root']
        print(
            f'base-{base["index"]:02d}: named={base["named_matches"]} '
            f'board_id={root["board_id"]} board_rev={root["board_rev"]} '
            f'compatible={root["compatible"]}'
        )
    print(f'base_selection_metadata_complete={base_selection_metadata_complete}')
    print(f'base_id_rev_match_indices={base_id_rev_matches}')
    print(f'base_selection_status={base_selection_status}')
    print(f'input_hash_changes={input_hash_changes}')
    print(f'output={output}')


def dts_inventory(path):
    text = path.read_text(errors='replace')
    compatible_values = set()
    for statement in re.findall(r'\bcompatible\s*=\s*(.*?);', text, re.DOTALL):
        for value in re.findall(r'"([^"]+)"', statement):
            compatible_values.update(part for part in value.split(r'\0') if part)
    property_names = (
        'iommu-max-align-shift',
        'iif_mailbox',
        'lwis,iommu-best-fit-algo',
        'gxp-tpu-mbx-offset',
        'google,dc-irdrop',
        'google,aacr-ref-cycles',
        'google,aacr-ref-fade10',
        'main_mitigation',
        'tpu_con_heavy',
        'gpu_con_heavy',
    )
    property_hits = {
        name: [line.strip() for line in text.splitlines() if name in line]
        for name in property_names
    }
    return {
        'compatible_values': sorted(compatible_values),
        'compatible_count': len(compatible_values),
        'property_hits': {name: hits for name, hits in property_hits.items() if hits},
    }


def compare_compatible_sets(base_values, overlay_values, merged_values):
    base_values = set(base_values)
    overlay_values = set(overlay_values)
    merged_values = set(merged_values)
    inputs = base_values | overlay_values
    return {
        'base_count': len(base_values),
        'overlay_count': len(overlay_values),
        'base_overlay_overlap_count': len(base_values & overlay_values),
        'input_union_count': len(inputs),
        'merged_count': len(merged_values),
        'input_values_absent_from_merged': sorted(inputs - merged_values),
        'merged_values_absent_from_inputs': sorted(merged_values - inputs),
    }


def decompile_dtb(dtc, source, destination):
    result = subprocess.run(
        [str(dtc), '-I', 'dtb', '-O', 'dts', '-o', str(destination), str(source)],
        capture_output=True,
        text=True,
        timeout=60,
    )
    return {
        'returncode': result.returncode,
        'stdout': result.stdout,
        'stderr': result.stderr,
        'destination': str(destination),
    }


def run_dtbo(args):
    dist = args.dist.resolve()
    tools = args.tools.resolve()
    output = args.output.resolve()
    if output == dist or dist in output.parents:
        raise ValueError('output must not be inside the verified dist')
    output.mkdir(parents=True, exist_ok=True)
    dtc = tools / 'dtc'
    ufdt = tools / 'ufdt_apply_overlay'
    input_hashes_before = {
        str(path): sha256_file(path)
        for path in (dist / 'dtb.img', dist / args.overlay)
        if path.is_file()
    }
    for tool in (dtc, ufdt):
        if not tool.is_file() or not os.access(tool, os.X_OK):
            raise ValueError(f'required executable not found: {tool}')
    overlay = dist / args.overlay
    if not overlay.is_file():
        raise ValueError(f'overlay not found: {overlay}')
    overlay_fdt = fdt_info(overlay)
    help_result = subprocess.run(
        [str(ufdt), '--help'],
        capture_output=True,
        text=True,
        timeout=30,
    )
    help_text = help_result.stdout + help_result.stderr
    if not help_text.strip():
        raise ValueError(f'no ufdt_apply_overlay help output; inspect its interface before applying overlays: {ufdt}')
    pieces = split_dtb_image(dist / 'dtb.img', output)
    named_bases = {
        path.name: sha256_file(path)
        for path in sorted(dist.glob('zuma-*.dtb'))
        if path.is_file()
    }
    for piece in pieces:
        piece['fdt'] = fdt_info(Path(piece['path']))
        piece['named_matches'] = [
            name for name, digest in named_bases.items() if digest == piece['sha256']
        ]
    if not args.apply_overlays:
        report = {
            'dtb_image': str(dist / 'dtb.img'),
            'dtb_image_sha256': sha256_file(dist / 'dtb.img'),
            'overlay': str(overlay),
            'overlay_sha256': sha256_file(overlay),
            'overlay_fdt': overlay_fdt,
            'ufdt_help_returncode': help_result.returncode,
            'ufdt_help': help_text,
            'named_bases': named_bases,
            'base_pieces': pieces,
            'apply_overlays': False,
            'input_hash_changes': hash_changes(input_hashes_before),
            'results': [],
            'limitations': [
                'No overlay was applied; inspect ufdt_help and confirm the base/overlay/output argument order before rerunning with --apply-overlays.',
                'FDT splitting does not select the bootloader base, verify the dtbo.img container or prove runtime driver probing.',
            ],
        }
        (output / 'dtbo-merge.json').write_text(json.dumps(report, indent=2, sort_keys=True) + '\n')
        print(f'DTBO preflight written to {output}')
        print(f'  base DTBs: {len(pieces)}; overlay: {overlay.name}; overlays applied: no')
        print('  Inspect ufdt_help in dtbo-merge.json before using --apply-overlays.')
        return
    overlay_dts = output / 'overlay.dts'
    overlay_decompilation = decompile_dtb(dtc, overlay, overlay_dts)
    if overlay_decompilation['returncode'] != 0:
        raise ValueError(f'overlay decompilation failed: {overlay_decompilation["stderr"]}')
    overlay_inventory = dts_inventory(overlay_dts)
    overlay_values = set(overlay_inventory['compatible_values'])
    results = []
    for piece in pieces:
        base = Path(piece['path'])
        base_dts = output / f'base-{piece["index"]:02d}.dts'
        base_decompilation = decompile_dtb(dtc, base, base_dts)
        if base_decompilation['returncode'] != 0:
            raise ValueError(f'base decompilation failed for {base}: {base_decompilation["stderr"]}')
        base_inventory = dts_inventory(base_dts)
        base_values = set(base_inventory['compatible_values'])
        merged = output / f'merged-{piece["index"]:02d}.dtb'
        decompiled = output / f'merged-{piece["index"]:02d}.dts'
        apply_result = subprocess.run(
            [str(ufdt), str(base), str(overlay), str(merged)],
            capture_output=True,
            text=True,
            timeout=60,
        )
        result = {
            'base': piece,
            'overlay': str(overlay),
            'base_decompilation': base_decompilation,
            'base_dts_inventory': base_inventory,
            'apply_returncode': apply_result.returncode,
            'apply_stdout': apply_result.stdout,
            'apply_stderr': apply_result.stderr,
            'merged': str(merged),
        }
        if apply_result.returncode == 0:
            dtc_result = decompile_dtb(dtc, merged, decompiled)
            result.update({
                'dtc_returncode': dtc_result['returncode'],
                'dtc_stdout': dtc_result['stdout'],
                'dtc_stderr': dtc_result['stderr'],
                'decompiled': str(decompiled),
            })
            if dtc_result['returncode'] == 0 and decompiled.is_file():
                result['dts_inventory'] = dts_inventory(decompiled)
                result['compatible_comparison'] = compare_compatible_sets(
                    base_values,
                    overlay_values,
                    result['dts_inventory']['compatible_values'],
                )
        results.append(result)
    report = {
        'dtb_image': str(dist / 'dtb.img'),
        'dtb_image_sha256': sha256_file(dist / 'dtb.img'),
        'overlay': str(overlay),
        'overlay_sha256': sha256_file(overlay),
        'overlay_fdt': overlay_fdt,
        'overlay_decompilation': overlay_decompilation,
        'overlay_dts_inventory': overlay_inventory,
        'ufdt_help_returncode': help_result.returncode,
        'ufdt_help': help_text,
        'named_bases': named_bases,
        'base_pieces': pieces,
        'apply_overlays': True,
        'input_hash_changes': hash_changes(input_hashes_before),
        'results': results,
        'limitations': [
            'A successful overlay application and decompilation does not select the bootloader base or prove runtime driver probing.',
            'Using the individual overlay does not verify the 19-entry dtbo.img container or its bootloader selection metadata.',
            'All four bases are tested read-only; board/revision selection remains a separate review.',
            'Compatible-set differences can be intentional property replacement and require target-source review.',
            'Libufdt applies overlay fragments, not arbitrary overlay-root properties such as board_id and board_rev selection metadata.',
        ],
    }
    (output / 'dtbo-merge.json').write_text(json.dumps(report, indent=2, sort_keys=True) + '\n')
    print(f'DTBO merge inventory written to {output}')
    print(f'  base DTBs: {len(pieces)}; overlay: {overlay.name}')
    for result in results:
        compatible_count = result.get('dts_inventory', {}).get('compatible_count', 'not-run')
        comparison = result.get('compatible_comparison', {})
        print(f'  base-{result["base"]["index"]:02d}: apply={result["apply_returncode"]} dtc={result.get("dtc_returncode", "not-run")} compatible={compatible_count} input_union={comparison.get("input_union_count", "not-run")} input_not_merged={len(comparison.get("input_values_absent_from_merged", []))}')
    print('  This does not prove bootloader base selection or runtime driver binding.')


def main():
    parser = argparse.ArgumentParser(description='Read-only Kleaf kernel artifact inventory')
    subparsers = parser.add_subparsers(dest='command', required=True)
    kmi = subparsers.add_parser('kmi')
    kmi.add_argument('--dist', type=Path, required=True)
    kmi.add_argument('--bazel-bin', type=Path, required=True)
    kmi.add_argument('--ramdisk-cpio', type=Path)
    kmi.add_argument('--boot-tools', type=Path)
    kmi.add_argument('--lz4', type=Path)
    kmi.add_argument('--skip-dlkm-images', action='store_true')
    kmi.add_argument('--output', type=Path, required=True)
    kmi.set_defaults(handler=run_kmi)
    dtbo = subparsers.add_parser('dtbo')
    dtbo.add_argument('--dist', type=Path, required=True)
    dtbo.add_argument('--tools', type=Path, required=True)
    dtbo.add_argument('--overlay', default='zuma-shiba-mp.dtbo')
    dtbo.add_argument('--apply-overlays', action='store_true')
    dtbo.add_argument('--output', type=Path, required=True)
    dtbo.set_defaults(handler=run_dtbo)
    container = subparsers.add_parser('dtbo-container')
    container.add_argument('--image', type=Path, required=True)
    container.add_argument('--merge-report', type=Path, required=True)
    container.add_argument('--expect-entries', type=int)
    container.add_argument('--require-overlay-selection-match', action='store_true')
    container.add_argument('--output', type=Path, required=True)
    container.set_defaults(handler=run_dtbo_container)
    args = parser.parse_args()
    try:
        args.handler(args)
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        print(f'kernel inventory failed: {error}', file=sys.stderr)
        raise SystemExit(1)


if __name__ == '__main__':
    main()
