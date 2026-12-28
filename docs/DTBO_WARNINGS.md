# Shiba DTBO warning triage

Reviewed on 2026-12-26 against the verified Kleaf Shiba MP DTBO merge and the pinned public sources. This is a static DT/driver review, not proof of bootloader selection, runtime probing or hardware behavior.

## Measured baseline

At `aaf257f`, the external PC report covered all four bases and preserved every input hash. Each base had:

| Origin | Total | Categories |
| --- | ---: | --- |
| Pre-existing base | 741 | 329 `unique_unit_address`, 407 `unit_address_vs_reg`, one `avoid_unnecessary_addr_size`, two `graph_child_address`, one `interrupt_provider`, one dependent `interrupt_map` |
| Overlay-added | 190 | 134 `unique_unit_address`, 47 `unit_address_vs_reg`, four `avoid_unnecessary_addr_size`, three `simple_bus_reg`, two `interrupts_property` |
| Removed by overlay | 0 | None |

The compatible-aware base-00 index contains 38 `unit_address_vs_reg` groups and 113 `unique_unit_address` groups, plus the five non-address records. Its printed section is 157 lines including the heading. The full report remains in the ignored PC inventory at `workdir/ubports-android16/kleaf-inventory/dtbo/warning-triage-00.txt`.

`unique_unit_address` compares sibling `@unit` suffixes; it does not establish that two `reg` ranges conflict. Likewise, a logical node name without `@address` is often a dtc schema deviation rather than a driver failure. No warning in this document is suppressed, and no generated DTS/DTBO or binary artifact is edited.

## Classification

- **Vendor/schema form:** pinned source or binding evidence supports leaving the DT form unchanged. This is not a blanket claim that runtime behavior is correct.
- **Open hardware/binding question:** evidence is insufficient for a source edit; it needs hardware, binding or runtime confirmation.
- **Source defect:** a consumer/provider mismatch is demonstrated. Only the two overlay interrupt specifiers currently meet this threshold; patch `0007` implements their fix, but no post-fix rebuild or inventory has run.

## Overlay-added warnings

Source review covers LWIS, ODPM, GPIO keys, GSA, SPI `controller-data`, ODM `simple-bus`, Bluetooth, Goodix fingerprint, display, AOC clocks, CS40L26 and `fps_touch_handler`.

- DSIM's legacy panel path rejects child `reg` and selects panels through `channel`/`label`; adding `reg` could change that path.
- AOC iterates `sys`/`pll` children and reads custom properties including `comp` or `dai_id`, `src`, `id`, `srcid`, `in_mul` and `out_mul`.
- CS40L26 registers an MFD child matched by `of_compatible = "cs40l26-codec"`; the codec probe uses its parent's driver data.
- `fps_touch_handler` is a compatible-matched platform driver with no DT `reg` resource lookup.
- The LWIS I2C nodes use `node-name`, `i2c-bus` and `i2c-addr`, consistent with the vendor LWIS guide and driver. Their duplicate `@0` suffixes do not demonstrate register conflicts.

**Disposition:** apart from the two interrupt-cell mismatches, no additional overlay-merge defect or source edit is demonstrated. The other added records are vendor/schema forms to document, not warnings to hide.

Patch `0007-shusky-fix-interrupt-specifiers.patch` changes the MAX77729 parent interrupts to three cells required by `gpa8`, and the Goodix fingerprint interrupt to three cells required by `gpa7`. It preserves the MAX77729 node's own two-cell provider declaration, `fp-gpio-irq` and separate GPIO properties. The verified dist and the 931-warning baseline predate this patch; a separate rebuild must establish the new count and artifact validity.

## Pre-existing base-warning families

Every group in the compatible-aware index maps to one of the following families.

