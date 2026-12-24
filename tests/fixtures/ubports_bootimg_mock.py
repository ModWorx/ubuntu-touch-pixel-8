import json
import os
import shlex
import struct
import sys
from pathlib import Path

TYPES = {'none': 0, 'platform': 1, 'recovery': 2, 'dlkm': 3}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def pages(size, page_size):
    return (size + page_size - 1) // page_size


def padded(data, page_size):
    return data + b'\0' * ((page_size - len(data) % page_size) % page_size)


def cstr(value):
    return value.split(b'\0', 1)[0].decode('utf-8')


def values(args, option):
    return [args[index + 1] for index, value in enumerate(args[:-1]) if value == option]


def one(args, option, default=None):
    found = values(args, option)
    require(len(found) <= 1, f'duplicate {option}')
    if found:
        return found[0]
    require(default is not None, f'missing {option}')
    return default


def integer(args, option, default=None):
    return int(one(args, option, default), 0)


def log_call(mode):
    path = os.environ.get('MOCK_BOOTIMG_LOG')
    if path:
        with Path(path).open('a') as handle:
            handle.write(json.dumps({'mode': mode, 'args': sys.argv[1:]}) + '\n')


def fragment_arguments(args):
    fragments = []
    current = {'type': 0, 'name': None, 'board_id': {}}
    index = 0
    while index < len(args):
        value = args[index]
        if value in {'--ramdisk_type', '--ramdisk_name'}:
            require(index + 1 < len(args), f'missing value after {value}')
            if value == '--ramdisk_type':
                raw_type = args[index + 1]
                current['type'] = TYPES.get(raw_type, None)
                if current['type'] is None:
                    current['type'] = int(raw_type, 0)
            else:
                current['name'] = args[index + 1]
            index += 2
            continue
        if value.startswith('--board_id'):
            require(index + 1 < len(args), f'missing value after {value}')
            board = int(value.removeprefix('--board_id'))
            require(0 <= board < 16, f'invalid board ID index: {board}')
            current['board_id'][board] = int(args[index + 1], 0)
            index += 2
            continue
        if value == '--vendor_ramdisk_fragment':
            require(index + 1 < len(args), f'missing value after {value}')
            require(current['name'] is not None, 'fragment name is missing')
            name = current['name']
            require(name != 'default' and len(name.encode()) < 32,
                    f'invalid fragment name: {name}')
            require(name not in {fragment['name'] for fragment in fragments},
                    f'duplicate fragment name: {name}')
            path = Path(args[index + 1])
            content = path.read_bytes()
            require(content, f'empty fragment: {path}')
            fragments.append({
                'type': current['type'],
                'name': name,
                'board_id': tuple(current['board_id'].get(board, 0) for board in range(16)),
                'content': content,
            })
            current = {'type': 0, 'name': None, 'board_id': {}}
            index += 2
            continue
        index += 1
    return fragments


def build_image(args):
    output = Path(one(args, '--vendor_boot'))
    version = integer(args, '--header_version')
    require(version == 4, 'mock only builds vendor v4 images')
    page_size = integer(args, '--pagesize')
    base = integer(args, '--base', '0')
    kernel_offset = integer(args, '--kernel_offset', '0')
    ramdisk_offset = integer(args, '--ramdisk_offset', '0')
    tags_offset = integer(args, '--tags_offset', '0')
    dtb_offset = integer(args, '--dtb_offset', '0')
    cmdline = one(args, '--vendor_cmdline', '').encode()
    board = one(args, '--board', '').encode()
    require(len(cmdline) < 2048 and len(board) < 16, 'header string is too long')
    dtb_path = one(args, '--dtb', '')
    bootconfig_path = one(args, '--vendor_bootconfig', '')
    dtb = Path(dtb_path).read_bytes() if dtb_path else b''
    bootconfig = Path(bootconfig_path).read_bytes() if bootconfig_path else b''
    fragments = fragment_arguments(args)
    require(fragments, 'mock requires at least one fragment')

    ramdisk = b''.join(fragment['content'] for fragment in fragments)
    table = bytearray()
    offset = 0
    for fragment in fragments:
        name = fragment['name'].encode()
        table.extend(struct.pack(
            '<III32s16I', len(fragment['content']), offset, fragment['type'],
            name, *fragment['board_id'],
        ))
        offset += len(fragment['content'])

    header = bytearray(2128)
    header[:8] = b'VNDRBOOT'
    struct.pack_into('<II', header, 8, version, page_size)
    struct.pack_into('<III', header, 16,
                     base + kernel_offset, base + ramdisk_offset, len(ramdisk))
    header[28:28 + len(cmdline)] = cmdline
    struct.pack_into('<I', header, 2076, base + tags_offset)
    header[2080:2080 + len(board)] = board
    struct.pack_into('<II', header, 2096, 2128, len(dtb))
    struct.pack_into('<Q', header, 2104, base + dtb_offset)
    struct.pack_into('<IIII', header, 2112, len(table), len(fragments), 108, len(bootconfig))

    image = b''.join((
        padded(bytes(header), page_size),
        padded(ramdisk, page_size),
        padded(dtb, page_size),
        padded(bytes(table), page_size),
        padded(bootconfig, page_size),
    ))
    output.write_bytes(image)
    if os.environ.get('MOCK_APPEND_TRAILING'):
        with output.open('ab') as handle:
            handle.write(b'TRAILING')
    mutate = os.environ.get('MOCK_MUTATE_SOURCE')
    if mutate:
        with Path(mutate).open('ab') as handle:
            handle.write(b'MUTATED')
    log_call('mkbootimg')


