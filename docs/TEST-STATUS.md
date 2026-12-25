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
- Removal of East Asian font FODs and Setup/EFI CJK boot fonts; safe third-party legacy OEM driver filtering; offline Start=4 for biometric/WIA/IR/floppy services in all boot-selectable control sets; Windows Hello for Business and biometric policies disabled for the current and default user; modem/IR/floppy/biometric device-class installation restrictions applied; Notification Center and Optional Features UI hidden.
- DISM StartComponentCleanup / ResetBase by default.
- Recovery-compressed one-image install.esd.
- A Setup boot-image optimizer that exports the actual Windows Setup WinPE index to a single-index, maximum-compressed, bootable boot.wim and replaces the stock image only when the validated candidate is smaller.
- Selective omission of recognized local NetFx3 CABs even when unrelated payloads share sources\\sxs; unrelated files are preserved and counted.
- A build report with source install image/language metadata, primary-language pruning status, every removed non-primary CAB path/count/bytes, unclassified CAB count preserved, remaining `sources\\langpacks` count/bytes and `lang.ini` regeneration state, final ESD, boot.wim before/after/saved bytes, NetFx3 source bytes omitted, unrelated/remaining SxS payload, actual WinRE bytes removed, AppX deduplication status, largest 100 Setup files, top-level directory sizes, target-size gap, final ISO size and SHA-256.
- Offline OneDrive cleanup is config-gated and removes only `Windows\\System32\\OneDriveSetup.exe` and `Windows\\SysWOW64\\OneDriveSetup.exe` when present. It records each path, pre-cleanup SHA-256 and logical byte count, the removed-file list and total logical bytes; CloudFiles, user data, migration metadata and WinSxS servicing data are not touched. If normal deletion is denied by the offline file ACL, `Remove-REAOfflineBootstrapper.ps1` takes ownership, resets the ACL and grants temporary Administrators full control on that exact allow-listed file only; parent directories and broad system ACLs are not changed. The removal record exposes whether this recovery path was needed.
- WinSxS and SystemApps now include per-immediate-child-folder inventory (top 100 by logical bytes, file counts, and traversal completeness/errors) in addition to total directory size; this is diagnostic-only and makes no component-removal decision.
- Optional cleanup is best-effort per item: Appx, capabilities, eligible non-inbox/non-boot-critical OEM drivers, optional features, OneDrive setup files and legacy service policies record individual failures and continue. ResetBase retries without ResetBase on failure; if ordinary component cleanup also fails, the existing component store is retained and the build proceeds to image-save/ESD integrity checks.
- Offline Edge browser removal is limited to the standalone Edge Application directories and requires separate WebView2 payload before removal. The helper traverses without following reparse points, unlinks junction/symlink entries without touching their destinations, and applies ownership/Administrators rights only to exact allow-listed normal file/directory nodes when ACLs deny deletion. A file/directory that disappears during enumeration or size measurement is skipped and recorded as a volatile path; access-denied and other unexpected I/O errors remain visible. If a separate `msedgewebview2.exe` cannot be confirmed in the expected WebView2 Application paths, the helper returns `SkippedWebView2NotConfirmed`, leaves Edge untouched and continues the build. When Edge is removed, the helper verifies WebView2 retention; unlinked link paths, skipped volatile paths and the best-effort status/reason are reported. EdgeUpdate/EdgeCore/WebView2/WinSxS/SystemApps/Setup metadata are outside the deletion scope.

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

- `scripts/Test-Source.ps1` validates config JSON, required build contracts, best-effort Edge skip behavior, optional-cleanup failure accounting, DISM ResetBase fallback wiring, BuildReport/finalizer fields and PowerShell syntax.
- GitHub Actions **run #279 passed all four jobs**: source/PowerShell validation; Windows offline SYSTEM-hive service test; Windows Edge payload test; and Windows OneDrive ACL-recovery test. The Edge fixture verifies x86/x64 browser removal, EdgeUpdate/WebView2 preservation, junction unlinking without deleting an external target, volatile-entry handling and non-fatal behavior when WebView2 cannot be confirmed. The OneDrive fixture verifies exact-file ACL recovery and rejects out-of-allow-list deletion. The service fixture verifies disabled startup values in a copied SYSTEM hive.
- The current cleanup policy treats individual Appx, capability, optional-feature, eligible third-party driver, OneDrive setup and optional legacy-service changes as best-effort: failed operations are recorded and later cleanup stages continue. A failed ResetBase attempt retries ordinary component cleanup; if both component cleanup modes fail, the existing component store is retained and image validation continues. This behavior is statically checked by source contracts, but has not yet been exercised against the user's full native Windows image.
- CI jobs run against source and isolated Windows fixtures; they do not mount the user's source ISO, run a full DISM servicing session, produce an ISO, or validate installation on the reference PC.
- The most recent native BuildReport predates the current offline OneDrive and Edge cleanup. It records a 5,675,622,400-byte ISO (5.286 GiB), SHA-256 `9F5A1200ED2C8BDEFA2D635050D4B890CCBDEB3A7BF38B2F19F2C1E99E39D2C2`, with `install.esd` 4,765,867,796 bytes, `boot.wim` 724,729,171 bytes and other Setup files 185,330,407 bytes. It is a pre-change baseline, remains outside the 2.5–3.0 GiB accepted range, and does not establish the size of the current candidate. No new native BuildReport exists yet.
- The current session does not have the user's source ISO/build workspace or physical PC attached, so no new native DISM build, oscdimg ISO, installation, Store/Update test or physical gaming performance result is claimed.

## Not yet produced or measured

- A fresh bootable ISO built with the current offline Edge browser and OneDrive bootstrapper removal, including transient-entry handling for Edge/WebView2 inventory scans, offline Hello/WIA/IR/floppy service changes and expanded component inventory. The existing 5,675,622,400-byte ISO is a pre-change baseline, not output from the current branch head. The Windows CI Edge test uses synthetic directories; only a native build report from the supplied Windows ISO can establish actual ESD/ISO savings.
- The most recent report records one NetFx3 CAB omitted (71,321,276 bytes) and 882,347,409 WinRE bytes removed. The current target is 2.75 GiB with a 2.5–3.0 GiB accepted band; the measured ISO remains outside this range.
- Actual boot.wim reduction and NetFx3 payload savings on the creator's ISO.
- Final ISO size and ESD/boot.wim/remaining Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's physical hardware.

The previous 5.79 GB ISO was built before the new East Asian-font, biometric, and legacy-device cleanup profile. Do not treat it as the new REA candidate output. The 2.75 GB value is the current objective inside an accepted 2.5–3.0 GB band; neither the target nor the range is claimed as achieved until a fresh native build measures it. The next valid build must produce its matching `<ISO adı>.BuildReport.json` and SHA-256; only those measurements establish achievable size and the remaining safe reduction headroom.
