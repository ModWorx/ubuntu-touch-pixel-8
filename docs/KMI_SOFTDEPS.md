# Optional KMI softdep classification

Reviewed on 2026-12-26 using the existing verified Kleaf dist, its real `kmi-summary.json`/`kmi-modules.json`, the mixed kernel config, generated load lists, and pinned public driver source. This is static evidence, not runtime module-loading or hardware validation.

## Result

All nine reported targets remain visible as optional review entries. None is a hard dependency failure.

- **Covered by current static evidence (5):** USB PHY, CPUPM/MCT, MFC/IOMMU, IOVAD/IOMMU, and Mali memory-group management.
- **Confirmed metadata/order mismatch (1):** GSA names only legacy `pkvm-s2mpu`; the selected v9 provider loads later in the inspected sequential metadata. No functional failure is demonstrated, so this remains a runtime-review item rather than a justified source patch.
- **Optional absence still unresolved (3):** EL3/EL2 and the two I²C/`vh_i2c` hints.
- **Source changes justified by this review:** none. In particular, no provider stub, forced module load, KMI-check bypass, or generated-file edit is added.

The dist-root metadata files were absent during an earlier PC check, but fresh extraction of the actual boot ramdisk subsequently found `modules.alias`, `modules.builtin`, `modules.dep`, `modules.load`, and `modules.softdep` under the versioned module directory. The image SHA-256 was `f0c25217cf708f221d822de4a6df7bcad884e2b466d2e41cf6a3a8fd6b1163d9`, the input hash remained unchanged, and the derived CPIO was byte-identical to the sole fresh image fragment. The exact pinned `system/core` revision is `eb2de7321317226bbc1951382b3171fa59bb4d1d`, matching the inspected loader source.

## Classifications

| Consumer and reported target | Real evidence | Classification |
| --- | --- | --- |
| `dwc3-exynos-usb.ko` → `phy-exynos-usbdrd-super` | Mixed config has legacy `CONFIG_PHY_EXYNOS_USBDRD` unset and `CONFIG_PHY_EXYNOS_USBDRD_EUSB=m`. ELF hard dependencies include `phy-exynos-usbdrd-eusb-super`, which is present in dist. `phy/samsung/Kbuild:2-11` shows that eUSB and legacy PHY are different modules. | **Covered through a hard dependency on the correct eUSB provider.** The legacy softdep is redundant for this config; no edit is justified. |
| `exynos-cpupm.ko` → `exynos_mct` | `exynos-cpupm.c:1550-1553` declares `pre: exynos_mct_v3 exynos_mct` on Zuma. Mixed config has legacy MCT unset and `CONFIG_CLKSRC_EXYNOS_MCT_V3_GS=m`; `exynos_mct_v3.ko` is present. | **Covered by the explicitly named v3 alternate.** Legacy absence is expected, not a missing provider defect. |
| `exynos-pd_el3.ko` → `exynos-el2` | The target is absent from dist and the actual ramdisk `modules.builtin`; ELF and generated `modules.dep` have no hard dependencies. Actual `modules.softdep` contains `softdep exynos_pd_el3 pre: exynos-el2`. `exynos-pd_el3.c:14-77` issues SMCCC calls directly and exports the privileged-register helpers. No `exynos-el2` provider or config requirement was found in the inspected pinned trees. | **Optional absence unresolved.** Static KMI does not fail, but the intended EL2/EL3 runtime relationship is not proven. Do not invent a provider or change the hint without more evidence. |
| `exynos_mfc.ko` → `samsung_iommu` | Mixed config has legacy IOMMU unset and `CONFIG_SAMSUNG_IOMMU_V9=m`; `samsung_iommu_v9.ko` is present. MFC names only the legacy softdep, but the real `modules.load` and `vendor_kernel_boot.modules.load` place v9 at line 88 and MFC at line 124. | **Covered for the current load list by the earlier v9 provider.** The legacy-only hint is not a general v9 load-order guarantee; runtime IOMMU binding remains unvalidated. |
| `gsa.ko` → `pkvm-s2mpu` | Mixed config selects `CONFIG_PKVM_S2MPU_V9=m` and `CONFIG_GSA_PKVM=m`. Actual `modules.softdep` contains only `softdep gsa pre: pkvm-s2mpu`; that target is absent from `modules.dep` and has no alias match. GSA's own load line is 64 and v9's is 74, with no v9 reverse-trigger consumer whose own line is earlier than GSA's; `eh` is the earliest at 68. GSA can load earlier as a hard dependency of `ehld` at line 21, with Coresight, ETM and SJTAG also before v9. `gsa_mbox.c:170-197` looks up the OF device object, while data-transfer commands later use runtime PM. No GSA data-transfer call was found in the reviewed GSA/EHLD/Coresight/ETM probe paths, and SJTAG probe's `GET_STATUS` is not in `is_data_xfer()`. | **Confirmed incomplete legacy hint and static provider-after-consumer order, but no functional failure demonstrated.** OF device creation is distinct from driver binding, and no early probe requirement for S2MPU runtime PM was demonstrated. Keep runtime probing open; no GSA patch is justified by the current evidence. |
| `i2c-acpm.ko` → `vh_i2c` | Target is absent from dist and actual `modules.builtin`; ELF and generated `modules.dep` have no hard dependencies. Actual `modules.softdep` contains `softdep i2c_acpm pre: vh_i2c`. `i2c-acpm.c:47-113` registers an adapter through the standard I²C core and declares only the optional pre-hint. No provider or config requirement was found in the inspected trees. | **Optional absence unresolved.** No evidence justifies a fake provider or a source change; physical-bus runtime behavior remains untested. |
| `i2c-exynos5.ko` → `vh_i2c` | Target is absent from dist and actual `modules.builtin`. Actual `modules.softdep` contains `softdep i2c_exynos5 pre: vh_i2c`; generated hard dependencies include `exynos-cpupm`, consistent with the ELF metadata. `i2c-exynos5.c:1542-1547` declares the same optional pre-hint. No provider or config requirement was found in the inspected trees. | **Optional absence unresolved.** As with ACPM, absence is not promoted to a hard failure without consumer evidence. |
| `iovad-best-fit-algo.ko` → `samsung_iommu` | `iovad-best-fit-algo.c:142-144` declares both `post: samsung_iommu_v9` and `post: samsung_iommu`. Mixed config selects v9 and dist contains it. The real load lists place IOVAD at line 87 and v9 at line 88, consistent with post-softdep ordering. | **Covered by the explicitly named v9 alternate.** Legacy absence is expected. |
| `mali_kbase.ko` → `memory_group_manager` | No standalone target exists, but `mali_pixel/Kbuild:39-42` links `memory_group_manager.o` into `mali_pixel.ko`. Mali kbase has both a hard dependency and a pre-softdep on `mali_pixel`, which is present. | **Covered by an integrated provider and hard dependency.** Standalone absence is expected, not missing functionality. |