def parse_image(path):
    data = path.read_bytes()
    require(data[:8] == b'VNDRBOOT', 'bad magic')
    version, page_size = struct.unpack_from('<II', data, 8)
    require(version == 4, 'bad version')
    kernel_address, ramdisk_address, ramdisk_size = struct.unpack_from('<III', data, 16)
    cmdline = cstr(data[28:2076])
    tags_address = struct.unpack_from('<I', data, 2076)[0]
    board = cstr(data[2080:2096])
    header_size, dtb_size = struct.unpack_from('<II', data, 2096)
    dtb_address = struct.unpack_from('<Q', data, 2104)[0]
    table_size, count, entry_size, bootconfig_size = struct.unpack_from('<IIII', data, 2112)
    require(header_size == 2128 and entry_size == 108, 'bad header layout')
    require(table_size == count * entry_size, 'bad table size')
    ramdisk_start = page_size * pages(header_size, page_size)
    dtb_start = ramdisk_start + page_size * pages(ramdisk_size, page_size)
    table_start = dtb_start + page_size * pages(dtb_size, page_size)
    bootconfig_start = table_start + page_size * pages(table_size, page_size)
    data_end = bootconfig_start + page_size * pages(bootconfig_size, page_size)
    require(len(data) == data_end, 'image is not footerless')
    fragments = []
    for index in range(count):
        entry = table_start + index * entry_size
        size, offset, ramdisk_type = struct.unpack_from('<III', data, entry)
        name = cstr(data[entry + 12:entry + 44])
        board_id = struct.unpack_from('<16I', data, entry + 44)
        start = ramdisk_start + offset
        fragments.append({
            'size': size,
            'offset': offset,
            'type': ramdisk_type,
            'name': name,
            'board_id': board_id,
            'content': data[start:start + size],
        })
    return {
        'version': version,
        'page_size': page_size,
        'kernel_address': kernel_address,
        'ramdisk_address': ramdisk_address,
        'ramdisk_size': ramdisk_size,
        'cmdline': cmdline,
        'tags_address': tags_address,
        'board': board,
        'dtb_address': dtb_address,
        'dtb': data[dtb_start:dtb_start + dtb_size],
        'bootconfig': data[bootconfig_start:bootconfig_start + bootconfig_size],
        'fragments': fragments,
    }


def unpack_image(args):
    image_path = Path(one(args, '--boot_img'))
    output = Path(one(args, '--out'))
    output.mkdir(parents=True, exist_ok=True)
    image = parse_image(image_path)
    dtb_path = output / 'dtb'
    bootconfig_path = output / 'bootconfig'
    dtb_path.write_bytes(image['dtb'])
    bootconfig_path.write_bytes(image['bootconfig'])
    unpacked_args = [
        '--header_version', str(image['version']),
        '--pagesize', hex(image['page_size']),
        '--base', '0x00000000',
        '--kernel_offset', hex(image['kernel_address']),
        '--ramdisk_offset', hex(image['ramdisk_address']),
        '--tags_offset', hex(image['tags_address']),
        '--dtb_offset', hex(image['dtb_address']),
        '--vendor_cmdline', image['cmdline'],
        '--board', image['board'],
        '--dtb', str(dtb_path),
        '--vendor_bootconfig', str(bootconfig_path),
    ]
    for index, fragment in enumerate(image['fragments']):
        fragment_path = output / f'vendor_ramdisk{index:02}'
        fragment_path.write_bytes(fragment['content'])
        unpacked_args.extend([
            '--ramdisk_type', str(fragment['type']),
            '--ramdisk_name', fragment['name'],
        ])
        for board, value in enumerate(fragment['board_id']):
            if value:
                unpacked_args.extend([f'--board_id{board}', hex(value)])
        unpacked_args.extend(['--vendor_ramdisk_fragment', str(fragment_path)])
    if one(args, '--format', 'info') == 'mkbootimg':
        if '-0' in args:
            sys.stdout.buffer.write(b'\0'.join(os.fsencode(value) for value in unpacked_args) + b'\0')
        else:
            print(shlex.join(unpacked_args))
    else:
        print(f'boot magic: VNDRBOOT\nvendor boot image header version: {image["version"]}')
    log_call('unpack')


def main():
    name = Path(sys.argv[0]).name
    if name == 'mkbootimg.py':
        build_image(sys.argv[1:])
    elif name == 'unpack_bootimg.py':
        unpack_image(sys.argv[1:])
    else:
        raise ValueError(f'copy this mock to mkbootimg.py or unpack_bootimg.py, not {name}')


try:
    main()
except (OSError, ValueError) as error:
    print(f'mock error: {error}', file=sys.stderr)
    raise SystemExit(1) from error
