#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import sys
from collections import Counter
from pathlib import Path

WARNING_RE = re.compile(r'Warning \(([^)]+)\): (.*)')
PAIR_RE = re.compile(r'^(/.*?): duplicate unit-address \(also used in node (/.+)\)$')
CELL_RE = re.compile(r'<\s*(0x[0-9a-fA-F]+|[0-9]+)')
SUMMARY_PROPERTIES = (
    'reg', 'ranges', '#address-cells', '#size-cells', 'interrupt-parent',
    'interrupts', '#interrupt-cells', 'phandle', 'status', 'fp-gpio-irq',
    'max777x9,irq-gpio', 'channel', 'i2c-bus', 'i2c-addr', 'node-name',
    'linux,code', 'label', 'rail-name', 'comp', 'dai_id', 'src', 'srcid',
    'in_mul', 'out_mul',
)


def sha256_file(path):
    digest = hashlib.sha256()
    with path.open('rb') as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b''):
            digest.update(chunk)
    return digest.hexdigest()


def warning_counts(text):
    counts = Counter()
    for line in text.splitlines():
        match = WARNING_RE.search(line)
        if match:
            counts[(match.group(1), match.group(2))] += 1
    return counts


def warning_delta(result):
    base = warning_counts(result['base_decompilation']['stderr'])
    merged = warning_counts(result.get('dtc_stderr', ''))
    return merged - base, base - merged


def category_counts(counts):
    categories = Counter()
    for (category, _), count in counts.items():
        categories[category] += count
    return categories


def parse_number(value):
    return int(value, 16) if value.lower().startswith('0x') else int(value, 10)


def first_cell(value):
    match = CELL_RE.search(value)
    return parse_number(match.group(1)) if match else None


def parse_dts(path):
    lines = path.read_text(errors='replace').splitlines()
    nodes = {}
    stack = []
    pending = None
    for number, raw in enumerate(lines, 1):
        text = raw.strip()
        if not text or text.startswith(('//', '/*', '*')):
            continue
        if text.endswith('{') and '=' not in text:
            name = text[:-1].strip()
            name = re.sub(r'^[A-Za-z_][A-Za-z0-9_-]*:\s*', '', name)
            parent = stack[-1]['path'] if stack else ''
            if name == '/':
                node_path = '/'
            elif not parent or parent == '/':
                node_path = '/' + name
            else:
                node_path = parent + '/' + name
            node = {
                'path': node_path,
                'parent': parent or '/',
                'start': number,
                'end': number,
                'props': {},
            }
            nodes[node_path] = node
            stack.append(node)
            pending = None
            continue
        if text.startswith('};'):
            if stack:
                stack[-1]['end'] = number
                stack.pop()
            pending = None
            continue
        if not stack:
            continue
        node = stack[-1]
        if pending is not None:
            pending['value'] += ' ' + text
            if ';' in text:
                node['props'][pending['name']] = pending['value'].split(';', 1)[0].strip()
                pending = None
            continue
        match = re.match(r'([^\s=]+)\s*=\s*(.*)', text)
        if match:
            name, value = match.groups()
            if ';' in value:
                node['props'][name] = value.split(';', 1)[0].strip()
            else:
                pending = {'name': name, 'value': value}
            continue
        match = re.match(r'([A-Za-z0-9#_.,+-]+)\s*;\s*$', text)
        if match:
            node['props'][match.group(1)] = ''
    return lines, nodes


def phandle_nodes(nodes):
    result = {}
    for path, node in nodes.items():
        for name in ('phandle', 'linux,phandle'):
            value = first_cell(node['props'].get(name, ''))
            if value is not None:
                result[value] = path
    return result


def address_kind(path, nodes):
    node = nodes.get(path)
    if node is None:
        return 'missing'
    if 'reg' in node['props']:
        return 'reg'
    if node['props'].get('ranges', ''):
        return 'ranges'
    return 'no-reg'


def compatible(path, nodes):
    node = nodes.get(path)
    if node is None:
        return 'missing'
    values = re.findall(r'"([^"]*)"', node['props'].get('compatible', ''))
    return ','.join(values) if values else '-'


def node_name(path):
    return path.rsplit('/', 1)[-1].split('@', 1)[0]


