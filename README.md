# Ubuntu Touch for Google Pixel 8 (shiba)

An experimental community porting project for Ubuntu Touch on the Google Pixel 8 (`shiba`).

## Current state

This repository contains a clean, source-only port setup using Halium 16, LineageOS 23.2 and Google’s `android-gs-shusky-6.1-android16` kernel manifest. It does **not** contain a tested or installable Ubuntu Touch image. The Pixel 8 is not an officially supported Ubuntu Touch device.

The first full build attempt in the authoring sandbox was blocked before source synchronization because `gerrit.googlesource.com/git-repo` returned HTTP 403. An external Podman build has since compiled the kernel and produced the five expected kernel artifacts. `scripts/verify-kernel-artifacts.sh` passed against those artifacts, including the generated base/mixed configs and raw KMI lists. Static inspection found 330 DLKM and 211 boot-ramdisk modules with zero kernel-vermagic mismatches, a complete `hci_vhci` → `bluetooth` → `rfkill` dependency chain and no missing generated load-list paths; runtime loading remains untested. Real staging of the verified artifacts passed, and automatic stock kernel sync/builds are disabled. A follow-up diff exposed copied-file mode issues; corrected restaging cleared them. Generated module-list differences passed static path review. The vendor build remains unattempted because an authorized vendor tree has not been supplied. An experimental `lineage_halium_shiba` product definition passed fixture checks and real patch application with an idempotent rerun, but has not been compiled. Package review found no justified `miniafservice`, `libaudioflingerglue` or core `libhybris` addition without new Halium 16 evidence. The generic Halium `systemimage` build also completed successfully, but its build properties identify generic `halium_arm64` hardware with test keys, not the Pixel 8. Device-specific vendor/Halium/Ubuntu Touch integration and hardware validation remain incomplete. Maintained UBports sources confirm that current ports use a standalone kernel/boot image plus a device tarball, with a separately built Ubuntu Touch rootfs. The official tools now declare Halium 16 support, but their Make-based kernel driver and lack of `vendor_kernel_boot.img` output do not yet match this Kleaf/GKI port. A separate external configure-only test of that Make-based route passed with exact UBports source pins and reference-derived `aarch64-linux-gnu` Clang inputs; it did not compile a kernel, modules, DTS or images and does not validate the existing Kleaf artifacts. A pinned source-prerequisite validator and an incremental vendor-v4 repack wrapper were added with mocked binary tests. The wrapper can plan or execute one added ramdisk fragment in exact footerless images and statically verify preserved data. Mocked failure tests and a real-tool synthetic-image test pass, but the restored sandbox lacks the real Kleaf/stock inputs, so no Pixel integration output, `deviceinfo`, rootfs or packaging metadata was created. See [docs/STATUS.md](docs/STATUS.md) and [docs/UBPORTS.md](docs/UBPORTS.md) for the exact validation state and sources.

## Build definitions

- `manifests/shiba.xml` adds the generic Halium arm64 target and pinned Pixel 8/LineageOS projects.
- `kernel/halium.config` enables the common namespace, cgroup and AppArmor requirements for both base and mixed kernels.
- `kernel/halium-modules.config` enables the device-only `hci_vhci` module.
- `kernel/halium.symbols` allowlists the Bluetooth symbols required by unsigned `hci_vhci` modules.
- `patches/kernel/` integrates those fragments, the symbol list and the module declaration into Google’s Kleaf build.
- `patches/halium/` adds the experimental `lineage_halium_shiba` product to the pinned LineageOS device tree.
- `scripts/prepare-shiba-kernel.sh` verifies and stages those artifacts in the ignored Halium worktree without committing binaries.
- `scripts/kernel_inventory.py` provides read-only Kleaf KMI/provider, module-archive and two-phase Shiba DTBO inventory reports; its fixtures do not establish runtime compatibility.
- `scripts/validate-adaptation-tools.sh` checks the pinned official UBports adaptation-tools source without generating device or rootfs packaging files.
- `scripts/prepare-ubports-kernel.sh` plans or executes a narrowly scoped, footerless vendor-v4 repack with one added ramdisk fragment; mocked tests and a real-tool synthetic-image test pass.
- `scripts/` provides environment checks, source synchronization, patching and build entry points.
- `tests/` and `scripts/verify.sh` validate manifests, licenses, patch application, kernel staging and the absence of binary artifacts.

See [docs/BUILDING.md](docs/BUILDING.md) for prerequisites and commands. Builds require large downloads, substantial disk space and access to Google, GitHub and GitLab source hosts.

## Proprietary vendor files

No proprietary firmware or vendor blobs are included or downloaded automatically. Building Pixel vendor images requires an authorized `vendor/google/shiba` tree supplied by the builder. Set `SKIP_VENDOR=1` to attempt only the generic Halium system image.

## Safety

Do not flash experimental images on a primary device. Unlocking the bootloader erases user data. Pixel firmware anti-rollback protection can prevent older images from booting. Never relock the bootloader while custom images are installed. No flashing instructions are provided until a packaged image exists and has been tested.

## License

Original scripts, manifests, tests and documentation are licensed under **Apache-2.0**. Kernel-related patches, configuration fragments and the symbol list retain the GPL terms documented in [docs/LICENSING.md](docs/LICENSING.md) and [REUSE.toml](REUSE.toml). Upstream components retain their respective licenses. No proprietary firmware is included.
