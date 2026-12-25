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
- GitHub Actions runs #147–#149 passed on the updated REA target profile. Validation includes the 2.75 GB objective/2.5–3.0 GB acceptance band, East Asian font and Hello Face capability rules, non-inbox/non-boot-critical legacy driver filtering, UDF-compatible ISO mastering, staged-media finalization, temporary-file publication, and PowerShell 7 parsing. The latest run #149 passed against the current branch head. These Ubuntu jobs do not execute Windows DISM, Setup or ISO image-building operations.
- A native Windows build was attempted on the reference PC. DISM optimization and boot.wim compaction completed; boot.wim decreased by 14,376,758 bytes (739,105,929 to 724,729,171 bytes). ISO mastering stopped because the original Oscdimg arguments combined `-u2` and `-oi`, which that tool rejects. The builder has been corrected to use the compatible `-o` duplicate-file optimization with `-u2`, and it now publishes the final ISO only after a temporary ISO is successfully created. A corrected native rerun is still required. The `Finalize-REA-ISO.ps1` continuation helper was added so the completed staging workspace can be reused instead of repeating DISM; its source-hash and manifest checks are covered by CI. A second native finalization attempt completed ISO mastering and wrote a 5,793,789,952-byte optimized temporary image, then exposed a 32-bit `Math.Max` overflow while calculating the report target gap (4,537,512,018 bytes). All byte-count `Math.Max` calls now explicitly use Int64; the latest source-contract run passed.
- This authoring environment cannot run Windows PowerShell, DISM, Windows Setup or oscdimg. No Windows build, install, Store/Update or performance result is claimed here.

## Not yet produced or measured

- A bootable ISO built from the 0.4.2 MAX LEAN candidate.
- The previous finalized report records a 5,793,789,952-byte ISO. `install.esd` alone is 4,872,519,970 bytes (84.1% of the ISO). That measurement comes from the previous source-only removal profile, before the new East Asian-font, Hello Face, notification/UI and legacy-device cleanup. The new target is 2.75 GB with a 2.5–3.0 GB accepted band; a fresh build will determine whether it is achievable. The uploaded report's `NetFx3SetupPayloadFilesOmitted=0` is a count bug: 3 original SxS files and 2 remaining means one CAB was removed; the 71,321,276-byte saving is correctly reported.
- Actual boot.wim reduction and NetFx3 payload savings on the creator's ISO.
- Final ISO size and ESD/boot.wim/remaining Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's physical hardware.

The previous 5.79 GB ISO was built before the new East Asian-font, biometric, and legacy-device cleanup profile. Do not treat it as the new REA candidate output. The 2.75 GB value is the current objective inside an accepted 2.5–3.0 GB band; neither the target nor the range is claimed as achieved until a fresh native build measures it. The next valid build must produce its matching `<ISO adı>.BuildReport.json` and SHA-256; only those measurements establish achievable size and the remaining safe reduction headroom.
