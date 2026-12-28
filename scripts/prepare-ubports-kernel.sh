#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands python3 git
export REPO_ROOT BUILD_ROOT KERNEL_DIST_DIR UBPORTS_ADAPTATION_TOOLS_ROOT
export UBPORTS_BOOTIMG_TOOLS_URL UBPORTS_BOOTIMG_TOOLS_REVISION
python3 - "$@" <<'PY'
import hashlib
import os
import re
import shlex
import struct
import subprocess
import sys
from pathlib import Path


class Fail(Exception):
    pass


def require(condition, message):
    if not condition:
        raise Fail(message)


def is_within(path, parent):
    try:
        path.relative_to(parent)
        return True
    except ValueError:
        return False


def pages(size, page_size):
    return (size + page_size - 1) // page_size


def cstr(value):
    try:
        return value.split(b'\0', 1)[0].decode('utf-8')
    except UnicodeDecodeError as error:
        raise Fail(f'invalid UTF-8 in vendor boot header: {error}') from error


def validate_fragment_name(name, allow_empty):
    require(len(name.encode('utf-8')) < 32, f'ramdisk name exceeds the 31-byte limit: {name}')
    require(name != 'default', 'ramdisk name "default" is blocked')
    if not name:
        require(allow_empty, 'added ramdisk name must be nonempty')
        return
    require(re.fullmatch(r'[A-Za-z0-9][A-Za-z0-9._-]*', name) is not None,
            f'unsafe ramdisk name: {name!r}; use letters, digits, dots, underscores or hyphens, '
            'starting with a letter or digit')


def parse_vendor_image(path):
    data = path.read_bytes()
    require(len(data) >= 2128, f'vendor boot image is too small: {path}')
    require(data[:8] == b'VNDRBOOT', f'invalid vendor boot magic: {path}')
    version, page_size = struct.unpack_from('<II', data, 8)
    require(version == 4, f'{path}: requires vendor boot header version 4, found {version}')
    require(page_size > 0 and page_size & (page_size - 1) == 0,
            f'{path}: invalid page size {page_size}')
    kernel_address, ramdisk_address, ramdisk_size = struct.unpack_from('<III', data, 16)
    cmdline = cstr(data[28:2076])
    tags_address = struct.unpack_from('<I', data, 2076)[0]
    product_name = cstr(data[2080:2096])
    header_size, dtb_size = struct.unpack_from('<II', data, 2096)
    dtb_address = struct.unpack_from('<Q', data, 2104)[0]
    table_size, entry_count, entry_size, bootconfig_size = struct.unpack_from('<IIII', data, 2112)
    require(header_size == 2128, f'{path}: unexpected vendor v4 header size {header_size}')
    require(entry_size == 108, f'{path}: unexpected ramdisk table entry size {entry_size}')
    require(table_size == entry_count * entry_size,
            f'{path}: ramdisk table size does not match its entry count')

    header_pages = pages(header_size, page_size)
    ramdisk_pages = pages(ramdisk_size, page_size)
    dtb_pages = pages(dtb_size, page_size)
    table_pages = pages(table_size, page_size)
    bootconfig_pages = pages(bootconfig_size, page_size)
    ramdisk_start = page_size * header_pages
    dtb_start = ramdisk_start + page_size * ramdisk_pages
    table_start = dtb_start + page_size * dtb_pages
    bootconfig_start = table_start + page_size * table_pages
    data_end = bootconfig_start + page_size * bootconfig_pages
    require(len(data) >= data_end, f'{path}: truncated vendor boot image')
    require(len(data) == data_end,
            f'{path}: trailing data or padding found; only exact footerless images are supported '
            f'(expected {data_end} bytes, found {len(data)}); AVB/footer handling is not implemented')

    dtb = data[dtb_start:dtb_start + dtb_size]
    bootconfig = data[bootconfig_start:bootconfig_start + bootconfig_size]
    fragments = []
    ranges = []
    for index in range(entry_count):
        entry_offset = table_start + index * entry_size
        size, offset, ramdisk_type = struct.unpack_from('<III', data, entry_offset)
        name = cstr(data[entry_offset + 12:entry_offset + 44])
        validate_fragment_name(name, allow_empty=True)
        board_id = struct.unpack_from('<16I', data, entry_offset + 44)
        require(size > 0, f'{path}: empty ramdisk fragment {index}')
        require(offset + size <= ramdisk_size,
                f'{path}: ramdisk fragment {index} exceeds the vendor ramdisk area')
        start = ramdisk_start + offset
        content = data[start:start + size]
        require(len(content) == size, f'{path}: truncated ramdisk fragment {index}')
        ranges.append((offset, offset + size, index))
        fragments.append({
            'size': size,
            'offset': offset,
            'type': ramdisk_type,
            'name': name,
            'board_id': board_id,
            'content': content,
        })
    require(sum(fragment['size'] for fragment in fragments) == ramdisk_size,
            f'{path}: vendor ramdisk size does not match its fragments')
    ranges.sort()
    for previous, current in zip(ranges, ranges[1:]):
        require(current[0] >= previous[1],
                f'{path}: overlapping ramdisk fragments {previous[2]} and {current[2]}')

    return {
        'path': path,
        'data': data,
        'version': version,
        'page_size': page_size,
        'kernel_address': kernel_address,
        'ramdisk_address': ramdisk_address,
        'ramdisk_size': ramdisk_size,
        'cmdline': cmdline,
        'tags_address': tags_address,
        'product_name': product_name,
        'dtb_address': dtb_address,
        'dtb': dtb,
        'bootconfig': bootconfig,
        'fragments': fragments,
    }


