# Building

## Status

These are experimental build definitions, not a verified reproducible Ubuntu Touch image. Kernel and generic Halium compilation completed externally; device-specific Ubuntu Touch integration remains incomplete. See [STATUS.md](STATUS.md).

## Prerequisites

Use a 64-bit Linux host with at least 16 GB RAM, 32 GB swap and 300 GB free disk space. The definitions default to two parallel jobs because larger job counts can exhaust memory.

On Debian 13, the base packages used during setup were:

```bash
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  bc bison build-essential ccache curl erofs-utils flex g++-multilib gcc-multilib \
  git git-lfs gnupg gperf imagemagick kmod lz4 lzop pngcrush protobuf-compiler \
  python3-protobuf rsync schedtool squashfs-tools unzip wget xz-utils xsltproc xxd zip zstd \
  lib32readline-dev lib32z1-dev libdw-dev libelf-dev libgnutls28-dev libncurses5-dev \
  libsdl1.2-dev libssl-dev libxml2 libxml2-utils zlib1g-dev \
  openjdk-21-jdk android-sdk-libsparse-utils adb fastboot \
  python3-pip python3-venv patch
mkdir -p "$HOME/bin"
curl -fsSL https://storage.googleapis.com/git-repo-downloads/repo -o "$HOME/bin/repo"
chmod 755 "$HOME/bin/repo"
```

The Repo bootstrap and source sync require access to `gerrit.googlesource.com`, `android.googlesource.com`, `github.com` and `gitlab.com`. A raw HTTPS page being readable does not imply that Git or Repo access works.

## Configure

```bash
export PATH="$HOME/bin:$PATH"
./scripts/check-environment.sh
./scripts/verify.sh
```

`BUILD_ROOT` defaults to the ignored `workdir/` directory. `BUILD_JOBS` defaults to `2` and can be overridden in `versions.env` or the environment before sourcing the build scripts.

## Kernel

```bash
./scripts/sync-kernel.sh
./scripts/build-kernel.sh
```

The sync script verifies the top-level manifest against `KERNEL_MANIFEST_REVISION` and writes a fully resolved manifest to `workdir/kernel-pinned.xml` after a successful sync. The build script applies the seven kernel patches, installs `halium.config`, `halium-modules.config` and `halium.symbols`, builds the local AOSP kernel with Kleaf and checks for the expected images in `out/shusky/dist`. The sixth patch only adds cross-references documenting that `eeprom-djinn` and `ois-djinn` share `hsi2c_1` address `0x24`; it does not change DT properties or claim runtime validation. The seventh patch changes the Goodix `interrupts` specifier from two cells to the three cells declared by `gpa7`, and both MAX77729 GPIO parent interrupt specifiers from two cells to the three cells declared by `gpa8`. It preserves the separate GPIO properties and the MAX77729 node's own two-cell interrupt-provider declaration. The existing verified dist predates this source change; a separate rebuild and DTBO comparison are required before claiming that the two warnings are resolved.

The build uses `--config=use_source_tree_aosp` and `--config=no_download_gki_fips140`. The first configuration selects `@//aosp` and disables prebuilt and signed GKI artifacts through `device.bazelrc`; the second disables the optional prebuilt FIPS module. Do not replace the first configuration with command-line `--use_prebuilt_gki=false`: the Kleaf wrapper interprets that as a build number and enables the prebuilt download instead.

External attempts returned HTTP 404 for prebuilt FIPS and GKI artifacts. Building from source takes longer and requires more resources, but avoids those obsolete downloads. AOSP documents `fips140.ko` as optional and intended only for FIPS 140-3 certification, which this port does not claim. Boot, UFS, inline crypto and general hardware behavior still require on-device validation.

The pinned Linux 6.1 kernel no longer declares `CONFIG_MEMCG_SWAP`; swap tracking is integrated into the memory controller. The fragment therefore combines `CONFIG_MEMCG=y` with `CONFIG_SWAP=y` instead of requesting the removed symbol.

