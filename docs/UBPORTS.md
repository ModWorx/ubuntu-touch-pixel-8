# Ubuntu Touch integration research

Reviewed on 2026-12-24 against the maintained UBports porting guide and the official adaptation tools at commit `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`.

## Sources

- [UBports building and booting guide](https://docs.ubports.com/en/latest/porting/build_and_boot/index.html), which deprecates the full-system and Halium-boot methods in favor of the standalone kernel method.
- [UBports standalone kernel guide](https://docs.ubports.com/en/latest/porting/build_and_boot/standalone_kernel_build.html), which describes `deviceinfo`, kernel configuration, boot images, DTB/DTBO and ramdisk inputs.
- [Official Halium generic adaptation build tools](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/tree/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d), including [`build.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build.sh), [`build-kernel.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-kernel.sh), [`make-bootimage.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/make-bootimage.sh), [`build-tarball-mainline.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-tarball-mainline.sh), [`setup_repositories.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/setup_repositories.sh) and [`deviceinfo.sample`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/deviceinfo.sample).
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

1. The pinned official `build-kernel.sh` drives a Make-based `make O=...` build and `modules_install`. This port's verified Pixel kernel uses Google's Kleaf/Bazel build and produces GKI/DLKM images. A source-only wrapper or another reviewed integration must preserve the verified kernel, module ABI and KMI checks; the official script cannot simply be pointed at the current dist directory.
2. `deviceinfo_bootimg_has_vendor_kernel_boot_partition` only changes DTB handling in the pinned `make-bootimage.sh`. That script has no `vendor_kernel_boot.img` output. The verified kernel dist contains that image, so a later wrapper must explicitly validate and include it rather than assuming the official tools generated it.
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
