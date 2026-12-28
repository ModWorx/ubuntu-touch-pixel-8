# Shiba DTBO compatible consumer classification

This is a static classification of the verified Kleaf Shiba MP inputs at `1145f8a`, using the real boot/DLKM metadata, mixed kernel config, merged DTS inventories and pinned public sources. The boot image SHA-256 is `f0c25217cf708f221d822de4a6df7bcad884e2b466d2e41cf6a3a8fd6b1163d9`; all watched input hashes remained unchanged. It is not proof of bootloader selection, driver probing or hardware behavior.

The inspected resolved-source pins are AOSP common `8769cc47188c3bdca2a34d39ba0f39a945b85465`, SoC/GS `057ab18a9cc0e318538b419eafc565a7fbe1d320`, LWIS `d44129763e045e0e6a5b12ca77f2255d8c372989`, Shusky `a88953f657282d6e52c6c0b3669ca3a890907518` and Zuma `eb90f2862e78b4c409ff992e116c44e81f836e9e`. The external resolved manifest is `workdir/kernel-pinned.xml`.

## Verified container relationship

At `a136e46`, the real PC `dtbo-container` run returned zero for `dtbo.img` SHA-256 `2b2c934b6cc1dd01f81e7927410c7b8221f6819ae755519b8e2dac4b50e8532b`. It strictly parsed 19 entries in 2,131,921 bytes, with 32-byte header/entry structures, entries at offset 32, page size 4096, version 0 and a contiguous layout. Payload bounds, overlap, gap and FDT structure checks passed; all watched input hashes remained unchanged. Payloads are packed without mandatory absolute 4-byte alignment, matching the official `mkdtimg` writer, so alignment is recorded rather than required.

Entry 18 is the only payload matching the individual Shiba MP overlay and is byte-identical to it. The overlay SHA-256 is `9901cce2681468737ab256c668d6b23b50d3e8e583e341627125769ca6ab9d19`; the entry has offset 2,023,699, size 108,222, `id=0x40306`, `rev=0x10000`, four zero custom words, and root `board_id=0x40306`/`board_rev=0x10000`. Thus its entry and root selection metadata are consistent. This does not establish the bootloader's policy or actual choice.

The four merge-report base pieces and their named files match `dtb.img` byte-for-byte, but every base root has `compatible=['google,zuma']` and no `board_id` or `board_rev`: `zuma-a0-foplp.dtb`, `zuma-a0-ipop.dtb`, `zuma-b0-foplp.dtb` and `zuma-b0-ipop.dtb`. They are overlay-analysis inputs, not a verified bootloader selection set; the report records `unproven_base_roots_lack_selection_metadata`. An empty direct-root `compatible` on an overlay entry does not remove compatibles inside its fragments. The full ignored report is `workdir/ubports-android16/kleaf-inventory/dtbo/container-inventory.json`.

## Coverage

Every one of the 208 input compatible values is accounted for as follows:

| Evidence set | Retained in all four merged bases | Replaced/absent in all four | Total |
| --- | ---: | ---: | ---: |
| Generated artifact alias with dist module path | 138 | 1 | 139 |
| Manually classified in the table below | 68 | 1 | 69 |
| **Total** | **206** | **2** | **208** |

The tool's triage statuses are not the final classes. Its corrected real report contains 139 `artifact_alias`, 47 `source_candidate`, five `review_literal` and 17 `unresolved` records. The 47 source candidates and five review literals are all retained; 16 unresolved records are retained and one is replaced. The full reproducible report is the ignored PC file `workdir/ubports-android16/kleaf-inventory/dtbo/driver-inventory.json`, which records every alias, module path, source occurrence and per-base presence bitmask.

The C-aware lexer fix at `293e2a0` and reserved-memory/context fix at `1145f8a` supersede the provisional earlier 43/8/18 source grouping. In particular, `samsung,exynos-devfreq-root` now has two exact OF-match occurrences. Alias mappings and the 208/206 DT set comparisons were not affected by the former lexer bug.

## Replaced input values