| Family | Evidence and disposition |
| --- | --- |
| ISP/GSE/LWIS `event-info`, `interrupt-group`, `test-event-info`, `lme-event-info`, LWIS DPM/SLC/top/test nodes, and their pairwise duplicate-`@0` groups | These are phandle-referenced software descriptions, not `reg` devices. `lwis_dt.c:536-607` resolves interrupt groups and `lwis_dt.c:663-780` reads custom IRQ-register properties. **Vendor/schema form.** |
| `memlat_devfreq` and DSULAT children | Memlat children have distinct custom `cpu`/devfreq properties and no `reg`; `memlat-devfreq.c:166-219` parses them and the root populates children at `405-439`. DSULAT similarly parses custom properties at `dsulat-devfreq.c:108-157` and populates children at `331-365`. **Vendor/schema form; do not invent `reg`.** |
| ACME `domain@0/1/2` and I2C-ACPM bus nodes | `exynos-acme.c:1397-1426` assigns domain IDs in DT order and uses custom sibling/calibration/frequency properties, not `reg`. `i2c-acpm.c:47-113` registers an adapter without a memory-resource lookup. **Vendor/schema form.** |
| Fixed regulators, including `fixedregulator@0`, `cs35l41_dummy_regulator@0`, disabled display regulators, and regulator/software-node pairs | `fixed.c:175-299` reads regulator/GPIO/clock properties and never looks up a memory resource. `fixed-regulator.yaml:96-115` lists only `compatible` and `regulator-name` in its own `required` array, and its example has no `@address`. **Vendor/schema form.** |
| MIPI PHY `dphy_m4s4_dsim0@19460000` | `phy-exynos-mipi-dsim.c:295-385` treats a memory resource as optional; the stored `regs` member is not used by the init/power operations at `115-275`. The DSIM parent separately describes the PHY ranges. **Vendor/schema form; adding a duplicate `reg` is not justified.** |
| EHLD, ETM and Coresight debug nodes | EHLD uses `cs_base`, `sgi_base`, `gic_rd_base` and `dbg-offset` (`exynos-ehld.c:923-1018`). ETM uses `cs_base` plus child `offset` (`exynos-coresight-etm-zuma.c:1453-1525`), and Coresight uses custom debug/CTI/PMU/SGI bases (`exynos-coresight.c:515-612`). **Vendor/schema form, including the EHLD address-cell warning.** |
| BTS logical children | The 85 children have real `reg` resources but logical names. `exynos-bts.c:1912-1976` calls `of_address_to_resource` and also uses child names. **Vendor/schema form; `reg` is required and names must not be changed merely for dtc.** |
| MFC parent/core and `iommu`, `ssmt`, `sysreg` children | `zuma-mfc.dtsi:211-284` gives the core and three named children real resources without `@` suffixes. `mfc_core.c:340-424` requires the core resource and looks up those children by name for `of_iomap`; `mfc.c:1169-1170` populates them. **Vendor/schema form; renaming the named children could break probe.** |
| TMU duplicate addresses | The nine available identical-`reg` candidates are intentional shared TOP `0x100a0000` and SUB `0x100b0000` frames. DTS gives BIG/MID/LITTLE and G3D/ISP/TPU/AUR distinct IDs and names; `gs_tmu_v3.c:140-175` assigns sensor masks and `2011-2052` reads the ID/name while mapping the shared resource. **Vendor/shared-hardware form, not demonstrated corruption.** |
| USI I2C/SPI/UART duplicate suffixes | `zuma-usi.dtsi` describes alternative functions for shared USI hardware; common nodes are disabled and board files enable selected functions. No available identical-`reg` candidate was reported. **Alternative-function/vendor form; duplicate suffixes alone are not conflicts.** |
| AOC versus DVFS manager at `0x17000000` | AOC has a real 32 MiB `blk_aoc` resource, obtained at `aoc.c:2547-2549` and mapped at `2605`. DVFS has a zero-sized `reg`; `exynos-dm.c:1030-1105` parses domains/custom properties and contains no resource mapping. The exact-match candidate check did not flag this pair because sizes differ. **No overlapping driver mapping demonstrated; retain as a vendor binding review item, not a warning-driven edit.** |
| Reserved-memory children without `@address` | This covers ten no-compatible children, four `exynos,modem_if`, one `exynos,ect_rmem` and one `exynos,seclog`. `reserved-memory.yaml:19-28` permits `reg` or `size` and recommends `@address` for static allocations. **Schema naming deviation, not a demonstrated runtime conflict; do not rename nodes blindly because labels/name lookups may exist.** |
| Root logical-name MMIO users | Boot metrics, adv-tracer, ACPM/ACPM-IPC, GSA, PM/PMU, CAL-IF, BLDR log and related root nodes use real `reg` or custom base properties without `@address`. Examples: `pixel-boot-metrics.c:212-219`, `exynos-adv-tracer.c:531-538`, `acpm_ipc.c:1070-1083`, `gsa_mbox.c:227-232`, `exynos-pm.c:435-461`, `exynos-pmu-if.c:389-390`, and `cal-if.c:616-617` consume resources by index/name. **Schema naming forms; no warning-only rename is justified. This does not replace the separate compatible-to-consumer inventory.** |
| USB `dwc3` child | `/usb@11210000/dwc3` is a logical child name with a real resource; the warning is `reg-without-unit`, not a parent address mismatch. **Vendor/schema form.** |
| Coresight `in-ports/port@0` graph warnings | The two warnings concern conventional graph child naming and unnecessary address cells, not a missing memory resource. **Schema form; no DT change is justified without a graph binding/consumer reason.** |
| PCIe `pcie_0` provider/map warnings | Both board ports set `use-msi = "true"` (`zuma-board-pcie.dtsi:10-42`). The active controller reads that property at `pcie-exynos-rc.c:2122-2135`, initializes MSI at `3912-3950`, and enables legacy INTx only when MSI is false at `2531-2537`. Thus the missing map makes INTx unavailable but no INTx use is demonstrated under the current configuration. **No source defect demonstrated for the selected MSI configuration; endpoint fallback and runtime interrupts remain unvalidated. Do not copy `pcie_1`'s map blindly.** |

## Open questions and limits

1. `/eeprom@0` and `/ois@0` both use `/hsi2c@10880000` address `0x24` but have distinct LWIS `node-name` values. The LWIS I2C driver can reuse an existing client at the same address. This remains an **open hardware/binding question**, separate from the five LWIS `reg` warnings; patch `0006` only documents the observation.
2. The full 208-value input-compatible to pinned-driver inventory remains a separate gate. Warning triage does not prove that every retained compatible has a correct consumer, nor does it validate the two intentional compatible replacements.
3. Static source matching does not prove compilation after patch `0007`, KMI/ABI compatibility, module loading, correct bootloader base/overlay selection, runtime probing or hardware support.
4. No additional base-warning source patch is justified by the inspected evidence. This is not a blanket acceptance of all 741 warnings as runtime-correct; it records why the reviewed dtc forms should not be cosmetically changed and identifies the evidence still required outside warning suppression.