def node_status(path, nodes):
    node = nodes.get(path)
    if node is None:
        return 'missing'
    value = node['props'].get('status')
    return value.strip().strip('"') if value is not None else 'absent(default-available)'


def node_available(path, nodes):
    return node_status(path, nodes) in {'absent(default-available)', 'ok', 'okay'}


def normalized_reg(path, nodes):
    node = nodes.get(path)
    if node is None:
        return ''
    return ' '.join(node['props'].get('reg', '').split()).lower()


def short(value):
    value = ' '.join(value.split())
    return value if len(value) <= 220 else value[:217] + '...'


def provider_path(path, nodes, phandles):
    node = nodes.get(path)
    if node is None:
        return None
    value = first_cell(node['props'].get('interrupt-parent', ''))
    return phandles.get(value) if value is not None else None


def node_summary(path, nodes, phandles):
    node = nodes.get(path)
    if node is None:
        return [f'{path} [missing]']
    result = [f'{path} [{address_kind(path, nodes)}; {compatible(path, nodes)}]']
    for name in SUMMARY_PROPERTIES:
        if name in node['props']:
            result.append(f'  {name} = {short(node["props"][name])}')
    provider = provider_path(path, nodes, phandles)
    if provider:
        result.append(f'  provider = {provider}')
        provider_node = nodes.get(provider)
        if provider_node:
            result.append(f'  provider #interrupt-cells = {provider_node["props"].get("#interrupt-cells", "missing")}')
    return result


def pair_description(row, nodes):
    left, right, kinds, count = row
    left_parent = nodes.get(left, {}).get('parent', '?')
    right_parent = nodes.get(right, {}).get('parent', '?')
    return (
        f'{count}x {left} [parent={left_parent}; {kinds[0]}; {compatible(left, nodes)}] '
        f'<-> {right} [parent={right_parent}; {kinds[1]}; {compatible(right, nodes)}]'
    )


def pair_resource_description(row, nodes):
    left, right, _, _ = row
    return (
        f'{pair_description(row, nodes)} | left reg={short(normalized_reg(left, nodes) or "<absent>")} '
        f'status={node_status(left, nodes)}; right reg={short(normalized_reg(right, nodes) or "<absent>")} '
        f'status={node_status(right, nodes)}'
    )


def duplicate_reg_candidate(row, nodes):
    left, right, _, _ = row
    left_reg = normalized_reg(left, nodes)
    right_reg = normalized_reg(right, nodes)
    return bool(left_reg) and left_reg == right_reg and node_available(left, nodes) and node_available(right, nodes)


def warning_path(message):
    return message.split(':', 1)[0]


def warning_parent(path, nodes):
    node = nodes.get(path)
    if node is not None:
        return node['parent']
    return path.rsplit('/', 1)[0] or '/'


def group_identity(path, nodes):
    value = compatible(path, nodes)
    if value == '-' and warning_parent(path, nodes) == '/':
        return node_name(path)
    return value


def base_group_key(category, message, nodes):
    path = warning_path(message)
    if category == 'unique_unit_address':
        match = PAIR_RE.match(message)
        if match:
            left, right = match.groups()
            return (
                category, warning_parent(left, nodes), warning_parent(right, nodes),
                group_identity(left, nodes), group_identity(right, nodes),
                address_kind(left, nodes), address_kind(right, nodes),
            )
        return category, 'unparsed', short(message)
    if category == 'unit_address_vs_reg':
        direction = 'reg-without-unit' if 'node has a reg or ranges property' in message else 'unit-without-reg'
        return (
            category, warning_parent(path, nodes), group_identity(path, nodes),
            address_kind(path, nodes), direction,
        )
    return category, path, short(message)


def group_description(key):
    return short(f'{key[0]}: ' + '; '.join(str(value) for value in key[1:]))


