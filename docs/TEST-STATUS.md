# REA validation status

## Current candidate milestone: 0.4.2-prebuild (PR #2)

The 0.4.2 candidate branch contains:
- Edition-matched single-image Windows 11 Pro selection for the reference build host.
- Native 26H2 support and eligible 24H2-to-26H2 enablement through Microsoft's KB5121794, with post-DISM offline CBS package-state verification.
- 7-Zip source ISO extraction without Mount-DiskImage, using a source-hash-specific directory and a validated `.rea-source.json` ownership marker; unmarked folders are preserved.
- A unique `REA-Build-*` working directory per run, path-overlap guards, a 30 GB free-space preflight and a source-media baseline inventory before any cleanup.
- Direct DISM metadata checks for every image index, working WIM and final ESD.
- One offline Appx/capability/legacy-feature cleanup path, including reinstallable Photos/Calculator/Notepad/Snipping Tool/Paint apps, optional language companions, non-primary `Language.Basic` FODs when locale is explicit and only after Speech/Handwriting/OCR/Text-to-Speech dependents, PowerShell ISE and OneSync when present, plus DISM AppX hard-link deduplication with success/exit-code reporting. Primary-language Basic with Latin/Turkish fonts retained and East Asian Jpan/Kore/Hans/Hant font FODs removed.
- WinRE removal and no-Recovery disk layout by default.
- Removal of East Asian font FODs and Setup/EFI CJK boot fonts; safe third-party legacy OEM driver filtering; biometric, Notification Center, WIA, infrared and floppy service restrictions; Optional Features UI hidden.
- DISM StartComponentCleanup / ResetBase by default.
- Recovery-compressed one-image install.esd.
- A Setup boot-image optimizer that exports the actual Windows Setup WinPE index to a single-index, maximum-compressed, bootable boot.wim and replaces the stock image only when the validated candidate is smaller.
- Selective omission of recognized local NetFx3 CABs even when unrelated payloads share sources\\sxs; unrelated files are preserved and counted.
- A build report with source install image/language metadata, primary-language pruning status, every removed non-primary CAB path/count/bytes, unclassified CAB count preserved, remaining `sources\\langpacks` count/bytes and `lang.ini` regeneration state, final ESD, boot.wim before/after/saved bytes, NetFx3 source bytes omitted, unrelated/remaining SxS payload, actual WinRE bytes removed, AppX deduplication status, largest 100 Setup files, top-level directory sizes, target-size gap, final ISO size and SHA-256.
- Offline OneDrive cleanup is config-gated and removes only `Windows\\System32\\OneDriveSetup.exe` and `Windows\\SysWOW64\\OneDriveSetup.exe` when present. It records each path, pre-cleanup SHA-256 and logical byte count, the removed-file list and total logical bytes; CloudFiles, user data, migration metadata and WinSxS servicing data are not touched.
- WinSxS and SystemApps now include per-immediate-child-folder inventory (top 100 by logical bytes, file counts, and traversal completeness/errors) in addition to total directory size; this is diagnostic-only and makes no component-removal decision.
- Edge browser, WebView2 and Edge-related CBS/Appx package identities are inventoried separately. This branch does not claim offline Edge removal: no matching Edge CBS/Appx identity was present in the previous report, and no validated offline DISM removal route has been established. The specialize/first-boot attempt now captures the setup process exit code and before/after presence of both browser and WebView2 in `C:\rea-installer\\Logs\\edge-uninstall-status.json`; WebView2 remains a hard preservation check.

- A single config-driven one-click build profile; the builder refuses to overwrite an existing ISO.
- First-boot minimum edition-aware diagnostics, optional log/dump limits, CEIP task suppression, UAC prompt suppression with LUA retained, CompactOS, Store/Defender/Firewall/SmartScreen/Update retention, REA Installer, driver workflow and diagnostics.

## Reference hardware

Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / NVIDIA RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.

## Important trade-offs

