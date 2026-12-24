# Validation status

Date: 2026-12-22

| Item | State |
| --- | --- |
| Clean source manifests and initial revision pins | Implemented |
| Original-project and kernel-patch licensing | Implemented; `reuse lint` passed with license and copyright information for 39/39 files |
| Static manifest, shell, sync, build and patch validation | Passed: `scripts/verify.sh`, including ShellCheck and script fixtures |
| Kernel patch validation against current AOSP raw files | Passed: all five patches applied cleanly in sequence against the Gitiles raw fixture retrieved on 2026-12-22 |
| Kernel source synchronization | External Podman sync completed; the authoring sandbox remained blocked by HTTP 403 from `gerrit.googlesource.com/git-repo` |
| Halium source synchronization | External sync and pinned-manifest export completed successfully for 876/876 projects after the manifest-overlay and `--no-pager` corrections |
| Kernel compilation | Passed externally with 57 actions. `build-kernel.sh` confirmed `boot.img`, `dtbo.img`, `vendor_kernel_boot.img`, `system_dlkm.img` and `vendor_dlkm.img` in `out/shusky/dist` |
| Kernel artifact verification | Passed externally with `scripts/verify-kernel-artifacts.sh`: 33 common options checked in base and mixed configs, one device-only option checked in mixed and excluded from base, eight symbols checked in both raw KMI lists, and five image headers, `hci_vhci.ko` and both KMI markers checked. Static DLKM review also passed; runtime loading, boot and hardware behavior remain untested |
| DLKM static ABI validation | Read-only extraction found 330 modules across `system_dlkm.img` and `vendor_dlkm.img`; all 330 vermagic values matched kernel release `6.1.124-android14-11-g8769cc47188c`, with zero mismatches. The static dependency chain `hci_vhci` → `bluetooth` → `rfkill` is present, and `rfkill` has no further dependencies. This does not prove runtime module loading |
| Boot/module-list static validation | The LZ4 vendor kernel boot ramdisk contained 211 modules with zero vermagic mismatches. The new `iovad-best-fit-algo.ko`, `mali_kbase.ko` and `mali_pixel.ko` paths are present. `modules.load` and `vendor_kernel_boot.modules.load` each resolved all 211 entries, `system_dlkm.modules.load` resolved all 59 entries and `vendor_dlkm.modules.load` resolved all 61 entries in their intended partitions, with zero missing files. Runtime loading remains untested |
| Shiba kernel integration | Implemented `scripts/prepare-shiba-kernel.sh` to verify and stage the complete dist into the ignored Halium worktree. The vendor build path now calls it and exports `SKIP_KERNEL_BUILD=1` and `SKIP_KERNEL_SYNC=1` to prevent automatic stock kernel sync/builds. Synthetic copy, idempotence, failure-isolation and build-command fixtures pass. Real external staging also passed at `/build/workdir/halium/device/google/shusky-kernels/6.1` after the artifact verifier reran successfully; no shiba vendor build has been attempted |
| Shiba Halium product | Added a pinned patch registering `lineage_halium_shiba.mk`, which inherits Halium's base config, `device-shiba.mk` and the authorized vendor makefile without full Lineage or `aosp_shiba` inheritance. The vendor path preflights required vendor makefiles, applies the patch and selects the product with three-argument `lunch`. Fresh, reverse, idempotent, partial-state and build-command fixtures pass. Real application and an idempotent rerun also passed on the pinned external device tree; the product has not been compiled because the authorized vendor makefiles are unavailable |
| Halium package review | Upstream commit `51d9faa` explicitly reverted `miniafservice`; pinned `audioflingerglue` has no post-Android-10 updates, and pinned `libhybris` has no root Android module definition. No unsupported packages were added. Static validation and a negative fixture reject `miniafservice`, `libaudioflingerglue` and core `libhybris` pending new Halium 16 evidence. Audio and core Hybris/rootfs compatibility remain unresolved |
| Staging worktree review | Corrected real restaging passed and removed all mode-only diffs. Only `modules.load`, `vendor_dlkm.modules.load` and `vendor_kernel_boot.modules.load` retain generated content differences; `gki_aarch64_protected_modules` is ASCII build metadata and the KMI marker is empty. Static review resolved every generated load-list entry in its intended ramdisk/DLKM partition, including the `iovad`, Mali-placement and `hci_vhci` differences. No shiba vendor build has been attempted |
| Halium/LineageOS compilation | Generic `systemimage` build completed successfully externally with final output `#### build completed successfully (10:13:50 (hh:mm:ss)) ####`. The ION deprecation annotation was nonfatal; no packaging or hardware test has been performed |
| Halium artifact inspection | Initial inspection found `out/target/product/halium_arm64/system.img` at 490 MiB, identified by `file` as Linux rev 1.0 ext2 filesystem data with extents, large-file and huge-file features. The filesystem is clean with 4096-byte blocks and a system-as-root layout. `workdir/halium-pinned.xml` is 210966 bytes with 876 projects and no unpinned revisions. Selected contents include 32/64-bit `libdroidmedia.so` and `minimediaservice`; the pinned generic product definition does not request the full `libhybris`/`audioflingerglue` stack |
| Generic image identity | `/system/build.prop` identifies `halium/lineage_halium_arm64/halium_arm64`, model `Generic Device`, Android 16 `BP4A.251205.006`, `userdebug` and `test-keys`. This confirms a generic Halium target, not a Pixel 8 `shiba` image or an Ubuntu Touch rootfs |
| Flashable Ubuntu Touch image | Not produced; the current `system.img` identifies generic `halium_arm64` hardware and test keys, not the Pixel 8 |
| Physical Pixel 8 test | Not run |

## Blocker

The attempted command was `repo init -u https://android.googlesource.com/kernel/manifest -b android-gs-shusky-6.1-android16 --depth=1 --no-clone-bundle`. Repo launched successfully but failed while fetching its own source from `https://gerrit.googlesource.com/git-repo` with `CONNECT tunnel failed, response 403`.

The sandbox also rejected `swapon` with `Invalid argument`, so the planned 32 GB swap could not be enabled. Available RAM is approximately 5.9 GB. These constraints must be addressed in a normal build environment. The Gerrit Repo bootstrap blocker was not bypassed.

## Required next validation

1. Do not package the generic `halium_arm64` `system.img` as a Pixel 8 image. Device-specific `shiba` Halium configuration and Ubuntu Touch rootfs/integration remain required.
2. Validate the new `lineage_halium_shiba` product only with an authorized matching `vendor/google/shiba` tree, then inspect its artifacts before packaging. Verify vendor modules against the `6.1.124-android14-11-g8769cc47188c` kernel ABI and keep automatic stock kernel sync/builds disabled. Audio and core Hybris/rootfs integration require separate Halium 16 evidence; do not re-add upstream-reverted packages without it.
3. Inspect any resulting device-specific artifacts before deciding whether packaging is justified.
4. Only after an inspected, recoverable image exists, test runtime module loading and hardware on a spare Pixel 8 with a tested stock-firmware recovery path. Record display, touch, audio, camera, sensors, Wi-Fi, Bluetooth, cellular, GPS, power management, UFS and inline-crypto results separately.