def run(args):
    report_path = args.report.resolve()
    report = json.loads(report_path.read_text())
    results = {result['base']['index']: result for result in report['results']}
    if args.base not in results:
        raise ValueError(f'base {args.base} is not present in {report_path}')
    deltas = {index: warning_delta(result) for index, result in results.items()}
    base_counts_by_index = {
        index: warning_counts(result['base_decompilation']['stderr'])
        for index, result in results.items()
    }
    for index in sorted(deltas):
        base_counts = base_counts_by_index[index]
        base_categories = category_counts(base_counts)
        base_category_text = ', '.join(f'{key}={base_categories[key]}' for key in sorted(base_categories))
        print(f'base-{index:02d}: preexisting={sum(base_counts.values())}' + (f' {base_category_text}' if base_category_text else ''))
        added, removed = deltas[index]
        categories = category_counts(added)
        category_text = ', '.join(f'{key}={categories[key]}' for key in sorted(categories))
        print(f'base-{index:02d}: added={sum(added.values())} removed={sum(removed.values())}' + (f' {category_text}' if category_text else ''))
    added, removed = deltas[args.base]
    base_counts = base_counts_by_index[args.base]
    dts_path = (args.dts or report_path.parent / f'merged-{args.base:02d}.dts').resolve()
    base_dts_path = (args.base_dts or report_path.parent / f'base-{args.base:02d}.dts').resolve()
    output_path = (args.output or report_path.parent / f'warning-triage-{args.base:02d}.txt').resolve()
    input_paths = (report_path, dts_path, base_dts_path)
    if output_path in input_paths:
        raise ValueError('output must not overwrite an input report or DTS')
    input_hashes = {path: sha256_file(path) for path in input_paths}
    lines, nodes = parse_dts(dts_path)
    phandles = phandle_nodes(nodes)
    base_lines, base_nodes = parse_dts(base_dts_path)
    base_phandles = phandle_nodes(base_nodes)
    full = [
        f'base={args.base}',
        f'source_report={report_path}',
        f'source_dts={dts_path}',
        f'source_base_dts={base_dts_path}',
    ]
    full.append(f'## pre-existing warnings={sum(base_counts.values())}')
    for (category, message), count in sorted(base_counts.items()):
        full.append(f'{category}: {count}x {message}')
    base_groups = Counter()
    base_paths = set()
    for (category, message), count in base_counts.items():
        base_groups[base_group_key(category, message, base_nodes)] += count
        path = warning_path(message)
        base_paths.add(path)
        if category == 'unique_unit_address':
            match = PAIR_RE.match(message)
            if match:
                base_paths.update(match.groups())
    full.append('## pre-existing warning groups')
    sorted_base_groups = sorted(base_groups.items(), key=lambda item: (-item[1], item[0]))
    for key, count in sorted_base_groups:
        full.append(f'{count}x {group_description(key)}')
    full.append('## pre-existing unique_unit_address pairs')
    base_pair_rows = []
    for (category, message), count in sorted(base_counts.items()):
        if category != 'unique_unit_address':
            continue
        match = PAIR_RE.match(message)
        if match:
            left, right = match.groups()
            kinds = (address_kind(left, base_nodes), address_kind(right, base_nodes))
            row = (left, right, kinds, count)
            base_pair_rows.append(row)
            full.append(pair_resource_description(row, base_nodes))
        else:
            full.append(f'unparsed pair: {count}x {message}')
    base_reg_candidates = [row for row in base_pair_rows if duplicate_reg_candidate(row, base_nodes)]
    full.append('## pre-existing duplicate-reg availability')
    for row in base_pair_rows:
        if 'reg' not in row[2]:
            continue
        label = 'CANDIDATE' if duplicate_reg_candidate(row, base_nodes) else 'not-an-available-identical-reg-pair'
        full.append(f'{label}: {pair_resource_description(row, base_nodes)}')
    full.append('## pre-existing node classification')
    for path in sorted(base_paths):
        full.append(f'### {path}')
        node = base_nodes.get(path)
        if node:
            full.extend(base_lines[node['start'] - 1:node['end']])
        else:
            full.append('NOT FOUND')
        full.extend(node_summary(path, base_nodes, base_phandles))
    print(f'\nPre-existing base warnings: {sum(base_counts.values())}')
    base_categories = category_counts(base_counts)
    for category in sorted(base_categories):
        print(f'  {category}: {base_categories[category]} groups={sum(1 for key in base_groups if key[0] == category)}')
    for key, count in sorted_base_groups[:12]:
        print(f'  {count}x {group_description(key)}')
    if len(sorted_base_groups) > 12:
        print(f'  ... {len(sorted_base_groups) - 12} more groups in the full report')
    print(f'Base duplicate-reg available candidates: {len(base_reg_candidates)}')
    for row in sorted(base_reg_candidates)[:20]:
        print('  ' + pair_resource_description(row, base_nodes))
    if len(base_reg_candidates) > 20:
        print(f'  ... {len(base_reg_candidates) - 20} more candidates in the full report')
    for (category, message), count in sorted(base_counts.items()):
        if category not in {'unique_unit_address', 'unit_address_vs_reg'}:
            print(f'  {count}x {category}: {message}')
    for label, counts in (('added', added), ('removed', removed)):
        full.append(f'## {label} warnings={sum(counts.values())}')
        for (category, message), count in sorted(counts.items()):
            full.append(f'{category}: {count}x {message}')
    for category in sorted(category_counts(added)):
        items = [(message, count) for (cat, message), count in added.items() if cat == category]
        total = sum(count for _, count in items)
        print(f'\n{category}: {total}')
        full.append(f'## {category} node classification')
        if category not in {'unique_unit_address', 'unit_address_vs_reg'}:
            for message, count in sorted(items):
                print(f'  {count}x {message}')
        for message, count in sorted(items):
            path = warning_path(message)
            full.append(f'{count}x {path} [{address_kind(path, nodes)}; {compatible(path, nodes)}]')
    pair_counts = Counter()
    pair_rows = []
    reg_pairs = []
    for (category, message), count in added.items():
        if category != 'unique_unit_address':
            continue
        match = PAIR_RE.match(message)
        if not match:
            pair_counts['unparsed'] += count
            full.append(f'unparsed pair: {count}x {message}')
            continue
        left, right = match.groups()
        kinds = (address_kind(left, nodes), address_kind(right, nodes))
        if 'missing' in kinds:
            key = 'missing'
        elif 'reg' in kinds or 'ranges' in kinds:
            key = 'with-reg'
        else:
            key = 'no-reg'
        pair_counts[key] += count
        row = (left, right, kinds, count)
        pair_rows.append(row)
        if key == 'with-reg':
            reg_pairs.append(row)
    print(f'\nunique_unit_address pairs: {dict(pair_counts)}')
    full.append(f'## unique_unit_address pairs {dict(pair_counts)}')
    for row in sorted(pair_rows):
        full.append(pair_description(row, nodes))
    for row in sorted(reg_pairs)[:30]:
        print('  ' + pair_description(row, nodes))
    if len(reg_pairs) > 30:
        print(f'  ... {len(reg_pairs) - 30} more pairs in the full report')
    address_counts = Counter()
    for (category, message), count in added.items():
        if category == 'unit_address_vs_reg':
            path = warning_path(message)
            direction = 'reg-without-unit' if 'node has a reg or ranges property' in message else 'unit-without-reg'
            address_counts[(direction, address_kind(path, nodes))] += count
    print(f'unit_address_vs_reg classification: {dict(address_counts)}')
    interesting = []
    for (category, message), _ in added.items():
        if category != 'interrupts_property':
            continue
        path = warning_path(message)
        interesting.append(path)
        provider = provider_path(path, nodes, phandles)
        if provider:
            interesting.append(provider)
    interesting = sorted(set(interesting))
    print('\nInterrupt-related merged nodes:')
    full.append('## Interrupt-related merged nodes')
    for path in interesting:
        summary = node_summary(path, nodes, phandles)
        for line in summary[:12]:
            print('  ' + line)
        full.append(f'### {path}')
        node = nodes.get(path)
        if node:
            full.extend(lines[node['start'] - 1:node['end']])
        else:
            full.append('NOT FOUND')
        full.extend(summary)
    input_changes = [str(path) for path, before in input_hashes.items() if sha256_file(path) != before]
    full.append(f'## input_hash_changes={input_changes}')
    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_text('\n'.join(full) + '\n')
    print(f'\nFull report: {output_path}')
    print(f'input_hash_changes: {input_changes}')
    return 0


def main():
    parser = argparse.ArgumentParser(description='Summarize dtc warning deltas without modifying DT artifacts')
    parser.add_argument('--report', type=Path, required=True)
    parser.add_argument('--base', type=int, default=0)
    parser.add_argument('--dts', type=Path)
    parser.add_argument('--base-dts', type=Path)
    parser.add_argument('--output', type=Path)
    args = parser.parse_args()
    try:
        return run(args)
    except (OSError, ValueError, json.JSONDecodeError) as error:
        print(f'dtbo warning triage failed: {error}', file=sys.stderr)
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
