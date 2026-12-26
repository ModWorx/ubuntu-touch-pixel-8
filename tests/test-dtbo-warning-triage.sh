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
base_stderr = 'base: Warning (unit_address_vs_reg): /odm/sensor@0: node has a unit name, but no reg or ranges property\n'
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
before = {path: hashlib.sha256(path.read_bytes()).hexdigest() for path in (report_path, dts_path)}
result = subprocess.run([
    sys.executable, str(script), '--report', str(report_path), '--base', '0',
    '--dts', str(dts_path), '--output', str(output_path),
], capture_output=True, text=True)
if result.returncode:
    print(result.stdout)
    print(result.stderr, file=sys.stderr)
    raise SystemExit('warning triage fixture failed')
assert 'base-00: added=6 removed=0' in result.stdout, result.stdout
assert 'base-01: added=1 removed=0' in result.stdout, result.stdout
assert "'with-reg': 1" in result.stdout, result.stdout
assert "'no-reg': 1" in result.stdout, result.stdout
assert '/gpa7' in result.stdout, result.stdout
assert 'provider #interrupt-cells = <0x03>' in result.stdout, result.stdout
report_text = output_path.read_text()
assert '/bus@1000/device@0' in report_text, report_text
assert '/bus@1000/other@0' in report_text, report_text
assert 'parent=/odm' in report_text, report_text
assert 'interrupts = <0x03 0x00>;' in report_text, report_text
assert '## input_hash_changes=[]' in report_text, report_text
for path, digest in before.items():
    assert hashlib.sha256(path.read_bytes()).hexdigest() == digest, path
print('DTBO warning triage tests passed')
PY