def read_null_args(path):
    data = path.read_bytes()
    require(data and data.endswith(b'\0'), f'invalid null-separated argument file: {path}')
    args = [os.fsdecode(value) for value in data[:-1].split(b'\0')]
    require(args and args[0], f'empty argument list: {path}')
    return args


def write_null_args(path, args):
    path.write_bytes(b'\0'.join(os.fsencode(value) for value in args) + b'\0')


def option_values(args, option):
    values = []
    for index, value in enumerate(args):
        if value == option:
            require(index + 1 < len(args), f'missing value after {option}')
            values.append(args[index + 1])
    return values


def one_value(args, option):
    values = option_values(args, option)
    require(len(values) == 1, f'expected exactly one {option}, found {len(values)}')
    return values[0]


def parse_fragment_args(args):
    fragments = []
    current = {'type': '0', 'name': None, 'board_id': {}}
    index = 0
    while index < len(args):
        value = args[index]
        if value in {'--ramdisk_type', '--ramdisk_name'}:
            require(index + 1 < len(args), f'missing value after {value}')
            key = 'type' if value == '--ramdisk_type' else 'name'
            current[key] = args[index + 1]
            index += 2
            continue
        board_match = re.fullmatch(r'--board_id([0-9]|1[0-5])', value)
        if board_match:
            require(index + 1 < len(args), f'missing value after {value}')
            current['board_id'][int(board_match.group(1))] = int(args[index + 1], 0)
            index += 2
            continue
        if value == '--vendor_ramdisk_fragment':
            require(index + 1 < len(args), f'missing value after {value}')
            require(current['name'] is not None, 'ramdisk fragment has no --ramdisk_name')
            board_id = tuple(current['board_id'].get(board, 0) for board in range(16))
            fragments.append({
                'type': int(current['type'], 0),
                'name': current['name'],
                'board_id': board_id,
                'path': Path(args[index + 1]),
            })
            current = {'type': '0', 'name': None, 'board_id': {}}
            index += 2
            continue
        index += 1
    return fragments