## Loader interpretation and limits

The pinned manifest confirms that the inspected LineageOS loader is the exact `system/core` revision `eb2de7321317226bbc1951382b3171fa59bb4d1d`. `first_stage_init.cpp:270-285` constructs `Modprobe`; the versioned module-directory path uses `LoadListedModules`, while the fallback can select parallel loading only when bootconfig contains the exact `androidboot.load_modules_parallel = "true"` string at `438-440`. The separately extracted bootconfig had no `load_modules_parallel` entry, so the inspected image uses sequential loading.

`libmodprobe.cpp:63-104` loads hard dependencies, attempts pre-softdeps non-strictly, loads the target, and attempts post-softdeps; `261-270` iterates the load list. A missing optional softdep is therefore not a hard failure. Own load-list lines are not effective load order because hard dependencies can load a module while an earlier consumer is processed. `scripts/module_load_order.py` reports these reverse-trigger paths without claiming successful `insmod` or driver probing.

## Generated alias review

The real metadata contains one alias record rejected by the pinned three-token callback: `alias platform:s2mpg14 Power key s2mpg14_key`. `module_config.cpp:97-110` requires three tokens and `284-303` ignores callback failure, so pinned init skips this alias after logging an error. The analysis reports it through `skipped_alias_count=1` and `skipped_alias_samples` rather than hiding it.

A separate hash-gated analysis found `s2mpg14_key` directly in `modules.dep` with no hard dependencies and in `modules.load` at line 118, with no reverse-trigger consumers. **No effect on the current explicit load list is demonstrated.** Automatic alias-based loading and runtime probing remain unvalidated. No generated metadata is edited.

## Validation scope

Fresh extraction returned `metadata_rc=0` with `input_changed=False`; the GSA, GSA-consumer, and alias-impact analyses returned zero. Full PC `SKIP_VENDOR=1 ./scripts/verify.sh` and clean-archive REUSE passed at `6aa023a` with 58/58 files covered. The subsequent documentation-only validation record is not represented as a separately tested head; the full-suite result is attributed to `6aa023a`.

The existing verified dist predates kernel patch `0007`; this softdep review does not rebuild it or establish post-patch KMI/DTBO validity. Static dependency and source matching do not prove module loading, driver probing, bootability, or hardware support.
