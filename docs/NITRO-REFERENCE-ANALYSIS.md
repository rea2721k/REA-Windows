# Nitro Windows research and REA engineering decisions

Research snapshot: 26 December 2026. This is a technical comparison, not an endorsement of every Nitro setting. Forum measurements and author notes are attributed to Cohannan/TNC-TR.

## 1. Version progression observed

| Family/release | Published ISO figures | Reported installed footprint / idle RAM | Observations relevant to REA |
|---|---:|---:|---|
| Windows 10 Nitro V4 | 1.08 GiB | C: 3.47 GB; idle RAM 685 MB | Early aggressive trimmed profile; not directly comparable to the later Windows 11 base. |
| Windows 10 Nitro V5 | 1.44–2.77 GB | C: 3.47 GB; idle RAM 685 MB | Wired/Wi-Fi/Bluetooth drivers are bundled for first-boot connectivity. Its driver pruning evolved after compatibility issues. |
| Windows 11 Nitro V7 | 1.25 GB | C: 2.45 GB; 641 MB RAM; 5.9 s boot / 0.8 s shutdown reported | Windows Update was paused/automatic updates disabled; an LCU was not obtained in its documented test. Printer/feature and shell compatibility required follow-up. Not suitable as REA's servicing baseline. |
| Windows 11 Nitro V8 | Final_24: 3.70 GB; Classic Mini: about 1.35 GB | V8 reports vary by variant | A custom shell was introduced, then a Classic Mini variant restored the standard Windows desktop after users found the custom shell unfamiliar or troublesome. |
| Windows 11 Nitro V10 | Large 2.48 GB; Small 1.27 GB; Classic Mini 1.24 GB | C: 5.29 GB; 963 MB RAM | Wi-Fi/network and printing/Start/right-click fixes are documented. A separate selective app package keeps the minimal ISO independent of bundled apps. |
| Windows 11 Nitro V11 | Small about 1.25 GB | C: 5.28 GB; 934 MB RAM | Driver trimming moved away from a broad keep-list after essential HID, display, CPU, storage, Ethernet, Wi-Fi and RAID drivers were accidentally removed. |
| Windows 11 Nitro V12/V12.2 | V12.2: Small 1.83 GB, Large 3.03 GB, Classic Mini 1.65 GB (earlier revisions differ) | C: 5.28 GB; 934 MB RAM; 54 processes | Three variants separate app bundles and desktop preference. The author reports QEMU TCG / 4 GB VM measurements, one clean-install pass, not a same-environment multi-run benchmark against stock Windows. |

The V12.2 numbers above are taken from the currently visible first-page and update posts; older V12 snapshots show slightly different figures. The exact ISO variant and revision must always accompany a size claim.

## 2. Nitro techniques worth understanding

### 2.1 Image application and WIMBoot

Nitro's documented V12 deployment uses `wimlib-imagex apply --wimboot`. wimlib describes this as extracting WIMBoot pointer files that refer back into the WIM archive, instead of materializing every file. It can reduce the installed file footprint, but the WIM must remain available and file access may be slower.

This is not the same as making the ISO's `install.esd` small. WIMBoot primarily changes the applied Windows volume representation; the source WIM remains a required backing store. It must not be counted as a free reduction of the source archive.

Microsoft's DISM documentation says WIMBoot is for Windows 8.1 images and is not supported in Windows 10 and later. The documented modern alternative is `/Compact` at apply/deployment time. Because REA targets Windows 11, **do not copy Nitro's WIMBoot command into the production builder**. Any WOF-pointer experiment would be a separately isolated proof-of-concept, tested for Setup, servicing, WU, SFC/DISM, recovery and real NVMe performance before adoption.

REA's mandated `install.esd` format remains DISM `/Export-Image /Compress:recovery /CheckIntegrity`. Microsoft documents that recovery compression requires an `.esd` destination and produces a smaller image intended for push-button-reset/recovery use. REA must still measure the actual output rather than assume an arbitrary compression ratio.

### 2.2 Separate operating system from optional applications

Nitro's Small / Classic Mini / Large variants demonstrate a useful release model: the base OS can remain small, while optional apps arrive through a separate selection package. REA already has a separate `rea-installer` workflow; this should be the main place for browsers, office suites, media players, utilities and other reinstallable applications. Do not bake app bundles into the base ISO just to make the first desktop look full.

### 2.3 Driver policy: blacklist, not broad keep-list stripping

Nitro's own history documents a damaging driver keep-list bug: HID, display, processor/system, CD, Ethernet, Wi-Fi and RAID/SAS driver packages were removed, and a test machine failed to reveal the problem because its devices were already installed. The author later moved to a narrow removal list (for example legacy modem/tape/gameport groups), retaining other drivers.

REA's current mandatory profile goes further: **no DriverStore package removal and no device-class denial by default**. Preserve inbox and OEM driver packages. Any future optional driver cleanup must be narrowly allow-listed for removal, not implement a broad list of drivers to retain while deleting the rest.

Nitro also records that a single trim process plus a single VM was used, with `wimlib --threads=4`, after higher concurrency overloaded the host. REA should likewise serialize DISM/WIM servicing and bound tool concurrency; performance benchmarks should run on an otherwise idle host.

### 2.4 Keep the stock Windows shell

Nitro V8 introduced a custom shell; user feedback then led to a Classic Mini variant using the stock Explorer, taskbar, Settings and Control Panel. This reinforces REA's requirement: keep the native Windows shell and improve responsiveness without replacing it with a custom desktop or hiding everyday controls.

### 2.5 First-run scripts need idempotency and ordering

