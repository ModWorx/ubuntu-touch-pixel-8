# Licensing

## Original project material

Original scripts, manifests, tests and documentation are licensed under Apache-2.0. The machine-readable annotations are in `REUSE.toml`; the license text is in `LICENSE` and `LICENSES/Apache-2.0.txt`.

## Halium device-product material

`patches/halium/0001-shusky-add-halium-shiba-product.patch` and `tests/fixtures/shusky-AndroidProducts.mk` are Apache-2.0. The patch retains the upstream Android Open-Source Project header and adds an original experimental product definition under Apache-2.0. Upstream provenance is recorded in `tests/fixtures/SOURCE.md`.

## Kernel-related material

| Material | License | Reason |
| --- | --- | --- |
| `kernel/halium.config` | GPL-2.0-or-later | Supplied for inclusion in the GPL kernel build |
| `kernel/halium-modules.config` | GPL-2.0-or-later | Supplied for inclusion in the GPL mixed-kernel build |
| `kernel/halium.symbols` | GPL-2.0-or-later | Supplied for inclusion in the GPL kernel build |
| `patches/kernel/0001-shusky-add-halium-defconfig.patch` | GPL-2.0-or-later | Modifies Google’s GPL-2.0-or-later `BUILD.bazel` |
| `patches/kernel/0002-zuma-add-hci-vhci-module.patch` | GPL-2.0-only | Modifies Google’s GPL-2.0-only `constants.bzl` |
| `patches/kernel/0003-shusky-export-halium-defconfig.patch` | GPL-2.0-or-later | Modifies Google’s GPL-2.0-or-later `BUILD.bazel` |
| `patches/kernel/0004-shusky-add-halium-module-defconfig.patch` | GPL-2.0-or-later | Modifies Google’s GPL-2.0-or-later `BUILD.bazel` |
| `patches/kernel/0005-shusky-add-halium-symbol-list.patch` | GPL-2.0-or-later | Modifies Google’s GPL-2.0-or-later `BUILD.bazel` |
| `patches/kernel/0006-shusky-document-shared-lwis-i2c.patch` | GPL-2.0-only | Modifies Google’s GPL-2.0-only `zuma-shiba-camera.dtsi` |
| `patches/kernel/0007-shusky-fix-interrupt-specifiers.patch` | GPL-2.0-only | Modifies Google’s GPL-2.0-only battery and Goodix DTSI files |
| `tests/fixtures/shusky-BUILD.bazel` | GPL-2.0-or-later | Unmodified Google test fixture with retained SPDX header |
| `tests/fixtures/zuma-constants.bzl` | GPL-2.0-only | Unmodified Google test fixture with retained SPDX header |
| `tests/fixtures/zuma-shiba-camera.dtsi` | GPL-2.0-only | Unmodified Google test fixture with retained SPDX header |
| `tests/fixtures/zuma-shusky-battery.dtsi` | GPL-2.0-only | Unmodified Google test fixture with retained SPDX header |
| `tests/fixtures/zuma-board-udfps.dtsi` | GPL-2.0-only | Unmodified Google test fixture with retained SPDX header |

The corresponding license texts are in `LICENSES/`. Upstream copyright and SPDX headers in modified files must be retained. Fixture provenance and upstream commit hashes are recorded in `tests/fixtures/SOURCE.md`.

## Referenced upstream components

| Component | Use | License handling |
| --- | --- | --- |
| Halium manifest and Hybris patches | Build system and Android patches | Referenced by pinned revisions; inspect each component’s file headers and patches |
| Halium generic arm64 device and configuration | Generic system image | File headers identify Apache-2.0; retained upstream notices apply |
| LineageOS `shiba`, `shusky` and `zuma` device trees | Pixel device and vendor configuration | Predominantly Apache-2.0 with upstream `NOTICE` files; referenced rather than vendored |
| Google `android-gs-shusky-6.1-android16` kernel | Kernel and modules | GPL-2.0-only, GPL-2.0-or-later or other notices per source file |
| UBports/Halium adaptation tools | Source prerequisites and later image packaging | Apache-2.0 for the reviewed `halium-generic-adaptation-build-tools` LICENSE at `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`; referenced and validated, not vendored |
| LineageOS `android_system_tools_mkbootimg` | Vendor-v4 unpack/repack interface | Apache-2.0 per-file headers at `40a19c4c5ffe8b86c6c61318c8aa4ffe35d6e7ad`; referenced and revision-checked, not vendored. `tests/fixtures/ubports_bootimg_mock.py` is an independent original Apache-2.0 binary-format mock, not copied upstream code |

GitHub’s repository-level license detection returned no value for several Halium and LineageOS repositories. That does not replace the per-file license and copyright review. No code from those repositories is copied into this repository merely because a manifest references it.

## Proprietary components

No Google firmware, vendor blobs, firmware images or prebuilt binary test tools are included. Builders are responsible for obtaining any required proprietary components from an authorized source and complying with its terms. Do not publish those components in this repository.

## Previous Pixel 8 repository

The earlier `Kenneth-Cho-InfoSec/ubuntu_touch_24.04_for_pixel_8_shiba` repository had no repository-wide license and is not copied into this project. The initial implementation here was written from upstream documentation and source files.