def validate_unpack_args(args, image):
    for option in ('--vendor_boot', '--output', '-o'):
        require(option not in args, f'unpacked arguments unexpectedly contain {option}')
    require(one_value(args, '--header_version') == str(image['version']),
            'unpacked header version does not match the image')
    require(int(one_value(args, '--pagesize'), 0) == image['page_size'],
            'unpacked page size does not match the image')
    require(int(one_value(args, '--base'), 0) == 0, 'unpacked base address is not zero')
    for option, key in (
        ('--kernel_offset', 'kernel_address'),
        ('--ramdisk_offset', 'ramdisk_address'),
        ('--tags_offset', 'tags_address'),
        ('--dtb_offset', 'dtb_address'),
    ):
        require(int(one_value(args, option), 0) == image[key],
                f'unpacked {option} does not match the image')
    require(one_value(args, '--vendor_cmdline') == image['cmdline'],
            'unpacked vendor command line does not match the image')
    require(one_value(args, '--board') == image['product_name'],
            'unpacked board name does not match the image')
    require(Path(one_value(args, '--dtb')).read_bytes() == image['dtb'],
            'unpacked DTB does not match the image')
    require(Path(one_value(args, '--vendor_bootconfig')).read_bytes() == image['bootconfig'],
            'unpacked bootconfig does not match the image')
    fragments = parse_fragment_args(args)
    require(len(fragments) == len(image['fragments']),
            'unpacked ramdisk fragment count does not match the image')
    for index, (actual, expected) in enumerate(zip(fragments, image['fragments'])):
        require(actual['type'] == expected['type'], f'ramdisk type mismatch at fragment {index}')
        require(actual['name'] == expected['name'], f'ramdisk name mismatch at fragment {index}')
        require(actual['board_id'] == expected['board_id'],
                f'ramdisk board ID mismatch at fragment {index}')
        require(actual['path'].read_bytes() == expected['content'],
                f'ramdisk content mismatch at fragment {index}')
    return fragments