The `--defconfig_fragment` option applies the common `halium.config` options to the base GKI and mixed device kernels, preventing configuration-dependent module symbol mismatches. The device-only `halium-modules.config` fragment enables `hci_vhci` only in the mixed kernel, matching its `ZUMA_MODULE_OUTS` declaration and keeping it out of the base kernel. `--user_kmi_symbol_lists` shares `halium.symbols` between the base and mixed kernels so the eight Bluetooth symbols required by unsigned `hci_vhci` modules are included in both raw KMI lists for unsigned-module validation. `--notrim` preserves exports needed by the custom kernel and its modules. `--nokmi_symbol_list_strict_mode` disables only the comparison with the stock Pixel KMI symbol list, which no longer matches this intentionally customized base kernel; the separate KMI violations check remains enabled.

## Halium and LineageOS

```bash
./scripts/sync-halium.sh
SKIP_VENDOR=1 ./scripts/build-halium.sh
```

The Halium sync verifies the top-level manifest, installs `manifests/shiba.xml` as a local manifest and writes `workdir/halium-pinned.xml` after a successful sync without invoking a pager. The build applies the upstream Hybris patches and runs `breakfast halium_arm64 userdebug`, which selects `lineage_halium_arm64-bp4a-userdebug` through LineageOS's `aosp_target_release`. Do not replace this with an obsolete two-part `lunch` combo.

To attempt Pixel vendor images as well, provide an authorized `vendor/google/shiba` tree and run without `SKIP_VENDOR`:

```bash
./scripts/build-halium.sh
```

The vendor path requires `shiba-vendor.mk` and `BoardConfigVendor.mk` in the authorized tree, then applies `patches/halium/0001-shusky-add-halium-shiba-product.patch` with `scripts/apply-halium-patches.sh`. It selects the experimental product with `lunch lineage_halium_shiba "${aosp_target_release}" userdebug` using the three-argument form, not the stock `breakfast shiba` target. The product inherits `vendor/halium/config/halium.mk`, `device-shiba.mk` and the authorized vendor makefile; it does not inherit `common_full_phone.mk` or `aosp_shiba.mk`. This product currently has fixture validation only and has not been compiled.

