# Validation status

Date: 2026-12-22

| Item | State |
| --- | --- |
| Clean source manifests and initial revision pins | Implemented |
| Original-project and kernel-patch licensing | Implemented; `reuse lint` passed with license and copyright information for 33/33 files |
| Static manifest, shell, sync, build and patch validation | Passed: `scripts/verify.sh`, including ShellCheck and script fixtures |
| Kernel patch validation against current AOSP raw files | Passed: all five patches applied cleanly in sequence against the Gitiles raw fixture retrieved on 2026-12-22 |
| Kernel source synchronization | External Podman sync completed; the authoring sandbox remained blocked by HTTP 403 from `gerrit.googlesource.com/git-repo` |
| Halium source synchronization | External sync and pinned-manifest export completed successfully for 876/876 projects after the manifest-overlay and `--no-pager` corrections |
| Kernel compilation | Passed externally with 57 actions. `build-kernel.sh` confirmed `boot.img`, `dtbo.img`, `vendor_kernel_boot.img`, `system_dlkm.img` and `vendor_dlkm.img` in `out/shusky/dist` |
| Kernel artifact verification | Passed externally with `scripts/verify-kernel-artifacts.sh`: 33 common options checked in base and mixed configs, one device-only option checked in mixed and excluded from base, eight symbols checked in both raw KMI lists, and five image headers, `hci_vhci.ko` and both KMI markers checked. This is not a boot test; deeper module/artifact review and hardware validation remain incomplete |
| Halium/LineageOS compilation | Generic `systemimage` build completed successfully externally with final output `#### build completed successfully (10:13:50 (hh:mm:ss)) ####`. The ION deprecation annotation was nonfatal; no packaging or hardware test has been performed |
| Halium artifact inspection | Initial inspection found `out/target/product/halium_arm64/system.img` at 490 MiB, identified by `file` as Linux rev 1.0 ext2 filesystem data with extents, large-file and huge-file features. The filesystem is clean with 4096-byte blocks and a system-as-root layout. `workdir/halium-pinned.xml` is 210966 bytes with 876 projects and no unpinned revisions. Filesystem contents and module dependencies still require review |
| Generic image identity | `/system/build.prop` identifies `halium/lineage_halium_arm64/halium_arm64`, model `Generic Device`, Android 16 `BP4A.251205.006`, `userdebug` and `test-keys`. This confirms a generic Halium target, not a Pixel 8 `shiba` image or an Ubuntu Touch rootfs |
| Flashable Ubuntu Touch image | Not produced; the current `system.img` identifies generic `halium_arm64` hardware and test keys, not the Pixel 8 |
| Physical Pixel 8 test | Not run |

## Blocker

The attempted command was `repo init -u https://android.googlesource.com/kernel/manifest -b android-gs-shusky-6.1-android16 --depth=1 --no-clone-bundle`. Repo launched successfully but failed while fetching its own source from `https://gerrit.googlesource.com/git-repo` with `CONNECT tunnel failed, response 403`.

The sandbox also rejected `swapon` with `Invalid argument`, so the planned 32 GB swap could not be enabled. Available RAM is approximately 5.9 GB. These constraints must be addressed in a normal build environment. The Gerrit Repo bootstrap blocker was not bypassed.

## Required next validation

1. Review module dependencies and artifact contents before packaging; successful verification is not a boot test.
2. Inspect the generic `system.img` filesystem contents, build properties and module dependencies, including kernel/module ABI compatibility, before packaging.
3. Supply authorized matching vendor files before attempting Pixel vendor images.
4. Inspect and package artifacts only after successful compilation.
5. Test on a spare Pixel 8 with a tested stock-firmware recovery path. Record display, touch, audio, camera, sensors, Wi-Fi, Bluetooth, cellular, GPS and power-management results separately.
