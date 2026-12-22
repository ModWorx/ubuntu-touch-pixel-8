# Validation status

Date: 2026-12-22

| Item | State |
| --- | --- |
| Clean source manifests and initial revision pins | Implemented |
| Original-project and kernel-patch licensing | Implemented; `reuse lint` passed with license and copyright information for 29/29 files |
| Static manifest, shell and patch validation | Passed: `scripts/verify.sh`, including ShellCheck and patch fixtures |
| Kernel patch validation against current AOSP raw files | Passed: all five patches applied cleanly in sequence against the Gitiles raw fixture retrieved on 2026-12-22 |
| Kernel source synchronization | Blocked before sync: Repo bootstrap received HTTP 403 from `gerrit.googlesource.com/git-repo` |
| Halium source synchronization | Not started because the same Repo bootstrap is required |
| Kernel compilation | The external build passed the base-module declaration check and reached the KMI runtime-symbol check, which reported eight Bluetooth symbols required by unsigned `hci_vhci.ko`. A shared base/mixed symbol list now allowlists those exact symbols without disabling the violations check, with a rerun pending |
| Halium/LineageOS compilation | Not run |
| Flashable image | Not produced |
| Physical Pixel 8 test | Not run |

## Blocker

The attempted command was `repo init -u https://android.googlesource.com/kernel/manifest -b android-gs-shusky-6.1-android16 --depth=1 --no-clone-bundle`. Repo launched successfully but failed while fetching its own source from `https://gerrit.googlesource.com/git-repo` with `CONNECT tunnel failed, response 403`.

The sandbox also rejected `swapon` with `Invalid argument`, so the planned 32 GB swap could not be enabled. Available RAM is approximately 5.9 GB. These constraints must be addressed in a normal build environment. The Gerrit Repo bootstrap blocker was not bypassed.

## Required next validation

1. Run `scripts/sync-kernel.sh` and `scripts/build-kernel.sh` on a host with working Repo/Git access and sufficient memory.
2. Inspect the generated base and mixed kernel `.config` files for every option in `kernel/halium.config` and `kernel/halium-modules.config`, resolve Kconfig dependency warnings, and confirm the generated raw KMI lists contain every symbol in `kernel/halium.symbols`.
3. Run `scripts/sync-halium.sh` and build the generic Halium system image.
4. Supply authorized matching vendor files before attempting Pixel vendor images.
5. Inspect and package artifacts only after successful compilation.
6. Test on a spare Pixel 8 with a tested stock-firmware recovery path. Record display, touch, audio, camera, sensors, Wi-Fi, Bluetooth, cellular, GPS and power-management results separately.
