#!/usr/bin/env bash
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

need_commands python3 patch git
find "${REPO_ROOT}/scripts" "${REPO_ROOT}/tests" -type f -name '*.sh' -print0 | xargs -0 -n1 bash -n
if command -v shellcheck >/dev/null 2>&1; then
    shellcheck -e SC1091 "${REPO_ROOT}"/scripts/*.sh "${REPO_ROOT}"/tests/*.sh
fi
python3 - "${REPO_ROOT}" <<'PY'
import pathlib
import re
import subprocess
import sys
import tomllib
import xml.etree.ElementTree as ET

root = pathlib.Path(sys.argv[1])
for line in (root / 'versions.env').read_text().splitlines():
    if '_REVISION=' in line:
        value = line.split('=', 1)[1].strip().strip('"')
        if not re.fullmatch(r'[0-9a-f]{40}', value):
            raise SystemExit(f'invalid pinned revision: {line}')
manifest = ET.parse(root / 'manifests/shiba.xml').getroot()
projects = manifest.findall('project')
paths = [project.attrib['path'] for project in projects]
if len(paths) != len(set(paths)):
    raise SystemExit('duplicate project path in manifests/shiba.xml')
required = {
    'device/halium/halium_arm64',
    'device/google/shiba',
    'device/google/shusky',
    'device/google/zuma',
    'device/google/shusky-kernels',
    'hybris-patches',
}
if not required.issubset(paths):
    raise SystemExit(f'missing required projects: {sorted(required - set(paths))}')
for project in projects:
    revision = project.attrib.get('revision', '')
    if not re.fullmatch(r'[0-9a-f]{40}', revision):
        raise SystemExit(f'unpinned project revision: {project.attrib}')
expected_overrides = {
    'Halium/hybris-patches',
    'Halium/android_vendor_halium_config',
    'Halium/halium-devices',
    'Halium/audioflingerglue',
    'Halium/droidmedia',
    'Halium/android_vendor_halium_hardware',
    'Halium/libhybris',
    'Halium/android',
    'Halium/android_external_selinux_stubs',
    'Halium/halium_external_libarchive',
}
override_names = [element.attrib.get('name', '') for element in manifest.findall('remove-project')]
if len(override_names) != len(set(override_names)) or set(override_names) != expected_overrides:
    raise SystemExit(f'Halium overrides do not match the pinned upstream overlaps: {override_names}')
project_names = {project.attrib['name'] for project in projects}
if not expected_overrides.issubset(project_names):
    raise SystemExit('every upstream overlap must retain an explicit pinned project')
build_kernel = (root / 'scripts/build-kernel.sh').read_text()
required_build_flags = [
    '--config=use_source_tree_aosp',
    '--config=no_download_gki_fips140',
    '--defconfig_fragment=//private/devices/google/shusky:halium_defconfig',
    '--user_kmi_symbol_lists=//private/devices/google/shusky:halium_symbols',
    '--notrim',
    '--nokmi_symbol_list_strict_mode',
]
for flag in required_build_flags:
    if flag not in build_kernel:
        raise SystemExit(f'missing required kernel build flag: {flag}')
if '--use_prebuilt_gki=false' in build_kernel:
    raise SystemExit('do not pass --use_prebuilt_gki=false through the Kleaf wrapper')
if '--nokmi_symbol_list_violations_check' in build_kernel:
    raise SystemExit('do not disable the runtime KMI violations check')
halium_options = dict(
    line.split('=', 1)
    for line in (root / 'kernel/halium.config').read_text().splitlines()
    if line.startswith('CONFIG_')
)
if 'CONFIG_MEMCG_SWAP' in halium_options:
    raise SystemExit('CONFIG_MEMCG_SWAP is not declared by the pinned Linux 6.1 kernel')
for option in ('CONFIG_MEMCG', 'CONFIG_SWAP'):
    if halium_options.get(option) != 'y':
        raise SystemExit(f'missing required kernel config option: {option}=y')
if 'CONFIG_BT_HCIVHCI' in halium_options:
    raise SystemExit('CONFIG_BT_HCIVHCI must remain in the device-only fragment')
module_fragment = (root / 'kernel/halium-modules.config').read_text().splitlines()
if module_fragment != ['CONFIG_BT_HCIVHCI=m']:
    raise SystemExit('unexpected device-only kernel module fragment')
expected_symbols = [
    '[abi_symbol_list]',
    'bt_err',
    'hci_alloc_dev_priv',
    'hci_free_dev',
    'hci_recv_frame',
    'hci_register_dev',
    'hci_resume_dev',
    'hci_suspend_dev',
    'hci_unregister_dev',
]
symbol_lines = [
    line.strip()
    for line in (root / 'kernel/halium.symbols').read_text().splitlines()
    if line.strip()
]
if symbol_lines != expected_symbols:
    raise SystemExit('unexpected Halium KMI symbol list')
with (root / 'REUSE.toml').open('rb') as handle:
    reuse = tomllib.load(handle)
if reuse.get('version') != 1 or not reuse.get('annotations'):
    raise SystemExit('invalid REUSE.toml')
files = subprocess.check_output(
    ['git', '-C', str(root), 'ls-files', '--cached', '--others', '--exclude-standard'],
    text=True,
).splitlines()
forbidden = [path for path in files if path.lower().endswith(('.img', '.apk', '.so', '.ko', '.bin', '.zip'))]
if forbidden:
    raise SystemExit(f'proprietary or binary artifacts must not be committed: {forbidden}')
PY
"${REPO_ROOT}/tests/test-patches.sh"
"${REPO_ROOT}/tests/test-halium-patches.sh"
"${REPO_ROOT}/tests/test-sync-scripts.sh"
"${REPO_ROOT}/tests/test-build-scripts.sh"
"${REPO_ROOT}/tests/test-prepare-shiba-kernel.sh"
"${REPO_ROOT}/tests/test-kernel-artifacts.sh"
"${REPO_ROOT}/tests/test-kernel-inventory.sh"
"${REPO_ROOT}/tests/test-module-load-order.sh"
"${REPO_ROOT}/tests/test-dtbo-driver-inventory.sh"
"${REPO_ROOT}/tests/test-dtbo-warning-triage.sh"
"${REPO_ROOT}/tests/test-adaptation-tools.sh"
"${REPO_ROOT}/tests/test-prepare-ubports-kernel.sh"
git -C "${REPO_ROOT}" diff --check
printf 'Static verification passed\n'
