# Ubuntu Touch integration research

Reviewed on 2026-12-24 against the maintained UBports porting guide and the official adaptation tools at commit `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`.

## Sources

- [UBports building and booting guide](https://docs.ubports.com/en/latest/porting/build_and_boot/index.html), which deprecates the full-system and Halium-boot methods in favor of the standalone kernel method.
- [UBports standalone kernel guide](https://docs.ubports.com/en/latest/porting/build_and_boot/standalone_kernel_build.html), which describes `deviceinfo`, kernel configuration, boot images, DTB/DTBO and ramdisk inputs. Its minimal boot list explicitly includes `CONFIG_FHANDLE=y`.
- [Halium build instructions](https://docs.halium.org/en/latest/porting/build-sources.html) and [`mer-kernel-check`](https://github.com/mer-hybris/mer-kernel-check), used only as generic/supporting requirement evidence, not as an Ubuntu Touch 24.04 acceptance gate.
- [UBports AppArmor guide](https://docs.ubports.com/en/latest/porting/configure_test_fix/Apparmor.html), which documents default-AppArmor intent using the older `CONFIG_DEFAULT_SECURITY="apparmor"` syntax and older kernel patch examples.
- [Official Halium generic adaptation build tools](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/tree/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d), including [`build.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build.sh), [`build-kernel.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-kernel.sh), [`make-bootimage.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/make-bootimage.sh), [`build-tarball-mainline.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/build-tarball-mainline.sh), [`setup_repositories.sh`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/setup_repositories.sh) and [`deviceinfo.sample`](https://gitlab.com/ubports/porting/community-ports/halium-generic-adaptation-build-tools/-/blob/585716f65a0fd5dc46efe7a552e4b5213fdbfb0d/deviceinfo.sample).
- [UBports common kernel at `0f0e50d456bfa75367ae029c223a4b3dbbf50cb0`](https://gitlab.com/ubports/porting/community-ports/android12/generic/kernel-android-common/-/tree/0f0e50d456bfa75367ae029c223a4b3dbbf50cb0), [GS devices at `f43d407a31ba07524920b70fe0a5a924b3171e26`](https://gitlab.com/ubports/porting/community-ports/android16/google-pixel-9/kernel-google-gs-6.1-devices/-/tree/f43d407a31ba07524920b70fe0a5a924b3171e26), and [GS modules at `e87b964e1a3b7888a82de2b4bc26c40ae76e7db4`](https://gitlab.com/ubports/porting/community-ports/android16/google-pixel-9/kernel-google-gs-6.1-google-modules/-/tree/e87b964e1a3b7888a82de2b4bc26c40ae76e7db4), used for the external configure-only feasibility test.
- [Pixel 9 reference device repository at `560424aed8ed75bb32b1aae52657364cd2a27605`](https://gitlab.com/ubports/porting/community-ports/android16/google-pixel-9/google-zumapro/-/tree/560424aed8ed75bb32b1aae52657364cd2a27605), which supplied reference-derived tool and environment inputs. Its values were not adopted as a real Shiba `deviceinfo`.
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

## Stock BP4A.251205.006 comparison (2026-12-26)

The exact official [Shiba BP4A.251205.006 factory ZIP](https://dl.google.com/dl/android/aosp/shiba-bp4a.251205.006-factory-b4b212fa.zip) is now available on the external PC as a read-only reference. Its SHA-256 is `b4b212fa0d2b0256810e07be2a376ed4d411f6aef7b70982b369f5a3b2c91d48`; the extracted `boot.img` SHA-256 is `e20519c102cbe541771cdf3c2d42f861dc40d123e4925618c82f8016a671657f`, which the user independently confirmed with `sha256sum`. These Google binary images remain subject to Google's device terms and are not a redistributable prebuilt kit.

Read-only stock-versus-Kleaf inspection established the following:

- Stock reports kernel release `6.1.145-android14-11-gc1de4747ac59-ab14219743`; the verified Kleaf dist reports `6.1.124-android14-11-g8769cc47188c`. Stock's vendor-kernel-boot ramdisk contains 210 modules and Kleaf's contains 211. Their uniform `module_layout` CRCs are respectively `00000000ea759d7f` and `00000000205e5d0b`. Among 2607 shared module symbols, 1488 have different CRC sets. This is strong static evidence not to mix the two module/kernel sets, but it is not a complete provider/consumer KMI proof or a runtime test.
- The pinned public LineageOS metadata commit [`9bba989e7dba6f33258049b113adcb33c89054e8`](https://github.com/LineageOS/android_device_google_shusky-kernels/commit/9bba989e7dba6f33258049b113adcb33c89054e8) has the exact message `modules: BP4A.251205.006`. Its parent `01a37773d73cdd3ff2c3c1a6411db2ed628482a8` has 211 boot-list and 60 vendor-DLKM entries; BP4A has 209 and 62 respectively, moving `mali_kbase.ko` and `mali_pixel.ko` from boot to vendor DLKM. The earlier BP3A change replaced `iovad-best-fit-algo.ko` with `iovad-vendor-hooks.ko`. The BP4A boot list plus the separate conditional `fips140.ko` addition matches the measured stock count of 210. No public BP4A load list contains `hci_vhci.ko`; that absence is metadata evidence, not proof of binary absence. These files are text metadata, not binary kernel/DTBO artifacts, and do not prove stock DTBO bytes, source provenance or runtime compatibility.
- Both DTBO images have 19 entries with the same IDs, revisions and selection metadata, but every entry has substantive decompiled-DTS differences. Entry 0 is `zuma-ripcurrent`; entries 1–8 are the Husky proto1/evt1/evt1_1/dvt1/pvt1/mp variants; entries 9–18 are the Shiba proto1/evt1/evt1_b0/evt1_1/wingboard/dvt1/pvt1/mp variants. Matching selection metadata therefore does not make the payloads interchangeable.
- The base vendor-kernel-boot DTB also differs. Stock has `iommu-max-align-shift = <0x08>` in `lwis_isp_fe@1C000000`, which Kleaf lacks. Stock's `callisto@20C00000` has an additional `0x152c0000` register and the `iif_mailbox` name, both absent from Kleaf. The targeted follow-up below resolves the Kleaf config and consumer impact, but not the exact stock DT source provenance.
- Factory stock partitions are AVB-bearing and partition-padded. The Kleaf `vendor_kernel_boot.img` and `dtbo.img` are footerless; other Kleaf outputs have their own AVB metadata, so footer presence must be checked per artifact. Corrected footer parsing, descriptor inspection and hash checks passed, including the early GKI certificate hashes and outer image hash checks. Stock verification with an embedded key is not proof of a trusted root, Kleaf's outer `NONE` metadata is not authentication, and neither result validates rollback or the actual phone's verified-boot state.

Consequently the stock and Kleaf kernels, modules and DTBO/DTB data must not be mixed, and the factory images must not be passed directly to the current footerless wrapper. Full module/provider-consumer CRC validation, stock DTBO provenance and driver-binding review, command-line/rootfs requirements, and a separately authorized trusted-AVB plan remain open. No real wrapper output, device-specific image, boot test or hardware validation follows from this comparison.

### Descriptor-pinned stock AVB follow-up (2026-12-28)

The verified read-only `avbtool` executable has SHA-256 `487777499b3269a937b1c3e54053c23b009847d0dea0fd0ab5269f3ddb87a506` and reports version `1.2.0`. The images' `Release String: 'avbtool 1.3.0'` is embedded metadata, not the executable's reported version. The first full-chain attempt from the eight-file stock directory stopped on missing `pvmfw.img` and was not a complete result. A fresh temporary extraction of the nested factory image archive, explicitly excluding `kernel_16k` and `ramdisk_16k.img`, supplied every descriptor-required input.

Raw 1032-byte public-key blobs were read with the official AVB header structure at the VBMeta locations reported by `info_image`; no private keys were used. Top-level `vbmeta.img`, `boot.img`, `init_boot.img` and `vbmeta_vendor.img` all have public-key SHA-1 `2ec8219031a71568cd434f9aa4b8748aa3fd7d49`. `vbmeta_system.img` has SHA-1 `a2d1a9c629bdb920780107be41cfcf0860c55227`. Explicit `--expected_chain_partition` arguments then pinned `boot` to slot 2, `init_boot` to slot 4, `vbmeta_system` to slot 1 and `vbmeta_vendor` to slot 3 for `verify_image --follow_chain_partitions`.

The pinned run returned `verify_rc=0` and `pinned_chain_verify_rc=0`. Every chained partition printed `Successfully verified chain partition descriptor matches expected data`, no `Chained but ROLLBACK_SLOT` warning remained, and the descriptor-required stock hashes and hashtrees verified. `extracted_input_hash_changes=[]` and `factory_hash_unchanged=True`. The top-level hash descriptors for `dtbo`, `vendor_boot` and `vendor_kernel_boot` also match their embedded digests; their embedded `NONE` algorithm therefore does not mean that their contents are unauthenticated.

This is **stock-reference self-consistency only**: the expected raw keys came from the same reference images, so it does not establish an independent trusted root. Rollback index `1764892800` equals `2025-12-05T00:00:00+00:00`, but that is image metadata; actual device rollback and verified-boot state were not read. Independent public-key evidence and authorized read-only device mechanisms remain necessary for those separate questions.

The Kleaf boot/AVB subset is unchanged: `boot.img` SHA-256 `a9c53c2fc76b318f1ef0185f112e9d8ea646fdc970376415cc9f24d0cc4e523f`, `vendor_kernel_boot.img` SHA-256 `f0c25217cf708f221d822de4a6df7bcad884e2b466d2e41cf6a3a8fd6b1163d9` and `dtbo.img` SHA-256 `2b2c934b6cc1dd01f81e7927410c7b8221f6819ae755519b8e2dac4b50e8532b` are present, while `init_boot.img`, `vendor_boot.img`, `vbmeta.img`, `vbmeta_system.img` and `vbmeta_vendor.img` are absent. The stock verification selects none of those missing Kleaf inputs and creates no hybrid or flashable image. Each missing partition still needs a separately reviewed Kleaf-appropriate source, compatibility check and AVB integration decision.

### Targeted SOC and base-DT follow-up

- The real mixed Kleaf `.config` contains `CONFIG_SOC_ZUMA=y` and `# CONFIG_SOC_ZUMAPRO is not set`; the targeted base-config grep had no assignment for either symbol. The inherited `zuma_defconfig` selects only `SOC_ZUMA`, while the separate [`zumapro_defconfig`](https://android.googlesource.com/kernel/devices/google/zumapro/+/23fcad2b0bc47b595e2b46b41906c19a110ba3f1/zumapro_defconfig) explicitly selects both `SOC_ZUMA` and `SOC_ZUMAPRO`. Do not enable Zumapro to explain or reproduce stock Shiba differences.
- The stock kernel release resolves to [common commit `c1de4747ac591582dce61ce3143a25cccdef3442`](https://android.googlesource.com/kernel/common/+/c1de4747ac591582dce61ce3143a25cccdef3442), whose `Makefile` confirms `6.1.145`. This proves the stock common revision, not the complete stock device-project manifest. The inspected stock `vendor_kernel_boot.img` SHA-256 is `053585118fa3f7303075ebd008d022d687c3b89dcd6052fd3243060df20c8dc3`; Kleaf common remains `8769cc47188c3bdca2a34d39ba0f39a945b85465` at `6.1.124`.
- Stock places `0x152c0000` as `iif_mailbox` after `mailbox4` and before `cmu`. The first five mailbox registers and their order are identical in stock and Kleaf. The exact Kleaf [GXP revision `bd5802a69fe100b45f3c182614d78da2bf07c9ab`](https://android.googlesource.com/kernel/google-modules/gxp/zuma/+/bd5802a69fe100b45f3c182614d78da2bf07c9ab) reads only those five mailboxes by resource index; `cmu` and SSMT resources are looked up by name. The extra stock resource is therefore not required by the inspected Kleaf driver and its absence is not a demonstrated defect. No register or DT patch is justified.
- Stock `lwis_isp_fe` has both `lwis,iommu-best-fit-algo` and `iommu-max-align-shift = <0x08>`; Kleaf has only the former. Full text scans of the exact pinned LWIS `d4412976…`, SoC/GS `057ab18a…` and GXP `bd5802a6…` archives found no `iommu-max-align-shift`, `iif_mailbox` or `0x152c0000` consumer. The existing best-fit property is consumed by [`iovad-best-fit-algo.c`](https://android.googlesource.com/kernel/google-modules/soc/gs/+/057ab18a9cc0e318538b419eafc565a7fbe1d320/drivers/iommu/iovad-best-fit-algo.c), whose official and inspected file hashes match. No consumer for the additional stock property is demonstrated in the inspected Kleaf sources, so adding it would not establish any effect. Stock or external consumers remain unproven.
- Six official 6.1 branch tips checked did not combine stock `6.1.145` with these DT properties. Exact stock DTBO/DTB source provenance therefore remains unestablished; neither Zumapro nor a particular public device-project commit may be inferred from the common hash alone.

### Shiba MP Kleaf DTBO merge result

At `4d8a2f9`, the external PC applied `zuma-shiba-mp.dtbo` read-only to all four split Kleaf base DTBs. Every application and merged decompilation returned zero. Each base had 160 compatible values and the overlay had 48, with no overlap: the 208-value input union became 206 merged values. The only input values absent from every merged result were `google,zuma` and `samsung,s6e3hc3`; no merged-only values appeared.

The root fragment targets `/` and replaces `google,zuma` with `google,ZUMA SHIBA` and `google,ZUMA`. The panel difference is overlay-internal rather than a pre-existing base-00 property: binary fixups map fragments 84 and 86 to the same `drmdsim0` symbol, resolved by base-00 to `/drmdsim@19440000`. Fragment 84 supplies `samsung,s6e3hc3`; fragment 86 supplies `google,bigsurf`, which is the value present in the merged `/drmdsim@19440000/panel@0`. Fragments 85 and 87 similarly target `drmdsim1` (`/drmdsim@19450000`), where `samsung,s6e3hc3-c10` remains present. This reconciles the compatible sets but does not prove bootloader selection, runtime driver binding or hardware support. The 19-entry container is verified separately below. Each merged decompilation emitted 931 dtc warning lines and no non-warning lines.

Warning triage separated the 741 pre-existing base warnings from 190 overlay-added warnings, with zero removed and unchanged inputs on all four bases. At `aaf257f`, the compatible-aware base-00 index contained 38 `unit_address_vs_reg` groups and 113 `unique_unit_address` groups plus five non-address records. Every one of those 156 groups is assigned to a source-reviewed family in [DTBO_WARNINGS.md](DTBO_WARNINGS.md). No additional base-warning source edit is justified by the inspected evidence; this is not a blanket claim of runtime correctness or a replacement for the full compatible-to-consumer inventory. Overlay review covered LWIS, ODPM, GPIO-key, GSA, SPI `controller-data`, ODM, display, AOC-clock, CS40L26, Bluetooth and fingerprint forms and demonstrated only the two interrupt-cell mismatches addressed by patch `0007-shusky-fix-interrupt-specifiers.patch`. The verified dist and 931-warning baseline predate that patch, so a separate rebuild and new inventory are required. PCIe's missing map does not demonstrate a defect under the current MSI-selected controller configuration; endpoint fallback and runtime interrupts remain unvalidated. The shared EEPROM/OIS address on `hsi2c@10880000` (`0x24`) remains separately unresolved and is not evidence for changing the LWIS `reg` forms. None of these static results proves bootloader selection or runtime probing.

### Shiba MP Kleaf DTBO container result

At `a136e46`, the real PC strictly validated the 19-entry Kleaf `dtbo.img`, SHA-256 `2b2c934b6cc1dd01f81e7927410c7b8221f6819ae755519b8e2dac4b50e8532b`: total size 2,131,921, 32-byte header/entries, entries offset 32, page size 4096, version 0 and contiguous packed payloads. All payload/FDT bounds and structure checks passed, and no input hash changed. Entry 18 is the unique byte match for `zuma-shiba-mp.dtbo`, SHA-256 `9901cce2681468737ab256c668d6b23b50d3e8e583e341627125769ca6ab9d19`. Its offset is 2,023,699, size 108,222, `id=0x40306`, `rev=0x10000`, custom words are zero, and those id/rev values match its own root `board_id`/`board_rev`.

The existing four merge bases also match `dtb.img` and their named files byte-for-byte. However, `zuma-a0-foplp.dtb`, `zuma-a0-ipop.dtb`, `zuma-b0-foplp.dtb` and `zuma-b0-ipop.dtb` all have root `compatible=['google,zuma']` and no `board_id`/`board_rev`. They therefore remain compatible-analysis inputs, not a demonstrated bootloader selection set. The actual base/overlay choice, runtime application, driver probing and hardware behavior remain unvalidated. The reproducible command and full report path are in [BUILDING.md](BUILDING.md) and [DTBO_DRIVERS.md](DTBO_DRIVERS.md).

### Artifact line decision: Kleaf-only (2026-12-26)

The selected port line is **Kleaf-only** for kernel-related artifacts. The official BP4A factory images and the LineageOS BP4A text metadata are references, not sources to mix into this line. This decision closes the architecture choice, not the remaining binary and integration validation.

| Component | Selected artifact or source | Mapping and remaining gate |
| --- | --- | --- |
| Kernel and boot | The `boot.img` and `vendor_kernel_boot.img` from the same verified Kleaf dist | Keep them paired with the Kleaf base DTB and boot ramdisk. Stock boot images are reference inputs only. |
| DTBO and base DTB | The Kleaf `dtbo.img` and the DTB inside the Kleaf `vendor_kernel_boot.img` | Do not substitute the stock DTBO or base DTB. Container/payload mapping is statically verified; bootloader selection, driver binding and runtime validation remain required. |
| Boot-ramdisk modules | The Kleaf vendor-kernel-boot ramdisk and its generated load lists | The previously measured 211 modules had zero Kleaf vermagic mismatches. Generated `modules.*` metadata, exact pinned init/bootconfig behavior and GSA/v9 reverse-trigger order are now reviewed in [KMI_SOFTDEPS.md](KMI_SOFTDEPS.md); runtime loading and probing remain open. |
| System and vendor DLKM | The Kleaf `system_dlkm.img`, `vendor_dlkm.img` and their generated metadata | Keep these with the same Kleaf kernel. The previously measured 330 module instances are static evidence only, not a runtime result. |
| Init-boot, vendor-boot and VBMeta | **Not selected yet** | These images are absent from the five-artifact Kleaf dist. Do not silently copy their stock counterparts; each needs a separately reviewed source, compatibility check and AVB integration decision. |
| Command line, rootfs and device tarball | **Not selected yet** | Use the stock command line/bootconfig only as reference evidence. Review the Kleaf config against the intended Ubuntu Touch rootfs before creating `deviceinfo`, overlays or packaging metadata. |

A hybrid of stock boot/DTBO/modules with Kleaf kernel artifacts is rejected. The current `prepare-shiba-kernel.sh` staging is therefore only an experimental Kleaf-line staging operation, not evidence of BP4A compatibility or a complete bootable artifact set. Its new guard rejects recognized image, module and kernel binary artifacts outside the verified Kleaf dist before copying, while preserving unrelated text metadata for separate review. Before a real device build, complete the Kleaf-internal provider/consumer KMI review, select and inspect the missing partitions, and resolve the rootfs/command-line and trusted-AVB gates.

### Boot-argument and DTB provenance (2026-12-28)

The read-only header/bootconfig inventory returned zero for every inspected image and preserved every input hash. Stock `boot.img` and `init_boot.img` have empty header command lines; Kleaf `boot.img` is also empty. Stock `vendor_boot.img` supplies a header command line containing `cgroup_disable=memory`, `cgroup.memory=nokmem` and `bootconfig`, plus a 77-byte bootconfig containing `androidboot.load_modules_parallel=true`. Stock and Kleaf `vendor_kernel_boot.img` both have an empty header command line and zero-byte bootconfig. Kleaf `init_boot.img` and `vendor_boot.img` are absent, so the complete runtime command line cannot be reconstructed from the current Kleaf dist.

Stock `vendor_boot.img` contains two ramdisk fragments, including `vendor_ramdisk01` with the explicit name `16K`. The unpacker wrote that fragment to temporary storage during the inventory, but no stock `vendor_boot` ramdisk fragment was analyzed or selected, and no 16K fragment was used in Kleaf or AVB verification. The temporary files were removed. This does not establish the page-size identity or suitability of the other, unnamed fragment.

Fresh analysis with the prebuilt `dtc` split both vendor-kernel-boot DTB blobs into four FDT pieces. Stock blob SHA-256 is `475f94150429759137d0fdf2088774c6a37fef6b399dc9dcce834f0657d51229` at 1,542,452 bytes; Kleaf blob SHA-256 is `eb40d0aaaa65bf7c0ef952692441f8da9b0a1cd4110f30ed6e3d976e26a60afb` at 1,542,204 bytes and is byte-identical to Kleaf `dtb.img`. All four Kleaf pieces match the existing base files. Every stock and Kleaf piece has `/chosen/bootargs` with the identical SHA-256 `9ad9ddcfa1d116a0519a30a0381b296197302cae5eb04aab1ac0943b49d3d0fd`; base and merged bootargs are unchanged, and none of the 19 entries in either DTBO image produced a `chosen`, `bootargs`, `lsm=` or `cgroup` match. The shared string includes `root=/dev/ram0 rw`, `androidboot.hardware=zuma`, `androidboot.secure_boot=NONE` and `kvm-arm.protected_modules=exynos-pd,pkvm_s2mpu-v9`, but no `lsm=` or cgroup option.

`androidboot.secure_boot=NONE` occurs in both stock and Kleaf static DT metadata. It is not a reading of the phone's verified-boot state and is not evidence that AVB is disabled or should be weakened. Actual bootloader base selection, command-line concatenation and runtime state remain unproven.

System `dtc` 1.8.1 emits labels such as `chosen: chosen` and different string-list formatting; an initial label-unaware parser therefore produced false `chosen=None` results. Prebuilt `dtc` 1.6.0-Android-build, SHA-256 `1a33346edf063f7895c6b82dda7e4c71024f733a39edeb98d6133dfc50c0e463`, reproduces the existing base and merged DTS byte-for-byte with an empty diff. Label-aware analysis with that tool confirms the nodes above. Current piece hashes match the report, so the earlier stale-report hypothesis is not supported.

The remaining command-line review must compare the stock vendor-boot cgroup and parallel-loading choices with the intended rootfs and ramdisk init evidence. Kleaf's empty bootconfig must not be replaced with stock values implicitly. No configuration fragment, ramdisk fragment or boot-argument change is justified by this inventory alone.

### Kleaf image targets and measured AVB metadata (2026-12-28)

Two read-only filename searches under `workdir/kernel/out` returned `candidate_count=0` for `init_boot.img`, `vendor_boot.img`, `vbmeta.img`, `vbmeta_system.img` and `vbmeta_vendor.img`. No candidate was selected or copied. The inspected Shusky `kernel_images` call at `private/devices/google/shusky/BUILD.bazel:198-225` explicitly selects `build_vendor_kernel_boot=True` and local outputs `dtb.img` and `vendor_kernel_boot.img`; it does not select `build_vendor_boot` or declare init-boot/VBMeta outputs. The inspected `kernel_images` macro documents that `build_vendor_boot` and `build_vendor_kernel_boot` are mutually exclusive and exposes no `init_boot` parameter. Its optional `avb_sign_boot_img` signs only a boot image with `avb_boot_key` and is not set in this Shusky call. Consequently the missing partitions cannot be added by simply flipping one flag while preserving the current target: `vendor_boot` cannot be enabled alongside `vendor_kernel_boot` in this call, and init-boot/chained VBMeta need separate reviewed integration. No build file was changed and no rebuild was run.

The common `kernel_aarch64_images` alias selects the 16K variant only under `//build/kernel/kleaf:page_size_16k`; its default is the 4K variant. The page-size setting must not be changed to obtain missing images. The separate common `gki_artifacts` rule can build boot images and defaults to a public test key, but that build default is not evidence of a trusted root or of the metadata in the current artifacts.

Read-only `avbtool info_image` measurements against the current dist gave the following results, with every input hash unchanged:

| Image | SHA-256 | Measured AVB result |
| --- | --- | --- |
| `boot.img` | `a9c53c2fc76b318f1ef0185f112e9d8ea646fdc970376415cc9f24d0cc4e523f` | `Algorithm: NONE`, authentication block 0, auxiliary block 320, original size 17,113,088, VBMeta offset 17,113,088 and size 576. Hash descriptor digest `761c7fd996201d80e397dcc352b6c717e6f2d063833fa8b6c4f2f8bc4fce00a9`; property `com.android.build.boot.security_patch -> '2027-03-05'`; no public key. |
| `system_dlkm.img` | `5dcd86d2653627f905cd6dadf34bd3441faf07d8a60c3a2e6d510d476e69b575` | `Algorithm: NONE`, authentication block 0, auxiliary block 256, original size 11,890,688, VBMeta offset 12,087,296 and size 512. Hashtree root digest `3025b8d6235f204f31d26eeaad7cdb8ef090f4eaf01964dd5a5056ab567d74b8`; no public key. |
| `vendor_dlkm.img` | `ddfded61dd859f17c464efda9a00ec40f83e7e2a43c648de2cf10971c5e43716` | `Algorithm: NONE`, authentication block 0, auxiliary block 256, original size 47,816,704, VBMeta offset 48,582,656 and size 512. Hashtree root digest `58f719ad9564ad2aee74a836471635be8453ef1cb044b71c150269a985ef3c48`; no public key. |
| `vendor_kernel_boot.img` | `f0c25217cf708f221d822de4a6df7bcad884e2b466d2e41cf6a3a8fd6b1163d9` | `info_image_rc=1`: `Given image does not look like a vbmeta image.` It starts with `VNDRBOOT` and ends with zero bytes, consistent with the previously verified footerless vendor-v4 image rather than an AVB-signed image. |
| `dtbo.img` | `2b2c934b6cc1dd01f81e7927410c7b8221f6819ae755519b8e2dac4b50e8532b` | `info_image_rc=1` with the same error. It starts with DT-table magic `d7b7ab1e` and ends with DTS strings, not an AVB footer. |

Thus the current Kleaf set has no demonstrated signed authentication chain: the three readable AVB headers say `NONE`, the other two images have no VBMeta structure, and all top-level/chained VBMeta inputs are absent. `Algorithm: NONE` and the build rule's test-key default do not establish authentication or a trusted root. The security-patch property is image metadata, not a device reading. This remains an experimental, incomplete artifact set, not a flashable or verified-boot-ready image set. A separate reviewed build/AVB integration, independent trusted-root evidence and authorized device-state readings are required; verified boot must not be disabled and stock keys or chain metadata must not be reused implicitly.

## External configure-only feasibility result

A manual configure-only harness was run on the external PC against clean, exact checkouts of the common kernel, GS devices and GS modules listed above. The Pixel 9 reference device repository supplied the reference-derived tool and environment pattern. The tracked official adaptation-tools pin remains `585716f65a0fd5dc46efe7a552e4b5213fdbfb0d`; the inspected personal `personal/notkit/build-kleaf-modules` revision `93560e3865171f1c8c3b6e97d54103cd123bd707` still invokes Make and was not treated as a Kleaf frontend or a new official pin.

The corrected run generated `gki_defconfig`, then merged `zuma_defconfig`, `shusky_defconfig` and UBports `arch/arm64/configs/halium.config`, running `olddefconfig` after each merge. It used `ARCH=arm64`, `CROSS_COMPILE=aarch64-linux-gnu-`, `LLVM=1`, `LLVM_IAS=1`, pinned Clang `r487747c` and pinned pahole `v1.23` (`PAHOLE_VERSION=123`). `BCMDHD=4398` was a Shiba feasibility substitution, not stock-verified metadata. System host utilities were used; this was not a byte-for-byte reproduction of the adaptation tool's restricted `PATH` or Kleaf's resolved toolchain flags.

The selected configure checks ended with `configure-ref-gnu result: PASS`. The preserved config SHA-256 was `b3db30bbeae3a9336b1ccd61beff039c1a78bc699f6ee037aa07941e242619f7`. Kconfig selected Clang 17.0.2, LLD, LLVM AS, ThinLTO, BTF and module BTF with the pinned pahole capabilities. A same-source control without `halium.config` also completed; its preserved config SHA-256 was `a72956863f327794afd9830a82104c835157aa283e94b6e2a814a217041577be`. No target kernel, DTS, modules, boot images or rootfs images were built. The earlier host-GCC run and manual Android-triple run are not evidence for this result.

The hosted `CC_CAN_LINK` and `CC_CAN_LINK_STATIC` probes did not enable those symbols, so `UAPI_HEADER_TEST` was absent. These are hosted userspace probes, not `vmlinux` link tests; they must not be forced on or cited as a kernel link failure. `CONFIG_LOCALVERSION=""` in `.config` is distinct from the exported kbuild `LOCALVERSION=-android14-11`; the actual kernel release string still needs separate verification before relying on module paths.

### Controlled config comparison

| Comparison | Result |
| --- | --- |
| Corrected reference config versus prior manual Clang config | Five differences, all pahole/BTF capability corrections |
| With UBports `halium.config` versus without it | 65 final-symbol differences |
| Without the fragment versus the existing verified mixed config | 50 differences |
| With the fragment versus the existing verified mixed config | 54 differences |
| Three-way classification relative to verified mixed | 29 resolved by the fragment, 33 introduced by it, three changed but unresolved, and 18 baseline differences |

Of the 65 with/without effects, 29 intersected keys explicitly present in the fragment and 36 were dependency-driven or other final-config effects. The three-way labels are review categories across different source/build routes, not pass/fail results, and their counts are not additive with the pairwise counts.

### Tracked-requirement matrix and isolated probe

The follow-up read-only matrix covered 34 explicit assignments from the tracked common and device-only fragments. Nineteen were aligned, eight had only a `base!=verified` flag because the UBports fragment restored the tracked/verified value, and seven needed review: five missing `y` values (`CGROUP_DEVICE`, `CGROUP_PIDS`, `FHANDLE`, `NET_CLS_CGROUP` and `RT_GROUP_SCHED`) plus the direct `BT_HCIVHCI` and `LSM` conflicts.

A subsequent configure-only probe first proved that copying the reference config through `olddefconfig` was byte-identical. It then merged only `CGROUP_PIDS=y`, `FHANDLE=y`, `NET_CLS_CGROUP=y` and `RT_GROUP_SCHED=y`. The probe passed and changed exactly five final symbols: those four options plus `CGROUP_NET_CLASSID=y`, selected by `NET_CLS_CGROUP`. All isolation checks passed: `CGROUP_DEVICE`, Bluetooth/HCIVHCI, LSM, default-security and LTO values stayed unchanged. This establishes Kconfig acceptance only, not requirements, compilation, KMI/ABI or runtime approval.

### Requirements evidence and recommendation

- The maintained UBports standalone guide's minimal boot list explicitly requires `CONFIG_FHANDLE=y`, along with `DEVTMPFS`, `SYSVIPC`, `IPC_NS`, `NET_NS`, `PID_NS`, `USER_NS`, `UTS_NS` and `VT`. Of those nine options, only `FHANDLE` is `n` in the reference config; the other eight are `y`. Restore `FHANDLE=y` in any future UBports Shiba fragment. It is already present in the tracked common fragment.
- The Halium build guide recommends `mer-kernel-check`. The inspected script marks `FHANDLE` as required, `CGROUP_DEVICE` and `NET_CLS_CGROUP` as optional systemd warnings, and `BT_HCIVHCI=y` as an optional recommendation when bluebinder is used. It contains no `CGROUP_PIDS` or `RT_GROUP_SCHED` requirement. This generic/legacy script also conflicts with modern route choices—for example, it requests `DEVTMPFS_MOUNT=y` where the reference and verified configs have `n`—so it is supporting evidence, not an acceptance gate.
- Do not enable `CGROUP_PIDS`, `NET_CLS_CGROUP` or `RT_GROUP_SCHED` solely to match the verified config. Their clean probe result establishes feasibility only; actual rootfs/container requirements must justify them. `RT_GROUP_SCHED` also has documented runtime consequences for realtime task bandwidth.
- Keep `CGROUP_DEVICE=n` pending the UBports GKI-ABI warning and an actual snap/rootfs requirement. Keep `BT_HCIVHCI` policy route-specific; the optional bluebinder recommendation does not invalidate the existing verified modular KMI route or justify moving `m` into the global fragment.
- The UBports AppArmor guide documents default-AppArmor intent but uses older `CONFIG_DEFAULT_SECURITY="apparmor"` syntax and older patch examples. It does not specify the exact Linux 6.1 `CONFIG_LSM` list. Review `DEFAULT_SECURITY_APPARMOR`, `LSM` and the actual boot `lsm=` parameter with the rootfs rather than forcing the verified SELinux default or shorter list.

### Fragment decisions still open

- `CONFIG_BT_HCIVHCI` is `y` with the UBports fragment but `m` in the existing verified mixed config and tracked device-only fragment; Bluetooth and RFKILL also change between built-in and modular. The three changed-but-unresolved symbols are exactly `CONFIG_BT_HCIVHCI`, `CONFIG_DEFAULT_SECURITY_APPARMOR` and `CONFIG_LSM`. Keep device-only policy separate, and validate the chosen route's KMI and module lists rather than mixing built-in and modular artifacts. Do not silently move `CONFIG_BT_HCIVHCI=m` into the global fragment.
- The UBports fragment selects ThinLTO, while the verified mixed config selects `CONFIG_LTO_NONE=y`. Configure acceptance does not establish compilation, linking, KMI compatibility or resource requirements.
- Default AppArmor is `y` with the fragment but `n` in verified mixed; default SELinux changes in the opposite direction. The extended/reordered `CONFIG_LSM` also differs from verified mixed. Review the rootfs security policy and the actual boot `lsm=` command line together.
- The fragment disables `CONFIG_MODULE_SIG_PROTECT` where verified mixed has `y`, extends the Anbox binder device list, and enables Squashfs/compression, Docker/LXD networking and tmpfs xattr options. Review external-module signing/KMI protection and actual Ubuntu Touch/rootfs requirements before accepting or rejecting those changes.
- Baseline differences independent of the fragment include `CONFIG_CGROUP_DEVICE`, `CONFIG_CGROUP_PIDS`, `CONFIG_CGROUP_NET_CLASSID`, `CONFIG_NET_CLS_CGROUP`, `CONFIG_RT_GROUP_SCHED`, `CONFIG_FHANDLE` and `CONFIG_UNIX_SCM`. The isolated probe and requirements review above resolved the technical feasibility of four options and the direct minimal-boot justification for `FHANDLE`; they did not justify copying every verified value. `CGROUP_DEVICE` and `UNIX_SCM` still need separate requirement review, and the UBports `CGROUP_DEVICE` FIXME remains an ABI blocker.
- Source/build-route differences include `CONFIG_IOVAD_VENDOR_HOOKS=m` versus verified `CONFIG_IOVAD_BEST_FIT_ALGO=m`, plus `UDMABUF`, `MEMFD_ASHMEM_SHIM`, `PAGE_BLOCK_ORDER`, `PIXEL_EM_*` and `ARM_SDE_INTERFACE`. Do not mix UBports source metadata or modules with the verified AOSP/Kleaf dist. The `CC_CAN_LINK*` and `UAPI_HEADER_TEST` differences are hosted-probe/build-route differences, not proof of a target link failure.

The matrix and isolated probe are complete. `FHANDLE=y` now has direct minimal-boot justification and is already tracked; the other probed options must not be promoted without actual rootfs evidence. Before editing fragments or starting a new UBports Make-route compilation, resolve the remaining Bluetooth/HCIVHCI, LTO, AppArmor/LSM, module-signature, `CGROUP_DEVICE` and source-route choices against the intended rootfs and boot command line. No tracked fragment was changed by these probes.

## Unresolved Pixel 8 blockers

1. The pinned official `build-kernel.sh` drives a Make-based `make O=...` build and `modules_install`. This port's verified Pixel kernel uses Google's Kleaf/Bazel build and produces GKI/DLKM images. The external configure-only test shows that the UBports Make route can generate a config from the exact pinned sources, but it did not run the official driver, compile, install modules or produce images. A complete adaptation still needs a reviewed integration; do not mix the Make-route config or modules with the verified Kleaf dist. The new wrapper bypasses the driver only for its narrow vendor-v4 repack operation.
2. `deviceinfo_bootimg_has_vendor_kernel_boot_partition` only changes DTB handling in the pinned `make-bootimage.sh`. That script has no `vendor_kernel_boot.img` output. The new wrapper can add one explicitly named fragment to an exact footerless vendor-v4 image and verify the result, but it does not yet implement reviewed fragment replacement, AVB/footer or partition-padding handling, other boot partitions, or device-tarball integration.
3. No reviewed `deviceinfo` maps the complete stock/built boot, init-boot, vendor-boot, vendor-kernel-boot and DTBO artifacts and command lines. The stock comparison above is only a partial read-only mapping and does not resolve that gap. No real `deviceinfo`, ramdisk overlay or rootfs overlay is added yet.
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