- `google,zuma` has no alias or source occurrence and is absent from every merged base. The root fragment deliberately replaces it with `google,ZUMA SHIBA\0google,ZUMA`. These are board identities, not missing platform drivers.
- `samsung,s6e3hc3` is absent from every merged base because the later overlay replaces the `drmdsim0` property with `google,bigsurf`. Its old artifact aliases still map to `panel-samsung-s6e3hc3.ko` in boot and vendor metadata. Retention of that module and alias does not mean the old compatible remains in the merged DT.

## All non-artifact-alias values

`AOSP/` below means `aosp/`; `SoC/` means `private/google-modules/soc/gs/`; `LWIS/` means `private/google-modules/lwis/`. “Exact source” identifies a pinned source consumer, not automatic proof that the driver is built or bound. Rows that also name config, dist or load-list evidence have the stronger static artifact evidence stated explicitly.

| Compatible | Final static class | Pinned consumer and evidence |
| --- | --- | --- |
| `android,bcmdhd_wlan` | Exact source platform driver | OF matches in `private/google-modules/wlan/bcm4383/dhd_linux_platdev.c:446`, with bcm4389/bcm4390 variants; other literals are not separate consumers |
| `android,trusty-irq-v1` | Exact source driver | `private/google-modules/trusty/drivers/trusty/trusty-irq.c:595` OF match |
| `android,trusty-log-v1` | Exact source driver | `private/google-modules/trusty/drivers/trusty/trusty-log.c:982` OF match |
| `android,trusty-smc-v1` | Exact source driver | `private/google-modules/trusty/drivers/trusty/trusty.c:1235` OF match |
| `arm,amba-bus` | Generic bus/population value | `AOSP/drivers/of/platform.c:24-29` and `AOSP/drivers/bus/simple-pm-bus.c:74-77`; `CONFIG_ARM_AMBA=y` |
| `arm,armv8-pmuv3` | Exact source driver | `AOSP/drivers/perf/arm_pmuv3.c:1287` OF match |
| `arm,armv8-timer` | Exact source driver | `AOSP/drivers/clocksource/arm_arch_timer.c:1290` OF match |
| `arm,armv9` | CPU binding identity; no direct compatible driver expected | `AOSP/drivers/of/base.c:828-857` finds CPUs by node name/type; `AOSP/drivers/cpuidle/cpuidle-psci.c:332-390` uses `enable-method` and idle-state relationships instead of this compatible |
| `arm,coresight-static-funnel` | Standard source consumer; standard framework inactive | `AOSP/drivers/hwtracing/coresight/coresight-funnel.c:342` has the source match, but `CONFIG_CORESIGHT` is unset. The enabled vendor ETM route handles funnels through separate `device_type` nodes; see the Coresight note below |
| `arm,coresight-tmc` | AMBA binding with inactive standard driver and alternate vendor consumer | Standard `AOSP/drivers/hwtracing/coresight/coresight-tmc-core.c:578-603` uses AMBA IDs, but `CONFIG_CORESIGHT` is unset. Vendor `exynos-coresight-etm` directly programs TMC registers through separate ETF/ETR `device_type` nodes; no direct active binding of these compatible nodes is claimed |
| `arm,embedded-trace-extension` | Standard source consumer; standard framework inactive | `AOSP/drivers/hwtracing/coresight/coresight-etm4x-core.c:2160` has the source match, but `CONFIG_CORESIGHT` is unset. `CONFIG_EXYNOS_CORESIGHT_ETM=m` supplies the separate vendor ETM route |
| `arm,gic-v3` | Exact interrupt-chip declaration | `AOSP/drivers/irqchip/irq-gic-v3.c:2278`: `IRQCHIP_DECLARE(gic_v3, "arm,gic-v3", gic_of_init)` |
| `arm,idle-state` | Generic cpuidle match | OF users in `AOSP/drivers/cpuidle/cpuidle-arm.c:66`, `cpuidle-big_little.c:75` and `cpuidle-psci.c:211-213` |
| `arm,pl330` | AMBA binding value with artifact module | Vendor `SoC/drivers/dma/pl330.c` matches peripheral ID `0x00041330` through `module_amba_driver`, not an OF literal. `CONFIG_PL330_DMA_GS=m`; `pl330.ko` exists and is in boot `modules.load` |
| `arm,primecell` | Generic AMBA creation/binding value | `AOSP/drivers/of/platform.c:380-385` creates an AMBA device; `AOSP/drivers/amba/bus.c:207-235` matches the driver's peripheral-ID table |
| `arm,psci-1.0` | Generic PSCI/cpuidle consumer | `AOSP/drivers/cpuidle/cpuidle-psci-domain.c:130` and `AOSP/drivers/firmware/psci/psci.c:749` |
| `arm-memlat-cpugrp` | Exact custom devfreq driver | `SoC/drivers/devfreq/google/arm-memlat-mon.c:1008` OF match; WHI variant also exists |
| `arm-memlat-mon` | Exact custom devfreq driver | `SoC/drivers/devfreq/google/arm-memlat-mon.c:1009,1017` OF matches; WHI variant also exists |
| `at,24c08` | I²C modalias fallback with artifact module | `AOSP/drivers/of/base.c:1223-1235` strips the vendor prefix to `24c08`; `AOSP/drivers/i2c/i2c-core-base.c:133-153` permits the I²C-ID fallback; `at24.c` has ID `24c08` and implements that fallback. `CONFIG_EEPROM_AT24=m`, `at24.ko` exists and is in boot `modules.load` |
| `cs40l26-codec` | Custom MFD-child/software-node consumer | `private/google-modules/amplifiers/cs40l26/cs40l26-tables.c:285-286` and `cs40l26-codec.c:1248`; prior probe review found parent driver data and no DT `reg` requirement |
| `dsulat-devfreq` | Exact custom devfreq driver | `SoC/drivers/devfreq/google/dsulat-devfreq.c:312` OF match |
| `dsulat-devfreq-root` | Exact custom devfreq root driver | `SoC/drivers/devfreq/google/dsulat-devfreq.c:351` OF match |
| `exynos,dp_ado_rmem` | Exact reserved-memory declaration | `private/google-modules/display/samsung/dp_audio/dp_dma.c:183-190`: `RESERVEDMEM_OF_DECLARE`; Shusky audio DTS also links `dpado_mem` through `memory-region` |
| `exynos,ect_rmem` | Reserved-memory phandle consumer; no direct literal expected | `zuma/dts/zuma.dtsi` links `exynos-ect` to `ect_binary` with `memory-region`; `SoC/drivers/soc/google/ect_parser.c:2719-2723` parses the phandle and calls `of_reserved_mem_lookup` |
| `exynos,modem_if` | Exact reserved-memory declaration | `private/google-modules/radio/samsung/s5300/shm_ipc.c:96` and s5400 variant use `RESERVEDMEM_OF_DECLARE`; `zuma/dts/zuma-cp-s5300-sit.dtsi:481-485` links all four CP reserved-memory nodes by phandle |
| `exynos,seclog` | Exact reserved-memory declaration | `SoC/drivers/soc/google/exynos-seclog.c:213`: `RESERVEDMEM_OF_DECLARE`; this is distinct from the platform match `samsung,exynos-seclog` |
| `fixed-clock` | Generic clock driver | `AOSP/drivers/clk/clk-fixed-rate.c:227` OF match |
| `google,ZUMA` | Merged root/board identity | Present as a secondary root compatible; no platform driver expected |
| `google,ZUMA SHIBA` | Merged root/board identity | Primary root compatible replacing `google,zuma`; no platform driver expected |
| `google,bldr_log` | **Legacy/binding-only; no in-kernel consumer demonstrated** | `zuma/dts/zuma-rmem.dtsi:15-19` defines `bootloader_log`, its registers and `memory-region`. The exact pinned AOSP common has no `fs/pstore/bldr_log.c`; an older reference driver uses inapplicable `qcom,bldr_log`/`bl_log` names. The targeted C/H search found no consumer, every-dist-`.ko` string scans found no matching BLDR names, and `logbuffer.c` has no OF/reserved-memory probe. External bootloader/userspace or runtime use remains unproven, not a demonstrated Pixel-port defect |
| `google,debug-kinfo` | Exact source driver | `AOSP/drivers/android/debug_kinfo.c:182` OF match |
| `google,debug-snapshot-built` | Exact source driver | `SoC/drivers/soc/google/debug/debug-snapshot-built.c:192` OF match |
| `google,debug-snapshot-qdump` | Exact source driver | `SoC/drivers/soc/google/debug/debug-snapshot-qd.c:272` OF match |
| `google,debug-snapshot-sfrdump` | Exact source driver | `SoC/drivers/soc/google/debug/debug-snapshot-sfrdump.c:180` OF match |
| `google,fps-touch-handler` | Exact custom platform driver | `private/google-modules/fingerprint/goodix/fps_touch_handler/fps_touch_handler.c:923` OF match; prior review found no DT `reg` lookup |
| `google,lwis-dpm-device` | Macro-generated exact source consumer | `LWIS/lwis_device.h:37` defines the value; `LWIS/lwis_device_dpm.c:141-152` uses it in the OF match table |
| `google,lwis-ioreg-device` | Macro-generated exact source consumer | `LWIS/lwis_device.h:35`; `LWIS/lwis_device_ioreg.c:180-191` OF match table |
| `google,lwis-slc-device` | Macro-generated exact source consumer | `LWIS/lwis_device.h:36`; `LWIS/lwis_device_slc.c:269-279` OF match table |
| `google,lwis-test-device` | Macro-generated exact source consumer | `LWIS/lwis_device.h:38`; `LWIS/lwis_device_test.c:204-215` OF match table |
| `google,lwis-top-device` | Macro-generated exact source consumer | `LWIS/lwis_device.h:33`; `LWIS/lwis_device_top.c:592-603` OF match table |
| `google,odpm_vbatt_en` | **Legacy/binding-only; no in-kernel consumer demonstrated** | `shusky/dts/zuma-shusky-pmic.dtsi:27-33` defines the child and pinctrl states. The only targeted C/H occurrence is the unused field declaration `SoC/include/soc/google/odpm.h:105`; every-dist-`.ko` string scans found no matching ODPM-vbatt names. `SoC/drivers/mfd/s2mpg14-core.c:459-460` adds static MFD cells and has no `of_platform_populate`, so this arbitrary DT child is not automatically populated. `SoC/drivers/iio/power/odpm.c:662-667` instead finds `odpm` and `channels` by name. External/runtime use remains unproven |
| `google,zuma` | Replaced root/board identity | Absent from every merged base; intentionally replaced by the two uppercase root values above |
| `google,zuma-sysreg-ufs` | Syscon secondary with exact UFS phandle consumer | `sysreg_ufs` has this value plus `syscon`; UFS DTS uses `samsung,sysreg-phandle = <&sysreg_ufs>`, and `SoC/drivers/ufs/ufs-exynos.c:99,1218` performs the syscon regmap lookup. `CONFIG_MFD_SYSCON=y` |
| `gpio-keys` | Exact generic input driver | `AOSP/drivers/input/keyboard/gpio_keys.c:795,1052` OF matches |
| `idt,p9412` | Exact BMS driver | `private/google-modules/bms/p9221_charger.c:8508` OF match; line 7175 is a compatible-API use |
| `maxim,max98357a` | Exact codec driver | `AOSP/sound/soc/codecs/max98357a.c:156` OF match |
| `memlat-devfreq` | Exact custom devfreq driver | `SoC/drivers/devfreq/google/memlat-devfreq.c:386` OF match; WHI variant also exists |
| `memlat-devfreq-root` | Exact custom devfreq root driver | `SoC/drivers/devfreq/google/memlat-devfreq.c:425` OF match; WHI variant also exists |
| `ramoops` | Exact pstore driver | `AOSP/fs/pstore/ram.c:899,907` OF matches |
| `regulator-fixed` | Exact generic regulator driver | `AOSP/drivers/regulator/fixed.c:316` OF match |
| `samsung,exynos-bcm_dbg` | Exact source driver | `SoC/drivers/soc/google/exynos-bcm_dbg.c:4008` OF match |
| `samsung,exynos-csis` | Syscon secondary with MIPI reset consumers | `sysreg_csis_reset` has this value plus `syscon`; ISP DPHY nodes use `samsung,reset-sysreg`. Consumers include `SoC/drivers/phy/samsung/phy-exynos-mipi.c:1001` and `phy-exynos-mipi-dsim.c:338` |
| `samsung,exynos-devfreq-root` | Exact source root driver | `SoC/drivers/devfreq/google/gs-devfreq.c:2780` and devfreq-whi variant `:2589` OF matches; this is the corrected lexer regression proof |
| `samsung,exynos-seclog` | Exact platform driver | `SoC/drivers/soc/google/exynos-seclog.c:348` OF match; distinct from the `exynos,seclog` reserved-memory declaration |
| `samsung,exynos-sysreg` | Syscon secondary with USI consumers | Three `sysreg_peric0`, `sysreg_peric1` and `sysreg_apm` nodes carry this value plus `syscon`. USI users include `SoC/drivers/spi/spi-s3c64xx.c:1586`, `drivers/tty/serial/exynos_tty.c:2649` and `drivers/i2c/busses/i2c-exynos5.c:1176` |
| `samsung,exynos7-wakeup-eint` | Exact interrupt-controller OF match | `SoC/drivers/pinctrl/gs/pinctrl-exynos.c:556-563` selects `exynos7_wkup_irq_chip` |
| `samsung,exynos9-disp_ss` | Compatible-API shared-resource consumer | DECON `private/google-modules/display/samsung/exynos_drm_decon.c:2434` and DSIM `exynos_drm_dsim.c:2019` use `of_find_compatible_node`, then read the `sys` resource; this is not an independent OF-match driver |
| `samsung,gs101-pmu` | Syscon secondary with PMU phandle consumers | `pmu_system_controller` carries this value plus `syscon`. UFS, USB, PCIe, PHY and watchdog nodes use PMU/syscon phandles; examples are `SoC/drivers/pci/controller/dwc/pcie-exynos-rc.c:2290-2296` and `drivers/phy/samsung/phy-exynos-usbdrd.c:2255-2261` |
| `samsung,s2mpg14mfd` | Exact MFD driver | `SoC/drivers/mfd/s2mpg14-core.c:495` OF match |
| `samsung,s2mpg15mfd` | Exact MFD driver | `SoC/drivers/mfd/s2mpg15-core.c:376` OF match |
| `samsung,sysreg-hsi0` | Syscon secondary with proven USI consumers | `sysreg_hsi0` carries this value plus `syscon` and is referenced by multiple `samsung,usi-phandle` users listed for `samsung,exynos-sysreg`. The separate USB `samsung,sysreg-hsi0` property had no established C consumer in the inspected local subset; that property link remains unproven, not the syscon/USI path |
| `shared-dma-pool` | Generic reserved-memory consumer | `AOSP/drivers/of/of_reserved_mem.c:119` plus coherent/contiguous DMA users |
| `simple-bus` | Generic OF bus value | `AOSP/drivers/of/platform.c:24-29` and `AOSP/drivers/bus/simple-pm-bus.c:74-77`; the merged `/odm` node must not be removed merely to silence dtc |
| `ssp-spi,bcm4775` | Exact GPS SPI driver | `private/google-modules/gps/broadcom/bcm47765/bcm_gps_spi.c:1592` OF match |
| `st,stmvl53l1` | Macro-generated exact consumer with explicit vendor load | `SoC/drivers/input/misc/vl53l1/stmvl53l1.h:35` defines `STMVL53L1_DRV_NAME` as `stmvl53l1`; `stmvl53l1_module-i2c.c:627-647` constructs `.compatible = "st," STMVL53L1_DRV_NAME`. `CONFIG_INPUT_STMVL53L1=m`, `stmvl53l1.ko` exists, vendor `modules.dep` has no hard dependencies and vendor `modules.load` explicitly lists it. No generated alias match was found, so automatic alias loading is not claimed |
| `synopsys,dwc3` | Exact generic USB driver | `AOSP/drivers/usb/dwc3/core.c:2569` OF match; the same node also links the XHCI reserved-memory pools |
| `syscon` | Generic shared-node/regmap consumer | `AOSP/drivers/mfd/syscon.c:188-234,283-337` implements compatible checking, phandle lookup and registration; `CONFIG_MFD_SYSCON=y`. It is the secondary value on the seven specific syscon nodes above |
| `usb-c-connector` | Software/fwnode connector node; no separate platform probe expected | The MAX77759 parent links `conn = <&conn>`. `SoC/drivers/usb/typec/tcpm/google/google_tcpci_shim.c:728-733,790` finds the child named `connector` and registers TCPM; `tcpci_max77759.c:3209-3210` uses the phandle for the role switch. Pinned `AOSP/drivers/usb/typec/tcpm/tcpm.c:6344-6366` explicitly says this compatible fwnode is parsed, not populated as a struct device. TCPCI modules exist and are in boot `modules.load` |
| `xhci-dma-pool` | Custom reserved-memory phandle consumer | Three pools are defined in `zuma/dts/zuma-usb.dtsi:12-25` and linked from DWC3 at `:217`. `SoC/drivers/usb/host/xhci-goog-dma.c:276-303` iterates `memory-region`, looks up each reserved region and assigns `xhci_goog_rmem_ops`; no direct compatible literal is expected |