def file_sha256(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(block)
    return digest.hexdigest()


def input_manifest(dist, source):
    entries = []
    for path in sorted(dist.rglob('*')):
        if path.is_symlink():
            entries.append([str(path), f'symlink:{os.readlink(path)}'])
        elif path.is_file():
            entries.append([str(path), file_sha256(path)])
    entries.append([str(source), file_sha256(source)])
    return entries


def run_checked(command, **kwargs):
    result = subprocess.run([str(value) for value in command], **kwargs)
    if result.returncode != 0:
        raise Fail(f'command failed with status {result.returncode}: {shlex.join(map(str, command))}')
    return result


def command_output(command):
    result = subprocess.run(
        [str(value) for value in command],
        check=False,
        capture_output=True,
        text=True,
    )
    require(result.returncode == 0,
            f'command failed with status {result.returncode}: {shlex.join(map(str, command))}: '
            f'{result.stderr.strip()}')
    return result.stdout.strip()


def normalize_git_url(url):
    normalized = url.rstrip('/')
    return normalized[:-4] if normalized.endswith('.git') else normalized


def verify_output(source, output, ramdisk_path, ramdisk_type, ramdisk_name):
    fixed_keys = (
        'version', 'page_size', 'kernel_address', 'ramdisk_address', 'cmdline',
        'tags_address', 'product_name', 'dtb_address', 'dtb', 'bootconfig',
    )
    for key in fixed_keys:
        require(output[key] == source[key], f'output changed preserved field: {key}')
    require(len(output['fragments']) == len(source['fragments']) + 1,
            'output does not contain exactly one additional ramdisk fragment')
    for index, expected in enumerate(source['fragments']):
        actual = output['fragments'][index]
        for key in ('type', 'name', 'board_id', 'content'):
            require(actual[key] == expected[key],
                    f'output changed preserved ramdisk fragment {index}: {key}')
    added = output['fragments'][-1]
    expected_type = {'none': 0, 'platform': 1, 'recovery': 2, 'dlkm': 3}[ramdisk_type]
    require(added['type'] == expected_type, 'output has the wrong added ramdisk type')
    require(added['name'] == ramdisk_name, 'output has the wrong added ramdisk name')
    require(added['board_id'] == (0,) * 16, 'added ramdisk board IDs are not zero')
    require(added['content'] == ramdisk_path.read_bytes(), 'output changed the added ramdisk content')


def main():
    parser = __import__('argparse').ArgumentParser(
        prog='prepare-ubports-kernel.sh',
        description='Plan or execute a footerless vendor_kernel_boot v4 repack with one added ramdisk fragment.'
    )
    parser.add_argument('--build-root', default=os.environ['BUILD_ROOT'])
    parser.add_argument('--tools', default='')
    parser.add_argument('--bootimg-tools', required=True)
    parser.add_argument('--source-image', default='')
    parser.add_argument('--output-dir', required=True)
    parser.add_argument('--ramdisk-type', required=True,
                        choices=('none', 'platform', 'recovery', 'dlkm'))
    parser.add_argument('--ramdisk-name', required=True)
    parser.add_argument('--ramdisk-file', required=True)
    parser.add_argument('--execute', action='store_true')
    args = parser.parse_args()

    repo = Path(os.environ['REPO_ROOT']).resolve()
    build_root = Path(args.build_root).resolve()
    tools = Path(args.tools).resolve() if args.tools else build_root / os.environ['UBPORTS_ADAPTATION_TOOLS_ROOT']
    bootimg_tools = Path(args.bootimg_tools).resolve()
    dist = (build_root / 'kernel' / os.environ['KERNEL_DIST_DIR']).resolve()
    source_path = Path(args.source_image).resolve() if args.source_image else dist / 'vendor_kernel_boot.img'
    output_dir = Path(args.output_dir).resolve()
    ramdisk_path = Path(args.ramdisk_file).resolve()
    mkbootimg = bootimg_tools / 'mkbootimg.py'
    unpack_bootimg = bootimg_tools / 'unpack_bootimg.py'

    require(build_root.is_dir(), f'build root not found: {build_root}')
    require(dist.is_dir(), f'Kleaf dist not found: {dist}')
    require(tools.is_dir(), f'adaptation tools checkout not found: {tools}')
    require(bootimg_tools.is_dir(), f'bootimg tools directory not found: {bootimg_tools}')
    require(mkbootimg.is_file() and unpack_bootimg.is_file(),
            f'bootimg tools must contain mkbootimg.py and unpack_bootimg.py: {bootimg_tools}')
    require((bootimg_tools / '.git').is_dir(), f'bootimg tools are not a Git checkout: {bootimg_tools}')
    bootimg_revision = command_output(['git', '-C', bootimg_tools, 'rev-parse', 'HEAD'])
    require(bootimg_revision == os.environ['UBPORTS_BOOTIMG_TOOLS_REVISION'],
            f'bootimg tools revision {bootimg_revision} does not match the reviewed pin')
    bootimg_url = command_output(['git', '-C', bootimg_tools, 'remote', 'get-url', 'origin'])
    require(normalize_git_url(bootimg_url) == normalize_git_url(os.environ['UBPORTS_BOOTIMG_TOOLS_URL']),
            f'bootimg tools origin {bootimg_url} does not match the reviewed origin')
    require(source_path.is_file() and source_path.stat().st_size > 0,
            f'source image not found or empty: {source_path}')
    require(ramdisk_path.is_file() and ramdisk_path.stat().st_size > 0,
            f'added ramdisk file not found or empty: {ramdisk_path}')
    validate_fragment_name(args.ramdisk_name, allow_empty=False)
    require(not is_within(build_root, repo) or build_root == repo / 'workdir',
            'a build root inside the repository must be exactly <repo>/workdir')
    require(is_within(output_dir, build_root) and output_dir != build_root,
            f'output directory must be a child of the build root: {build_root}')
    for protected in (dist, tools, bootimg_tools):
        require(not is_within(output_dir, protected) and not is_within(protected, output_dir),
                f'output directory overlaps protected input: {protected}')
    if output_dir.exists():
        require(output_dir.is_dir() and not any(output_dir.iterdir()),
                f'output directory exists and is not empty: {output_dir}')

    source = parse_vendor_image(source_path)
    require(source['dtb'], 'source vendor_kernel_boot image has no DTB')
    require(source['fragments'], 'source vendor_kernel_boot image has no ramdisk fragments')
    require(args.ramdisk_name not in {fragment['name'] for fragment in source['fragments']},
            f'duplicate ramdisk name: {args.ramdisk_name}')
    before = input_manifest(dist, source_path)

    environment = dict(os.environ, BUILD_ROOT=str(build_root))
    run_checked([repo / 'scripts/verify-kernel-artifacts.sh'], env=environment)
    run_checked([repo / 'scripts/validate-adaptation-tools.sh', tools], env=environment)

    output_dir.mkdir(parents=True, exist_ok=True)
    require(not any(output_dir.iterdir()), f'output directory is not empty: {output_dir}')
    source_unpack = output_dir / 'source'
    source_args_path = output_dir / 'source.args'
    with source_args_path.open('wb') as handle:
        run_checked([
            sys.executable, unpack_bootimg,
            '--boot_img', source_path,
            '--out', source_unpack,
            '--format', 'mkbootimg', '-0',
        ], stdout=handle)
    source_args = read_null_args(source_args_path)
    validate_unpack_args(source_args, source)

    output_image = output_dir / 'vendor_kernel_boot.img'
    final_args = source_args + [
        '--ramdisk_type', args.ramdisk_type,
        '--ramdisk_name', args.ramdisk_name,
        '--vendor_ramdisk_fragment', str(ramdisk_path),
        '--vendor_boot', str(output_image),
    ]
    final_args_path = output_dir / 'command.args'
    write_null_args(final_args_path, final_args)
    command = [sys.executable, mkbootimg] + final_args
    command_text = shlex.join(map(str, command))
    (output_dir / 'command.txt').write_text(command_text + '\n')
    print(command_text)

    if not args.execute:
        require(input_manifest(dist, source_path) == before, 'input artifacts changed during planning')
        print(f'Plan only; no image generated. Arguments: {final_args_path}')
        print('Input artifacts are unchanged.')
        return

    result = subprocess.run([str(value) for value in command])
    require(input_manifest(dist, source_path) == before, 'input artifacts changed during execution')
    require(result.returncode == 0, f'mkbootimg failed with status {result.returncode}')
    require(output_image.is_file() and output_image.stat().st_size > 0,
            f'mkbootimg did not produce output: {output_image}')

    output = parse_vendor_image(output_image)
    verify_output(source, output, ramdisk_path, args.ramdisk_type, args.ramdisk_name)
    verify_unpack = output_dir / 'verify'
    verify_args_path = output_dir / 'verify.args'
    with verify_args_path.open('wb') as handle:
        run_checked([
            sys.executable, unpack_bootimg,
            '--boot_img', output_image,
            '--out', verify_unpack,
            '--format', 'mkbootimg', '-0',
        ], stdout=handle)
    validate_unpack_args(read_null_args(verify_args_path), output)
    require(input_manifest(dist, source_path) == before, 'input artifacts changed during verification')
    print(f'Wrapper output verification passed (static only): {output_image}')
    print('Preserved header fields, DTB, bootconfig, existing fragments and board IDs; added fragment verified.')
    print('Input artifacts are unchanged. No AVB footer, boot test, or hardware test was performed.')


try:
    main()
except Fail as error:
    print(f'error: {error}', file=sys.stderr)
    raise SystemExit(1) from error
except (OSError, ValueError, struct.error) as error:
    print(f'error: {error}', file=sys.stderr)
    raise SystemExit(1) from error
PY