- Windows 11 Pro cannot set diagnostic data to fully off through the documented policy; REA uses Required diagnostic data, limits optional logs/dumps, and disables only optional CEIP scheduled tasks. The core diagnostic service is retained.
- UAC/LUA remains enabled but administrator elevation consent prompts are suppressed; administrator applications can elevate without the usual consent dialog.
- ResetBase makes already-superseded updates non-uninstallable; future cumulative updates remain supported.
- WinRE and the Recovery partition are omitted by design.
- Optional speech/OCR/handwriting/text-to-speech companion capabilities are removed when installed and may need to be restored from Windows Update for those functions.
- The local NetFx3 CAB source is omitted from the ISO; the optional feature remains installable from Windows Update.
- CompactOS reduces installed C: usage after first boot; it does not promise an FPS or latency gain.
- No HPET, timer-resolution, CPU/IRQ-affinity, core-parking, interrupt-moderation or arbitrary service-disable tweaks are applied without measurements.

## Validation state

- scripts/Test-Source.ps1 checks config JSON, required file paths, exactly one offline optimizer call, exactly one boot.wim optimizer call, one build-report block, early ISO/report collision guards, boot.wim verification contract, optional NetFx3 source handling, telemetry settings and PowerShell syntax.
- GitHub Actions runs #147–#156, #171, #172, #177 and #182 passed. Run #182 validates the current head after adding one-pass WinSxS/SystemApps top-folder inventories: JSON checks, offline OneDrive cleanup contracts, Edge/WebView2 before-and-after audit fields, directory-inventory completeness reporting, all source contracts and PowerShell 7 parsing for every project script passed. Run #170 identified a missing `RemovedOneDriveSetup` property in the optimizer result; it was fixed before #171. These Ubuntu runs remain source/contract validation only; they do not execute Windows DISM, Setup or ISO image-building operations.
- The most recent native build report (created from the completed ISO using `Finalize-REA-ISO.ps1 -UseExistingIso`) records a 5,675,622,400-byte ISO (5.286 GiB), SHA-256 `9F5A1200ED2C8BDEFA2D635050D4B890CCBDEB3A7BF38B2F19F2C1E99E39D2C2`. It reports `install.esd` 4,765,867,796 bytes, `boot.wim` 724,729,171 bytes and other Setup files 185,330,407 bytes. The 2.75 GiB target gap remains 2,722,832,384 bytes; the ISO is outside the 2.5–3.0 GB accepted range. In that pre-change image, the Edge browser payload was 1,248,782,224 logical bytes, WebView2 1,234,391,433 bytes, and `Windows\\System32\\OneDriveSetup.exe` 89,771,848 bytes. Those payloads were unchanged by that build. The latest code now removes the standalone OneDrive setup executable offline and reports its hash/bytes, but has not yet been run through native DISM; Edge remains first-boot-only until a supported offline route is validated.
- This authoring environment cannot run Windows PowerShell, DISM, Windows Setup or oscdimg. No Windows build, install, Store/Update or performance result is claimed here.

## Not yet produced or measured

- A fresh bootable ISO built with the newly committed offline OneDrive setup cleanup and expanded Edge/WebView2 package inventory. The existing 5,675,622,400-byte ISO predates these code changes; it is a baseline, not output from the current head.
- The most recent report records one NetFx3 CAB omitted (71,321,276 bytes) and 882,347,409 WinRE bytes removed. The current target is 2.75 GiB with a 2.5–3.0 GiB accepted band; the measured ISO remains outside this range.
- Actual boot.wim reduction and NetFx3 payload savings on the creator's ISO.
- Final ISO size and ESD/boot.wim/remaining Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's physical hardware.

The previous 5.79 GB ISO was built before the new East Asian-font, biometric, and legacy-device cleanup profile. Do not treat it as the new REA candidate output. The 2.75 GB value is the current objective inside an accepted 2.5–3.0 GB band; neither the target nor the range is claimed as achieved until a fresh native build measures it. The next valid build must produce its matching `<ISO adı>.BuildReport.json` and SHA-256; only those measurements establish achievable size and the remaining safe reduction headroom.
