# Ubuntu Touch integration research

Reviewed on 2026-12-24 against the maintained UBports porting guide and the official adaptation tools at commit `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`.

## Sources

- [UBports building and booting guide](https://docs.ubports.com/en/latest/porting/build_and_boot/index.html), which deprecates the full-system and Halium-boot methods in favor of the standalone kernel method.
- [UBports standalone kernel guide](https://docs.ubports.com/en/latest/porting/build_and_boot/standalone_kernel_build.html), which describes `deviceinfo`, kernel configuration, boot images, DTB/DTBO and ramdisk inputs.
- [Official Halium generic adaptation build tools](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/tree/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d), including [`build.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build.sh), [`build-kernel.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-kernel.sh), [`make-bootimage.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/make-bootimage.sh), [`build-tarball-mainline.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-tarball-mainline.sh), [`setup_repositories.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/setup_repositories.sh) and [`deviceinfo.sample`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/deviceinfo.sample).
- [LineageOS `android_system_tools_mkbootimg` at `40a19c4c5ffe8b86c6c61318c8aa4ffe35d6e7ad`](https://github.com/LineageOS/android_system_tools_mkbootimg/tree/40a19c4c5ffe8b86c6c61318c8aa4ffe35d6e7ad), whose null-separated `unpack_bootimg.py --format mkbootimg -0` interface preserves vendor-v4 arguments, ramdisk metadata and board IDs. The wrapper requires this exact revision and origin; its scripts carry Apache-2.0 headers and are not vendored.
- [Pinned LineageOS Zuma BoardConfig](https://github.com/LineageOS/android_device_google_zuma/blob/4152f4eeaf05865b6597ee02a82ff03cd2f2fa81/BoardConfig-common.mk) and [fstab](https://github.com/LineageOS/android_device_google_zuma/blob/4152f4eeaf05865b6597ee02a82ff03cd2f2fa81/conf/fstab.zuma.common).
- [UBports rootfs recipes](https://gitlab.com/ubports/development/core/rootfs-builder-debos), which build Ubuntu Touch root filesystems separately from device adaptation tarballs.

The adaptation tools contain an Apache License 2.0 `LICENSE` file. No adaptation-tool source is vendored in this repository.

## Confirmed requirements and outputs

The pinned tools explicitly select Halium 15/16 Clang toolchains and default the device tarball to Ubuntu Touch `24.04-2.x`. A future device source directory will need reviewed values for at least:

- Device name, manufacturer, codename and userspace/kernel architectures.
- Kernel source, branch, defconfig fragments, compiler selection and kernel/vendor command lines.
- Boot header version, ramdisk compression and source, DTB/DTBO inputs, partition sizes and any AVB footer requirements.
- Device overlays and kernel modules, with their intended rootfs or Android partition locations.
- A separately built or otherwise authorized Ubuntu Touch rootfs; the generic Halium Android `system.img` is not an Ubuntu Touch rootfs.

The normal adaptation build produces boot-related partition images and `device_<codename>.tar.xz`. The tarball contains `partitions/` and `system/`, including modules and overlays. Recovery and flashable OTA images are later, separate steps. These outputs do not yet exist for `shiba`.

The pinned Pixel device configuration confirms boot and init-boot header version 4, separate `init_boot`, `vendor_boot`, `vendor_kernel_boot` and `dtbo` partitions, and dynamic Android partitions. Board sizes include `0x04000000` for boot, vendor boot and vendor kernel boot, `0x800000` for init boot and `0x01000000` for DTBO. These values must be checked against the actual target artifacts before use.

## Unresolved Pixel 8 blockers

1. The pinned official `build-kernel.sh` drives a Make-based `make O=...` build and `modules_install`. This port's verified Pixel kernel uses Google's Kleaf/Bazel build and produces GKI/DLKM images. The new wrapper bypasses that driver only for its narrow vendor-v4 repack operation; a complete adaptation still needs a reviewed integration that preserves the verified kernel, module ABI and KMI checks.
2. `deviceinfo_bootimg_has_vendor_kernel_boot_partition` only changes DTB handling in the pinned `make-bootimage.sh`. That script has no `vendor_kernel_boot.img` output. The new wrapper can add one explicitly named fragment to an exact footerless vendor-v4 image and verify the result, but it does not yet implement reviewed fragment replacement, AVB/footer or partition-padding handling, other boot partitions, or device-tarball integration.
3. No reviewed `deviceinfo` maps the complete stock/built boot, init-boot, vendor-boot, vendor-kernel-boot and DTBO artifacts and command lines. No real `deviceinfo`, ramdisk overlay or rootfs overlay is added yet.
4. The authorized matching `vendor/google/shiba` tree remains unavailable for the separate experimental Android vendor-image path.
5. Ubuntu Touch rootfs contents, Hybris/audio/graphics compatibility, runtime module loading, boot and hardware behavior remain unvalidated.

## Source prerequisite validator

After placing the official checkout at the ignored `workdir/ubports-adaptation-tools` path, or passing another checkout path explicitly, run:

```bash
./scripts/validate-adaptation-tools.sh
./scripts/validate-adaptation-tools.sh /path/to/halium-generic-adaptation-build-tools
```

The validator requires the exact pinned revision and official origin, the Apache-2.0 license, declared Halium 15/16 support, the Ubuntu Touch 24.04-2.x default, device tarball inputs/outputs, Make-based kernel commands, and header-v4/init-boot/vendor-boot handling. It warns about the Kleaf and vendor-kernel-boot gaps. Passing it validates only those upstream source prerequisites; it is not a Pixel port readiness check. Fixture tests cover success, wrong revision/origin, missing Halium 16 support, wrong rootfs default, wrong license and missing files without creating packaging metadata.

## Vendor-v4 repack wrapper

`scripts/prepare-ubports-kernel.sh` is an incremental wrapper for one operation: preserve an exact footerless `vendor_kernel_boot.img` v4 source and add one explicitly named ramdisk fragment. It does not read or require a real `deviceinfo`. Instead, it uses the pinned `unpack_bootimg.py` null-separated argument interface, so existing header fields, DTB, bootconfig, fragment order, types, names and board IDs come from the source image itself.

Example interface, with all paths replaced by reviewed local inputs:

```bash
./scripts/prepare-ubports-kernel.sh \
  --build-root /path/to/workdir \
  --tools /path/to/halium-generic-adaptation-build-tools \
  --bootimg-tools /path/to/android_system_tools_mkbootimg \
  --source-image /path/to/footerless/vendor_kernel_boot.img \
  --output-dir /path/to/workdir/ubports-plan \
  --ramdisk-type platform \
  --ramdisk-name ubports \
  --ramdisk-file /path/to/ubports-fragment.img
```

The default is plan-only: it writes `command.txt` and null-separated `command.args` but does not run `mkbootimg.py`. Use a fresh empty output directory and add `--execute` only after reviewing that plan and every input. The output must be a child of `--build-root`; a build root inside this repository must be exactly `workdir/`. Outputs overlapping the dist, adaptation tools or boot-image tools are rejected.

Real execution requires all of the following:

- A complete build root that passes the existing `verify-kernel-artifacts.sh`, including its Bazel config and KMI checks.
- The pinned adaptation-tools checkout that passes `validate-adaptation-tools.sh`.
- A boot-image tools Git checkout at `40a19c4c5ffe8b86c6c61318c8aa4ffe35d6e7ad` with the reviewed LineageOS origin.
- An exact footerless vendor-v4 source with a DTB and at least one existing fragment. Trailing padding, AVB data or other trailing bytes are rejected rather than silently discarded.
- A nonempty added fragment with a unique name matching `[A-Za-z0-9][A-Za-z0-9._-]*`, at most 31 bytes. Empty names are accepted only when preserving existing fragments. Names such as `default`, path-like names and option-like names are rejected before unpacking. Added board IDs default to zero; existing board IDs are preserved. Fragment replacement is not implemented.

Execute mode verifies the output binary directly and through a fresh unpack: preserved header fields, DTB, bootconfig, existing fragment bytes/metadata/board IDs and the added fragment bytes must all match. It also hashes the complete dist and source before and after to detect mutation. This is static verification only; no AVB footer is added, and no boot or hardware result is claimed.

`tests/test-prepare-ubports-kernel.sh` uses the independent binary-format mock in `tests/fixtures/ubports_bootimg_mock.py` by default. Passing cases cover plan-only and execute/verify behavior. Failure cases cover duplicate or unsafe names, wrong header versions, wrong tool revisions/origins, trailing source/output data, unsafe or nonempty outputs, validator failures, missing ramdisks and source mutation. The tests also place forbidden `make` and `repo` commands in `PATH` to prove the wrapper does not invoke them.

An optional real-tool mode runs the same wrapper with the actual pinned tools on a generated synthetic image:

```bash
BOOTIMG_TOOLS="$PWD/workdir/android_system_tools_mkbootimg" \
  ./tests/test-prepare-ubports-kernel.sh
```

This mode passed on 2026-12-24 using the real `mkbootimg.py` and `unpack_bootimg.py` at `40a19c4c5ffe8b86c6c61318c8aa4ffe35d6e7ad`, including plan generation, execution, fresh unpacking and preserved/added fragment comparisons. The complete Kleaf-dist and adaptation-tools validators remain mocked in this mode. It is therefore a real-tool compatibility result on a synthetic image, not a Pixel integration result; no real Kleaf/stock output, boot test or hardware test exists.