Package boundaries are deliberate. Upstream reverted `miniafservice` in [commit `51d9faa`](https://github.com/Halium/android_vendor_halium_config/commit/51d9bfaa60dc275e78430961a5ceebb7c1d9c337), and the pinned [audioflingerglue](https://github.com/Halium/audioflingerglue/tree/15327dd9a40b064300835ddfe47c20c133c6d3aa) has no post-Android-10 updates. The pinned [libhybris](https://github.com/Halium/libhybris/tree/7598b31fa22ac0896efe9b0f41290c01283d3d82) root has no Android module definition. Therefore `miniafservice`, `libaudioflingerglue` and core `libhybris` are not added to `PRODUCT_PACKAGES`; static tests reject them pending new Halium 16 evidence. Core Hybris/rootfs integration and audio compatibility remain unresolved, not known build failures.

Before the device lunch, the build calls `scripts/prepare-shiba-kernel.sh`. The preparation script reruns `verify-kernel-artifacts.sh`, requires the `hci_vhci.ko` entry in `vendor_dlkm.modules.load`, and copies the complete verified dist directory into `workdir/halium/device/google/shusky-kernels/6.1`, while preserving unrelated pinned files. It removes execute bits from copied files and compares every copied file against the dist. `SKIP_KERNEL_BUILD=1` and `SKIP_KERNEL_SYNC=1` prevent automatic stock Lineage kernel syncs/builds. Staging affects only ignored `workdir/` content and must never be committed. It is build integration, not packaging or runtime validation. The script stops rather than downloading proprietary files from an unverified source. Vendor files must also match the selected Android build and kernel module ABI.

The selected artifact line is **Kleaf-only**. The staging operation must not be supplemented with stock BP4A boot, DTBO/DTB, ramdisk-module or DLKM files. Before copying, `prepare-shiba-kernel.sh` rejects recognized image, module and kernel binary artifacts outside the verified Kleaf dist; unrelated text metadata remains preserved and still requires separate review. The five-artifact Kleaf dist does not contain `init_boot.img`, `vendor_boot.img` or the VBMeta images; those are separate, still-unselected inputs and must not be inherited implicitly from stock. This is an architecture decision, not a claim that the current staging produces a complete or bootable Pixel 8 image.

## Read-only Kleaf inventory

`scripts/kernel_inventory.py` is an analysis tool, not a build or staging step. It reads the verified Kleaf dist and Bazel outputs, writes reports only to the selected ignored `workdir/` directory, and does not invoke Kleaf, compile sources, flash a device or modify an input image. The KMI report compares every ELF `__versions` record with the base, mixed, dist and per-module `Module.symvers` maps. It preserves missing providers, CRC mismatches, conflicting CRCs and duplicate providers as separate statuses. It also checks vermagic, dependencies, load lists and module hashes against the available ramdisk/DLKM sources.

On the external PC, after checking out this PR branch, run the following from the repository root. The full image mode requires `lz4`, `debugfs` and, only for sparse images, `simg2img`; do not install or substitute unverified tools silently.

```bash
ROOT=/home/michael/src/ubuntu-touch-pixel-8
cd "$ROOT"
D="$ROOT/workdir/kernel/out/shusky/dist"
BAZEL="$ROOT/workdir/kernel/out/bazel/output_user_root/8558d3466cfafb5019cf5d9b0b47af35/execroot/__main__/bazel-out/k8-fastbuild/bin"
TOOLS="$ROOT/workdir/kernel/prebuilts/kernel-build-tools/linux-x86/bin"
BOOT_TOOLS="$ROOT/workdir/android_system_tools_mkbootimg"
OUT="$ROOT/workdir/ubports-android16/kleaf-inventory"
LZ4="$(command -v lz4)" || { printf 'lz4 is required for fresh ramdisk extraction\n' >&2; exit 1; }
command -v debugfs >/dev/null || { printf 'debugfs is required for DLKM extraction\n' >&2; exit 1; }

python3 scripts/kernel_inventory.py kmi \
  --dist "$D" \
  --bazel-bin "$BAZEL" \
  --boot-tools "$BOOT_TOOLS" \
  --lz4 "$LZ4" \
  --ramdisk-cpio "$ROOT/workdir/ubports-android16/ramdisk-compare/kleaf-ramdisk.cpio" \
  --output "$OUT/kmi"
```

For a static reverse-trigger review of possible module loads before a named consumer, run:

```bash
python3 scripts/module_load_order.py \
  --image "$D/vendor_kernel_boot.img" \
  --inventory "$OUT" \
  --target pkvm_s2mpu_v9 \
  --consumer gsa
```

This reads the generated `modules.dep`, `modules.load`, `modules.softdep` and `modules.alias` from the derived CPIO only after verifying both the current image hash against the fresh inventory and the derived CPIO hash against its sole fresh image fragment. It reports hard/soft reverse-trigger consumers, load-list lines and consumer-softdep alias matches as JSON. Load-list lines are not effective load order because hard dependencies can load a module earlier. Comment lines and concatenated newc archives are handled. Alias records rejected by the pinned three-token callback are counted and sampled as skipped, matching the pinned `ParseCfg` behavior of ignoring callback failure. This is not proof of successful `insmod`, driver probing, runtime power management or hardware behavior.

The fresh ramdisk and DLKM extraction uses temporary directories and read-only tools. Before/after SHA-256 values for the watched input images are recorded as `input_hash_changes`. The separately supplied `kleaf-ramdisk.cpio` and the staging tar archives are also compared, but their reports are labelled as derived/staging sources rather than confused with fresh image extraction. Review at least:

```bash
sed -n '1,240p' "$OUT/kmi/kmi-summary.json"
sed -n '1,120p' "$OUT/kmi/kmi-issues.jsonl"
sed -n '1,200p' "$OUT/kmi/kmi-archives.json"
```

`kmi-records.jsonl` contains every versioned symbol reference and its provider status; `kmi-issues.jsonl` contains the combined deviations and namespace problems; `kmi-map-conflicts.json` contains base/mixed/dist map conflicts. The combined `ok` status only means a match in at least one inspected map. `base_kernel_map_status` and `mixed_kernel_map_status` are recorded separately because the authoritative map role must be established from the Kleaf outputs, not guessed. Pinned modpost explicitly synthesizes `module_layout`; that record is excluded only from the final-ELF undefined-symbol anomaly comparison. Optional softdep targets are reported separately from hard dependency failures and classified against `modules.builtin`; targets absent from both still require source/config review. A zero exit status means that the inventory completed, not that all statuses are `ok`. The external PC has supplied a corrected real KMI report with no hard dependency, builtin or remaining ELF anomalies. [KMI_SOFTDEPS.md](KMI_SOFTDEPS.md) classifies all nine optional targets using real ELF metadata, mixed config, generated ramdisk metadata, load-order analysis and pinned source: five are covered by current static evidence, GSA has a confirmed incomplete legacy hint and provider-after-consumer order without a demonstrated functional failure, and three optional absences remain unresolved. The review entries remain visible and none is promoted to a hard failure. Exact pinned init/bootconfig behavior and generated image metadata are now inspected; runtime probing remains a separate gate. These are static results, not runtime module-loading validation.

For the Shiba MP DTBO, first run the preflight without applying an overlay:

```bash
python3 scripts/kernel_inventory.py dtbo \
  --dist "$D" \
  --tools "$TOOLS" \
  --output "$OUT/dtbo"
python3 - "$OUT/dtbo/dtbo-merge.json" <<'PY'
import json
import sys
report = json.load(open(sys.argv[1]))
print(report['ufdt_help'])
for piece in report['base_pieces']:
    print(piece['index'], piece['offset'], piece['size'], piece['named_matches'])
PY
```

This verifies FDT magic/`totalsize` boundaries and matches the pieces against the named dist DTBs. Inspect the printed `ufdt_apply_overlay` help and confirm the base/overlay/output argument order. Only after that review, rerun the same command with `--apply-overlays` added before `--output`:

```bash
python3 scripts/kernel_inventory.py dtbo \
  --dist "$D" \
  --tools "$TOOLS" \
  --apply-overlays \
  --output "$OUT/dtbo"
```

The resulting `dtbo-merge.json` and `merged-*.dts` files provide static compatible/property inventories for every tested base. The report splits dtc’s literal `\0` string-list separators and compares base, overlay, input-union and merged compatible sets in both directions. Differences can be intentional property replacements and require target-source review; they are not automatically data loss. Libufdt applies overlay fragments rather than arbitrary overlay-root properties, so `board_id` and `board_rev` can remain selection metadata outside the merged root. At `4d8a2f9`, the external PC rerun reported for each of four bases 160 base values, 48 overlay values, a 208-value input union and 206 merged values. The only absent input values were `google,zuma` and `samsung,s6e3hc3`, with no merged-only values. The root fragment replaces the former root compatible; binary fixups map overlay fragments 84 and 86 to the same `drmdsim0` target, where the later `google,bigsurf` property replaces `samsung,s6e3hc3`. Each merged decompilation returned success but emitted 931 warning lines, which are classified separately below and in [DTBO_WARNINGS.md](DTBO_WARNINGS.md). These results do not select the bootloader's base DTB, prove a correct merged runtime tree, or demonstrate driver probing. Container structure and selection metadata are checked separately below. The default overlay is `zuma-shiba-mp.dtbo`; use `--overlay` only for a separately reviewed overlay.

### DTBO container and selection metadata

After the apply-stage report exists, strictly parse the real container and cross-check it against that report:

```bash
python3 scripts/kernel_inventory.py dtbo-container \
  --image "$D/dtbo.img" \
  --merge-report "$OUT/dtbo/dtbo-merge.json" \
  --expect-entries 19 \
  --require-overlay-selection-match \
  --output "$OUT/dtbo/container-inventory.json"
```

The parser validates the big-endian DT-table header/entries, exact file and payload bounds, non-overlapping payloads, zero-filled gaps, every FDT structure/strings block, and direct-root properties. It requires exactly one payload to match the individual overlay by hash and bytes, verifies every base piece and named base against `dtb.img`, and checks all input hashes before/after. Packed payload offsets need not be absolutely 4-byte aligned, matching the official `mkdtimg` writer; alignment is reported but not imposed. Output inside the verified dist or over an input is rejected.

At `a136e46`, the real PC run returned zero. The image SHA-256 is `2b2c934b6cc1dd01f81e7927410c7b8221f6819ae755519b8e2dac4b50e8532b`, with 19 entries, total size 2,131,921, page size 4096 and contiguous layout. Entry 18 alone matches overlay SHA-256 `9901cce2681468737ab256c668d6b23b50d3e8e583e341627125769ca6ab9d19` byte-for-byte; its `id=0x40306`/`rev=0x10000` match its root `board_id`/`board_rev`, and all custom words are zero. The four base pieces are byte-correct but are generic `google,zuma` analysis DTBs without root selection metadata. The resulting `unproven_base_roots_lack_selection_metadata` status is intentional: neither these merges nor overlay-root consistency proves the bootloader's actual base/overlay choice. See [DTBO_DRIVERS.md](DTBO_DRIVERS.md) for the complete relationship and limits.

### Compatible-to-driver inventory

After the apply-stage inventory and KMI archive report exist, map the input compatible values against generated module aliases and pinned source literals:

```bash
python3 scripts/dtbo_driver_inventory.py \
  --dist "$D" \
  --inventory "$OUT" \
  --source-root "$ROOT/workdir/kernel" \
  --output "$OUT/dtbo/driver-inventory.json" \
  --work "$OUT"
```

This requires `debugfs`, plus `simg2img` for sparse DLKM images. It verifies the boot image against the KMI inventory and the derived CPIO against the fresh fragment, reads boot/system/vendor `modules.alias`, maps alias module names to dist paths, and searches the pinned source only for values without an alias match, prioritizing OF-match, reserved-memory and compatible-API contexts over unrelated literals. A C-aware lexer ignores comments and character literals, so unmatched quotes in comments cannot hide real source strings. The full JSON records every value, per-base merged presence, alias/source candidates and input-hash checks; the terminal prints only counts and review values. Progress is printed while the source search runs. Alias and literal matches remain review candidates, not proof of binding or runtime probing; macro-generated compatibles, custom software nodes and binding-only values can remain unresolved for manual classification. The output and temporary files stay outside the verified dist. [DTBO_DRIVERS.md](DTBO_DRIVERS.md) records the manual classification of every non-artifact-alias value, the two replacements, the legacy/binding-only nodes and the limits between source matching, artifact evidence, external consumers and runtime binding.

### Compact DTBO warning triage

Run the read-only warning delta report from the repository root after the apply-stage inventory:

```bash
python3 scripts/dtbo_warning_triage.py --report "$OUT/dtbo/dtbo-merge.json"
```

The default selects base 0, reads `merged-00.dts` and `base-00.dts` beside the report and writes `warning-triage-00.txt` in that same ignored inventory directory. Use `--base`, `--dts`, `--base-dts` and `--output` to select another result or destination. The terminal prints per-base pre-existing/added/removed counts, the twelve largest compatible-aware pre-existing groups (using node names for root software nodes without a `compatible`), available identical-`reg` review candidates plus non-address warnings, and the overlay-added details. The full report retains every pre-existing, added and removed message, grouped base warnings and pairs, normalized `reg`/`status` availability comparisons, complete decompiled blocks and summaries for warned base nodes, and the relevant merged interrupt nodes. It verifies that the input report and both DTS files do not change. An available identical-`reg` pair is a review candidate, not proof of a hardware conflict; disabled alternatives and different addresses are retained separately in the full report.

The measured Shiba MP delta is 741 pre-existing base warnings plus 190 overlay-added warnings per base, with zero removed warnings. dtc’s `unique_unit_address` check compares sibling `@unit` suffixes without checking `reg`, so a duplicate suffix is not by itself a hardware address conflict. Likewise, address/bus shape warnings require node and driver review before changing vendor DTS. This helper classifies evidence; it does not suppress warnings, edit source or binary artifacts, select a bootloader base, or prove runtime probing.

The follow-up grouped report reduced the 129 no-reg duplicate pairs to six root-level LWIS/event/regulator groups and the 47 `unit_address_vs_reg` warnings to twelve groups: 24 ODPM channels, ten LWIS I2C nodes, three GPIO keys, three AOC clock nodes, five display panels, one GSA child and one CS40L26 codec child. Pinned source review supports leaving the inspected forms unchanged rather than adding fake `reg` values, renaming nodes or suppressing dtc checks. At `aaf257f`, the real PC compatible-aware base-00 report contained 38 `unit_address_vs_reg` groups and 113 `unique_unit_address` groups plus five non-address records. Every one of those 156 groups is assigned to a source-reviewed family in [DTBO_WARNINGS.md](DTBO_WARNINGS.md), including TMU/USI shared hardware, software-index nodes, logical names with real resources, reserved memory, MIPI/MFC/AOC/DVFS and PCIe. No additional base-warning source edit is justified by that evidence; this is not a blanket claim that all 741 warnings are runtime-correct. Overlay review demonstrated only the two interrupt-cell mismatches addressed by patch `0007`, with no additional overlay-merge defect found. The PCIe missing map does not demonstrate a defect under the current MSI-selected controller configuration, but endpoint/runtime interrupts remain unvalidated. The duplicate custom I2C bus/address pair `/eeprom@0` and `/ois@0` on `/hsi2c@10880000` at `0x24` remains a separate hardware/binding question. The 931-warning baseline and verified dist predate patch `0007`, so no post-fix warning count or runtime result is claimed.

## Ubuntu Touch adaptation prerequisites

The maintained [UBports porting guide](https://docs.ubports.com/en/latest/porting/build_and_boot/index.html) now describes a standalone kernel method rather than the older full-system and Halium-boot methods. The official adaptation tools produce boot-related partition images and a device tarball containing `partitions/` and `system/`; Ubuntu Touch rootfs recipes build the root filesystem separately. The generic Halium `system.img` must not be substituted for that rootfs or device tarball.

`versions.env` pins the official Apache-2.0 adaptation tools at revision `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`. That revision declares Halium 15/16 toolchain support and defaults device tarballs to Ubuntu Touch `24.04-2.x`. After placing a checkout at `workdir/ubports-adaptation-tools`, run:

```bash
./scripts/validate-adaptation-tools.sh
```

The validator checks the exact revision and official origin, license, Halium 16 support, rootfs default, required device-tarball behavior and boot-image capabilities. It does not generate a rootfs or packaging metadata and does not establish Pixel port readiness.

An external manual configure-only test of the UBports Make-based route has now passed with exact source pins and reference-derived `aarch64-linux-gnu` Clang inputs, including a same-source control without `halium.config`. This establishes Kconfig feasibility only. The official `build-kernel.sh` continues into a full Make/`modules_install` build after merging fragments, so it was not used for the configure-only test; compilation, external modules, DTS, images, KMI/ABI and runtime behavior remain unvalidated. The pinned `make-bootimage.sh` also lacks `vendor_kernel_boot.img` output. `scripts/prepare-ubports-kernel.sh` addresses only that second gap for one narrow case: it can plan or execute the addition of one named ramdisk fragment to an exact footerless vendor-v4 image. It requires the reviewed boot-image tools pin, preserves existing metadata and board IDs, verifies output bytes, and checks that input artifacts remain unchanged. Mocked failure tests and a real-tool synthetic-image execute/verify test pass; no real Kleaf/stock integration output exists.

The wrapper does not replace existing fragments, handle AVB footers or partition padding, generate the other boot images, install modules, or build a device tarball. The UBports `halium.config` is not a drop-in replacement for the tracked Shiba fragments: the controlled comparison leaves built-in/modular Bluetooth, ThinLTO, AppArmor/LSM, module-signature, cgroup/FHANDLE and source-route decisions open. The pinned Zuma BoardConfig confirms header version 4 and separate init-boot, vendor-boot, vendor-kernel-boot and DTBO partitions, but no complete stock/built artifact and command-line mapping has been reviewed yet. See [UBPORTS.md](UBPORTS.md) for the configure-only evidence, open configuration decisions, exact wrapper interface, restrictions and test coverage.

The exact official Shiba BP4A.251205.006 factory images are now present on the external PC as a read-only reference. The factory ZIP SHA-256 is `b4b212fa0d2b0256810e07be2a376ed4d411f6aef7b70982b369f5a3b2c91d48`, and the extracted `boot.img` SHA-256 is `e20519c102cbe541771cdf3c2d42f861dc40d123e4925618c82f8016a671657f`. These stock images are AVB-bearing/partition-padded and are not valid direct inputs to the current wrapper. Read-only comparison also found different stock/Kleaf kernel and module CRCs plus semantic DTBO/DTB differences, so the two artifact sets are not interchangeable. For the selected Kleaf-only line, full Kleaf-internal KMI, DTBO/driver-binding, missing-partition, command-line/rootfs and trusted-AVB review remains required before any real repack or integration attempt; stock DTBO provenance is reference research, not a source for this line. See the stock comparison and artifact matrix in [UBPORTS.md](UBPORTS.md).

Consequently this repository intentionally has no real `deviceinfo`, rootfs recipe, ramdisk/rootfs overlay, OTA metadata or packaging script. The new wrapper is a source-only repack tool, not a packaging or flashing path.

## Pin updates

The pins in `versions.env` and `manifests/shiba.xml` are initial reviewed revisions, not a complete snapshot of every transitive AOSP project. After a successful sync, review the generated `workdir/*-pinned.xml` files before using them as long-term reproducible snapshots. Update pins deliberately and rerun `scripts/verify.sh` plus the relevant build. The overlay uses `remove-project` for ten Halium projects already declared upstream; whenever `HALIUM_MANIFEST_REVISION` changes, compare the new pinned `default.xml` and snippets and update the overlay and its static verification together. Use a fresh `BUILD_ROOT` when changing pins or after a failed patch application so previously patched files cannot be mistaken for a clean tree. When the `android_device_google_shusky` pin changes, update its fixture, provenance and `patches/halium/` product patch together.

## Validation and packaging

```bash
./scripts/verify.sh
./scripts/verify-kernel-artifacts.sh
```

To run REUSE against only the committed tree, excluding unrelated files in the working directory, extract a temporary archive and run lint from inside it. This REUSE version does not accept a directory argument:

```bash
tmp=$(mktemp -d)
git archive HEAD | tar -x -C "$tmp"
(
  cd "$tmp" && reuse lint
)
rc=$?
rm -rf "$tmp"
test "$rc" -eq 0
```

At `6aa023a`, the external PC passed the complete `SKIP_VENDOR=1 ./scripts/verify.sh` run with `verify_rc=0` and this clean-archive check with `reuse_rc=0`. REUSE reported copyright and license information for 58/58 files, zero read errors and zero invalid SPDX expressions. The subsequent documentation-only validation record is not represented as a separately tested head; the full suite and REUSE results are attributed to `6aa023a`. The host emitted an `apt_pkg.init()` warning about a missing `/etc/apt/apt.conf.d/` directory, but lint completed successfully. Running `reuse lint` directly in the repository root can additionally scan unrelated files such as `.bash_history`; do not alter those files merely to make project lint pass.

When the pinned boot-image tools are restored, the optional real-tool synthetic test is:

```bash
BOOTIMG_TOOLS="$PWD/workdir/android_system_tools_mkbootimg" \
  ./tests/test-prepare-ubports-kernel.sh
```

This runs the actual wrapper with the actual pinned `mkbootimg.py` and `unpack_bootimg.py` on a generated synthetic vendor-v4 image. The complete Kleaf-dist and adaptation-tools validators remain mocked in this mode, so it is a tool-compatibility test, not Pixel integration. The default `verify.sh` run continues to use only the independent mock.

Static verification does not prove that the kernel or Android images compile, boot or support hardware. After a successful kernel build, `verify-kernel-artifacts.sh` checks the five image headers, `hci_vhci.ko`, both KMI violation markers, every common and device-only fragment option in the generated base/mixed configs, and every custom symbol in both raw KMI lists. It requires exactly one matching Bazel `k8-fastbuild/bin` directory so stale output roots cannot be checked accidentally. No packaging or flashing script is included until the required artifacts have actually been produced and inspected.
