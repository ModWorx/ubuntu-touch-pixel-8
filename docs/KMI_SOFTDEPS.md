# Optional KMI softdep classification

Reviewed on 2026-12-26 using the existing verified Kleaf dist, its real `kmi-summary.json`/`kmi-modules.json`, the mixed kernel config, generated load lists, and pinned public driver source. This is static evidence, not runtime module-loading or hardware validation.

## Result

All nine reported targets remain visible as optional review entries. None is a hard dependency failure.

- **Covered by current static evidence (5):** USB PHY, CPUPM/MCT, MFC/IOMMU, IOVAD/IOMMU, and Mali memory-group management.
- **Optional absence still unresolved (4):** EL3/EL2, GSA/pKVM S2MPU, and the two I²C/`vh_i2c` hints.
- **Source changes justified by this review:** none. In particular, no provider stub, forced module load, KMI-check bypass, or generated-file edit is added.

The dist-root `modules.dep`, `modules.softdep`, and `modules.alias` files were absent during the PC check. That does **not** prove they are absent from the boot ramdisk. Their generated contents inside the actual image, the exact pinned init revision, bootconfig, and runtime probe order remain separate validation items, especially for GSA.

## Classifications

| Consumer and reported target | Real evidence | Classification |
| --- | --- | --- |
| `dwc3-exynos-usb.ko` → `phy-exynos-usbdrd-super` | Mixed config has legacy `CONFIG_PHY_EXYNOS_USBDRD` unset and `CONFIG_PHY_EXYNOS_USBDRD_EUSB=m`. ELF hard dependencies include `phy-exynos-usbdrd-eusb-super`, which is present in dist. `phy/samsung/Kbuild:2-11` shows that eUSB and legacy PHY are different modules. | **Covered through a hard dependency on the correct eUSB provider.** The legacy softdep is redundant for this config; no edit is justified. |
| `exynos-cpupm.ko` → `exynos_mct` | `exynos-cpupm.c:1550-1553` declares `pre: exynos_mct_v3 exynos_mct` on Zuma. Mixed config has legacy MCT unset and `CONFIG_CLKSRC_EXYNOS_MCT_V3_GS=m`; `exynos_mct_v3.ko` is present. | **Covered by the explicitly named v3 alternate.** Legacy absence is expected, not a missing provider defect. |
| `exynos-pd_el3.ko` → `exynos-el2` | The target is absent from dist and `modules.builtin`; ELF has no hard dependencies. `exynos-pd_el3.c:14-77` issues SMCCC calls directly and exports the privileged-register helpers. No `exynos-el2` provider or config requirement was found in the inspected pinned trees. | **Optional absence unresolved.** Static KMI does not fail, but the intended EL2/EL3 runtime relationship is not proven. Do not invent a provider or change the hint without more evidence. |
| `exynos_mfc.ko` → `samsung_iommu` | Mixed config has legacy IOMMU unset and `CONFIG_SAMSUNG_IOMMU_V9=m`; `samsung_iommu_v9.ko` is present. MFC names only the legacy softdep, but the real `modules.load` and `vendor_kernel_boot.modules.load` place v9 at line 88 and MFC at line 124. | **Covered for the current load list by the earlier v9 provider.** The legacy-only hint is not a general v9 load-order guarantee; runtime IOMMU binding remains unvalidated. |
| `gsa.ko` → `pkvm-s2mpu` | Mixed config has legacy S2MPU unset, `CONFIG_PKVM_S2MPU_V9=m`, and `CONFIG_GSA_PKVM=m`. GSA's ELF hard dependency is only `trusty-ipc`; its softdep names only legacy `pkvm-s2mpu`. The real load lists place GSA at line 64 and `pkvm-s2mpu-v9.ko` at line 74. `gsa_mbox.c:170-197` looks up the OF device object, while `468-503` later uses runtime PM on it. | **Unresolved potential name/order issue, not a demonstrated failure.** The exact hint does not cover v9 and the list order is reversed, but OF device creation is distinct from driver binding and later runtime-PM use may occur after all modules load. Inspect generated image metadata and runtime probing before considering a patch. |
| `i2c-acpm.ko` → `vh_i2c` | Target absent; ELF has no hard dependencies. `i2c-acpm.c:47-113` registers an adapter through the standard I²C core and declares only the optional `vh_i2c` pre-hint. No provider or config requirement was found in the inspected trees. | **Optional absence unresolved.** No evidence justifies a fake provider or a source change; physical-bus runtime behavior remains untested. |
| `i2c-exynos5.ko` → `vh_i2c` | Target absent; the only ELF hard dependency is `exynos-cpupm`. `i2c-exynos5.c:1542-1547` declares the same optional pre-hint. No provider or config requirement was found in the inspected trees. | **Optional absence unresolved.** As with ACPM, absence is not promoted to a hard failure without consumer evidence. |
| `iovad-best-fit-algo.ko` → `samsung_iommu` | `iovad-best-fit-algo.c:142-144` declares both `post: samsung_iommu_v9` and `post: samsung_iommu`. Mixed config selects v9 and dist contains it. The real load lists place IOVAD at line 87 and v9 at line 88, consistent with post-softdep ordering. | **Covered by the explicitly named v9 alternate.** Legacy absence is expected. |
| `mali_kbase.ko` → `memory_group_manager` | No standalone target exists, but `mali_pixel/Kbuild:39-42` links `memory_group_manager.o` into `mali_pixel.ko`. Mali kbase has both a hard dependency and a pre-softdep on `mali_pixel`, which is present. | **Covered by an integrated provider and hard dependency.** Standalone absence is expected, not missing functionality. |

## Loader interpretation and limits

Official LineageOS 23.2 loader source at `eb2de7321317226bbc1951382b3171fa59bb4d1d` was inspected as supporting evidence. `first_stage_init.cpp:270-285` constructs `Modprobe`; `libmodprobe.cpp:63-104` loads hard dependencies, pre-softdeps, the target, and post-softdeps; and `261-270` iterates the listed modules. Therefore reverse line order alone does not prove a defect. This branch-head source is not asserted to be the exact PC-pinned `system/core` revision, and `androidboot.load_modules_parallel` plus the actual image's generated metadata still require review.

The existing verified dist predates kernel patch `0007`; this softdep review does not rebuild it or establish post-patch KMI/DTBO validity. Static dependency and source matching do not prove module loading, driver probing, bootability, or hardware support.