Nitro's V12 notes identify duplicated FirstRun patches and delayed user-profile/name configuration. Its fixes move critical account work earlier and make patching idempotent. REA should apply the same engineering principle: each first-boot task has a unique marker, explicit prerequisite/order, bounded retries and a verified completion record; rerunning FirstRun must not append duplicate policies, scheduled tasks or registry settings.

### 2.6 Networking and optional service tweaks

Nitro includes wired, Wi-Fi and Bluetooth driver payloads for first boot. Its changelog also lists service start-mode changes, `SvcHostSplitThreshold`, `NetworkThrottlingIndex`, shell delays and other settings. Those settings are not latency proof. REA must not apply them as a batch: test each setting against the 7800X3D/RTX 3080 baseline using identical workloads and revert changes that do not improve statistically repeatable results.

## 3. Methods REA must not copy

- **Do not disable VBS/HVCI, Secure Boot or TPM support.** Nitro V12's notes describe Hyper-V/VBS/HVCI/Credential Guard being turned off to avoid VMware conflicts. That explicitly conflicts with the REA mandatory-component contract.
- **Do not disable or pause Windows Update.** Nitro V7's documented test paused updates and did not obtain an LCU. REA must preserve update search and cumulative-update installation.
- **Do not remove broad driver families or use an unverified driver keep-list.** Nitro's documented regressions show why the resulting system must be tested on real hardware.
- **Do not replace Explorer/Settings with a custom shell.** REA's acceptance target is a familiar, complete Windows desktop.
- **Do not treat low idle RAM, process count, ISO size or VM boot time as input-latency evidence.** Nitro's own V12 measurement notes identify QEMU TCG, a 4 GB VM, one run and no same-environment three-run comparison with stock Windows.

## 4. REA decisions

| Area | REA decision |
|---|---|
| Windows base | Windows 11 26H2 Pro x64, one selected image, source edition/hash recorded. |
| Core archive | One-image `install.esd` via DISM `/Compress:recovery`; validate with `/CheckIntegrity`. |
| WIMBoot | Not used in production; unsupported on Windows 10+ per Microsoft documentation. |
| Compact deployment | Not forced by default; evaluate only as an installed-volume footprint option, not an ISO-size claim. |
| Apps | Keep the ISO app-light; install optional applications through REA Installer. |
| Drivers | Keep the DriverStore intact in the mandatory profile. |
| Security | Keep Defender payload, default real-time protection ON, VBS/HVCI capability, Secure Boot, TPM and Code Integrity. |
| Update servicing | Keep CBS, servicing stack, LCU and Windows Update functional; no `/ResetBase`. |
| Desktop | Stock Explorer, taskbar, Start, Settings and Control Panel. |
| Size | Hard publication cap 3 GiB. Measure each allowed cleanup group with real `oscdimg` ISO outputs. If oversized, report the gap; do not remove mandatory components. |
| Latency | No Nitro tweak is accepted without repeatable physical-hardware measurement (WPR/ETW DPC/ISR, PresentMon/CapFrameX frametimes, and direct input-latency measurement where available). |

## 5. Measurement caveats and source links

1. [TNC-TR — Nitro V12/V12.2 release and changelog](https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v12-165-303gb-iso-c-528gb-934mb-ram/): ISO variants, WIMBoot, FirstRun, QEMU TCG limitations, driver and compatibility updates.
2. [TNC-TR — Nitro V7](https://www.tnctr.com/topic/1263670-w11-25h2-nitro-v7-125gb-iso-c-245gb59sn-a%C3%A7-08sn-kpt641mb-ram/): Windows Update pause/LCU notes, printing, selective packages and feature compatibility.
3. [TNC-TR — Nitro V8](https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v8139gb-isoc-377gb595sn-a%C3%A7-067sn-kpt907mb-ram/): custom shell versus Classic Mini/stock Windows shell feedback.
4. [TNC-TR — Nitro V10](https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v10-248gb-iso-c-529gb-963mb-ram-wi-fi-hazir/): large/small/classic variants, network/printing fixes and selective packages.
5. [TNC-TR — Nitro V11](https://www.tnctr.com/topic/1263778-w11-25h2-nitro-v11-125gb-iso-c-528gb-934mb-ram/): driver keep-list failure history and later blacklist policy.
6. [TNC-TR — Windows 10 Nitro V4/V5](https://www.tnctr.com/topic/1263796-w10-22h2-nitro-v4-108gb-iso-c-347gb-685mb-ram/): early trim figures and network driver packaging. [V5 topic](https://www.tnctr.com/topic/1263796-w10-22h2-nitro-v5-144-277gb-iso-c-347gb-685mb-ram/).
7. [Microsoft Learn — DISM image management](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/dism-image-management-command-line-options-s14?view=windows-11): recovery compression, WIMBoot support boundary and Compact deployment option.
8. [Microsoft Learn — Compact OS](https://learn.microsoft.com/en-us/windows-hardware/manufacture/desktop/compact-os?view=windows-11): documented `/Apply-Image /Compact` workflow and query.
9. [wimlib man page — apply --wimboot](https://manpages.debian.org/testing/wimtools/wimlib-imagex-apply.1.en.html): pointer-file semantics, backing-WIM requirement and possible access-speed cost.

The forum's RAM/process figures are author's reports, not independent benchmarks. V12 explicitly states its clean-install values were measured in QEMU TCG with 4 GB RAM in a single run and that a matched three-run stock-Windows comparison had not been performed. No Nitro release data found in this review establishes superior physical input latency on an AMD 7800X3D / RTX 3080 system.
