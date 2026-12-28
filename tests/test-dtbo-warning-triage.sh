#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEST_ROOT="$(mktemp -d)"
trap 'rm -rf "${TEST_ROOT}"' EXIT

python3 - "${REPO_ROOT}" "${TEST_ROOT}" <<'PY'
import hashlib
import json
import subprocess
import sys
from pathlib import Path

repo = Path(sys.argv[1])
root = Path(sys.argv[2])
script = repo / 'scripts/dtbo_warning_triage.py'
report_path = root / 'dtbo-merge.json'
dts_path = root / 'merged-00.dts'
base_dts_path = root / 'base-00.dts'
output_path = root / 'warning-triage-00.txt'
dts_path.write_text('''/dts-v1/;
/ {
    #address-cells = <0x02>;
    #size-cells = <0x01>;
    gpa7: gpa7 {
        interrupt-controller;
        #interrupt-cells = <0x03>;
        phandle = <0x01>;
    };
    rootevent@0 {
        irq-src-reg = <0x00 0x20>;
    };
    odm {
        compatible = "simple-bus";
        ranges;
        goodixfp {
            compatible = "goodix,fingerprint";
            interrupt-parent = <0x01>;
            interrupts = <0x03 0x00>;
            fp-gpio-irq = <0x01 0x03 0x00>;
        };
        sensor@0 {
            compatible = "vendor,sensor";
            i2c-addr = <0x3d>;
        };
        flash@0 {
            compatible = "vendor,flash";
        };
        basea@0 {
            compatible = "vendor,base-a";
        };
        baseb@0 {
            compatible = "vendor,base-b";
        };
    };
    conflicta@2000 {
        compatible = "vendor,conflict-a";
        reg = <0x00 0x2000 0x00 0x100>;
        status = "okay";
    };
    conflictb@2000 {
        compatible = "vendor,conflict-b";
        reg = <0x00 0x2000 0x00 0x100>;
        status = "okay";
    };
    alternativea@3000 {
        compatible = "vendor,alternative-a";
        reg = <0x00 0x3000 0x00 0x100>;
        status = "okay";
    };
    alternativeb@3000 {
        compatible = "vendor,alternative-b";
        reg = <0x00 0x3000 0x00 0x100>;
        status = "disabled";
    };
    bus@1000 {
        reg = <0x00 0x1000 0x00 0x100>;
        device@0 {
            compatible = "vendor,device";
            reg = <0x00>;
        };
        other@0 {
            compatible = "vendor,other";
        };
    };
};
''')
base_dts_path.write_text(dts_path.read_text())
base_stderr = '\n'.join([
    'base: Warning (unit_address_vs_reg): /odm/sensor@0: node has a unit name, but no reg or ranges property',
    'base: Warning (unit_address_vs_reg): /rootevent@0: node has a unit name, but no reg or ranges property',
    'base: Warning (unique_unit_address): /odm/baseb@0: duplicate unit-address (also used in node /odm/basea@0)',
    'base: Warning (unique_unit_address): /conflictb@2000: duplicate unit-address (also used in node /conflicta@2000)',
    'base: Warning (unique_unit_address): /alternativeb@3000: duplicate unit-address (also used in node /alternativea@3000)',
]) + '\n'
merged_stderr = base_stderr + '\n'.join([
    'merged: Warning (avoid_unnecessary_addr_size): /odm: unnecessary #address-cells/#size-cells without "ranges" or child "reg" property',
    'merged: Warning (interrupts_property): /odm/goodixfp:#interrupt-cells: size is (8), expected multiple of 12',
    'merged: Warning (simple_bus_reg): /odm/goodixfp: missing or empty reg/ranges property',
    'merged: Warning (unique_unit_address): /bus@1000/other@0: duplicate unit-address (also used in node /bus@1000/device@0)',
    'merged: Warning (unique_unit_address): /odm/flash@0: duplicate unit-address (also used in node /odm/sensor@0)',
    'merged: Warning (unit_address_vs_reg): /odm/flash@0: node has a unit name, but no reg or ranges property',
]) + '\n'
report = {
    'results': [
        {
            'base': {'index': 0},
            'base_decompilation': {'stderr': base_stderr},
            'dtc_stderr': merged_stderr,
        },
        {
            'base': {'index': 1},
            'base_decompilation': {'stderr': ''},
            'dtc_stderr': 'merged: Warning (simple_bus_reg): /odm/goodixfp: missing or empty reg/ranges property\n',
        },
    ],
}
report_path.write_text(json.dumps(report))
before = {path: hashlib.sha256(path.read_bytes()).hexdigest() for path in (report_path, dts_path, base_dts_path)}
result = subprocess.run([
    sys.executable, str(script), '--report', str(report_path), '--base', '0',
    '--dts', str(dts_path), '--output', str(output_path),
], capture_output=True, text=True)
if result.returncode:
    print(result.stdout)
    print(result.stderr, file=sys.stderr)
    raise SystemExit('warning triage fixture failed')
assert 'base-00: preexisting=5' in result.stdout, result.stdout
assert 'base-01: preexisting=0' in result.stdout, result.stdout
assert 'base-00: added=6 removed=0' in result.stdout, result.stdout
assert 'base-01: added=1 removed=0' in result.stdout, result.stdout
assert 'Pre-existing base warnings: 5' in result.stdout, result.stdout
assert 'unit_address_vs_reg: /; rootevent; no-reg; unit-without-reg' in result.stdout, result.stdout
assert 'Base duplicate-reg available candidates: 1' in result.stdout, result.stdout
assert '/conflictb@2000' in result.stdout, result.stdout
assert len(result.stdout.splitlines()) < 100, result.stdout
assert "'with-reg': 1" in result.stdout, result.stdout
assert "'no-reg': 1" in result.stdout, result.stdout
assert '/gpa7' in result.stdout, result.stdout
assert 'provider #interrupt-cells = <0x03>' in result.stdout, result.stdout
report_text = output_path.read_text()
assert '## pre-existing warnings=5' in report_text, report_text
assert '## pre-existing warning groups' in report_text, report_text
assert 'source_base_dts=' in report_text, report_text
assert '/odm/basea@0' in report_text, report_text
assert '### /odm/basea@0' in report_text, report_text
assert '/odm/baseb@0' in report_text, report_text
assert 'CANDIDATE: 1x /conflictb@2000' in report_text, report_text
assert 'not-an-available-identical-reg-pair: 1x /alternativeb@3000' in report_text, report_text
assert '/bus@1000/device@0' in report_text, report_text
assert '/bus@1000/other@0' in report_text, report_text
assert 'parent=/odm' in report_text, report_text
assert 'interrupts = <0x03 0x00>;' in report_text, report_text
assert '## input_hash_changes=[]' in report_text, report_text
for path, digest in before.items():
    assert hashlib.sha256(path.read_bytes()).hexdigest() == digest, path
rejected = subprocess.run([
    sys.executable, str(script), '--report', str(report_path), '--base', '0',
    '--dts', str(dts_path), '--base-dts', str(base_dts_path),
    '--output', str(base_dts_path),
], capture_output=True, text=True)
assert rejected.returncode == 1, rejected
assert 'output must not overwrite an input report or DTS' in rejected.stderr, rejected.stderr
assert hashlib.sha256(base_dts_path.read_bytes()).hexdigest() == before[base_dts_path]
print('DTBO warning triage tests passed')
PY