## Open review items and limits

1. **`google,bldr_log` and `google,odpm_vbatt_en` are legacy/binding-only on the current evidence.** No in-kernel consumer is demonstrated: the exact common lacks the old BLDR pstore source, the older `qcom,bldr_log` driver is inapplicable, ODPM's MFD parent uses static cells without OF population, the targeted source search found no consumer, and binary string scans found no matching names. External bootloader/userspace consumers and runtime behavior remain unproven; these are not demonstrated Pixel-port defects. The evidence does not justify deleting the nodes, inventing a driver, changing generated metadata or claiming a functional failure. A later patch requires a demonstrated consumer or runtime/probe failure.
2. **Coresight needs route-level runtime review, not a literal-match patch.** `CONFIG_CORESIGHT` is unset in both verified configs. The vendor alternative has `CONFIG_EXYNOS_CORESIGHT=m`, `CONFIG_EXYNOS_CORESIGHT_ETM=m`, `CONFIG_EXYNOS_CORESIGHT_ETF=y` and `CONFIG_EXYNOS_CORESIGHT_ETR=y`; vendor `exynos-coresight.ko` and `exynos-coresight-etm.ko` occur in generated dependencies, and the ETM/CoreSight modules were previously found in boot `modules.load`. `SoC/drivers/soc/google/debug/exynos-coresight-etm-zuma.c` directly accesses ETF/ETR/TMC registers using its own `device_type = "etf"/"etr"` nodes and offsets. This proves an alternate static hardware-control path, not that the standard `arm,coresight-*` nodes bind or that tracing works. No standard-framework requirement or source defect is inferred solely from the disabled config.
3. **Source matching is not artifact or runtime proof.** Except where a row explicitly records config/dist/load-list evidence, a source candidate still requires artifact inclusion and runtime probe validation. A missing generated alias is also not proof of a missing driver: I²C fallback, AMBA IDs, macro-generated matches, phandles and explicit load lists use different mechanisms.
4. **Selection and runtime remain separate gates.** The 19-entry `dtbo.img` structure, payload hashes and Shiba MP overlay mapping were verified at `a136e46`, but the four analysis bases lack selection metadata and the actual bootloader base/overlay choice remains unproven. These individual merged-base inventories do not prove the selected runtime tree, module loading, driver probing or hardware support. Patch `0007` also has not been rebuilt or remeasured; this classification does not change that status.

No source change is justified by this classification alone.
