# REA acceptance criteria

## Image integrity
- Source ISO SHA-256 and selected source image metadata are recorded.
- ISO extraction uses a source-hash-specific directory. Existing unmarked folders, filesystem roots and source/destination-overlapping paths are preserved/rejected safely.
- Every build uses an isolated unique working directory; it never reuses or deletes prior work folders and checks available free space before DISM servicing.
- Build report inventories original source-media bytes/files, source install/boot image sizes, SxS and langpack sizes, largest 100 source files and top-level source directory sizes.
- Exactly one Windows 11 Pro x64 image exists in the final ESD.
- `install.esd` is exported by DISM `/Export-Image /Compress:recovery /CheckIntegrity`; the final image identity, edition, architecture and 26H2 servicing state are revalidated.
- The selected image matches the PC's licensed edition (reference build host: Professional / Windows 11 Pro) and x64 architecture.
- The final image targets 26H2: native 26300 media, or eligible 24H2 media with KB5121794 applied through DISM and registered in the offline CBS package inventory.
- ISO boots in UEFI mode and Windows Setup completes.
- EFI/MSR/Windows partition layout boots without WinRE when the no-Recovery layout is used.
- Build report includes source install image and language metadata, primary-language pruning status, exact removed CAB paths/count/bytes, unclassified CAB count preserved, remaining `sources\\langpacks` count/bytes, `lang.ini` regeneration state, final recovery-compressed ESD, boot.wim before/after/saved bytes, NetFx3 source payload preserved by default, WinRE bytes removed, AppX hard-link optimization result, largest 100 Setup files, top-level directory totals, 3 GB hard maximum, per-group actual ISO measurements, staged-media/ISO sizes and SHA-256. The UDF 1.02 ISO is mastered with oscdimg duplicate-file optimization (`-o` with `-u2`, without the incompatible `-oi` flag), written to a unique temporary file and published only after passing all gates.
- If boot.wim is reduced, its final image contains exactly one Windows Setup WinPE index, is marked bootable, and matches the source Setup image name, architecture and version.
- If ISO mastering fails after staging completes, the finalizer can reuse only a workspace whose REA ownership marker and build manifest both match the source ISO SHA-256; it does not rerun DISM or delete staged media, uses UDF-compatible `-o` + `-u2`, and publishes from a temporary ISO.
- NetFx3 local source payload remains included by default so .NET Framework 3.5 can be installed offline. The .NET Framework feature and servicing payload are mandatory unless a separate, explicit policy is approved.

## Mandatory components — hard-fail gates
- Offline build must retain and verify Windows Update servicing stack and an installed cumulative update (`Package_for_ServicingStack` and `Package_for_RollupFix`) plus Windows Update service binaries.
- Microsoft Store, StorePurchaseApp, AppX deployment services and Microsoft Desktop App Installer/WinGet must remain provisioned and installed.
- Code Integrity, Secure Kernel, TPM support, VBS/HVCI support, Secure Boot UEFI boot files and WMI must remain present. Post-install validation must query `Win32_DeviceGuard`, `Get-Tpm` and `Confirm-SecureBootUEFI` on the real PC.
- WebView2 capability and the actual `msedgewebview2.exe` runtime must be confirmed. WOF reparse files are treated as files; symlinks, mount points and unknown reparse tags are never traversed.
- Network/TCP-IP, Wi-Fi, audio and Bluetooth binaries and services must remain present and not be disabled. Post-install validation checks PnP devices on the real PC.
- A failed mandatory check is a build hard failure and prevents ESD export/ISO publication. It may never be converted into a best-effort warning.

## Image optimization
- The only permitted offline removal groups are ConsumerApps, OneDrive, EdgeBrowser, EastAsianFonts, UnusedLanguages and WinRE. No other optional capabilities, Windows features, drivers, hardware classes or services may be removed or disabled by this profile. Every group must have one isolated, actual ISO-size measurement record, including zero-byte outcomes.
- The two standalone machine-level OneDrive setup bootstrapper files (`Windows\System32\OneDriveSetup.exe` and `Windows\SysWOW64\OneDriveSetup.exe`) are removed when present; the report records before-state, removed paths, SHA-256 values and logical byte lengths. No CloudFiles, user data, migration metadata or WinSxS servicing data is removed by this step. First boot records the actual OneDrive uninstall exit code and verifies whether the client executable remains.
- Offline Edge cleanup removes only the exact `Program Files (x86)\Microsoft\Edge\Application` and `Program Files\Microsoft\Edge\Application` browser payload directories when present. It requires a separate WebView2 payload before removal, refuses reparse-point targets, then verifies from the post-cleanup inventory that Edge Application paths are absent and all previously present WebView2 paths remain. EdgeUpdate, EdgeCore, WebView2, WinSxS, SystemApps, Setup and migration metadata are not directly deleted. The BuildReport records paths, file counts, logical bytes removed, removal status/reason and WebView2 preservation.
- East Asian font FODs and the four known CJK Setup/EFI boot fonts are removed when present; Latin/Turkish fonts remain and all removals are reported.
- The mandatory cleanup profile does not remove driver packages or deny device-installation classes. Inbox/OEM drivers, imaging devices, modems, infrared, floppy, biometric and other hardware classes remain available; no driver white-list stripping is permitted.
- Windows Hello/biometrics, WIA, infrared, floppy and modem services/classes are not disabled by the mandatory profile. Any later hardware-specific removal must be a separately approved optional profile with compatibility tests.
- Microsoft Store, App Installer/WinGet, Defender, Firewall, SmartScreen, Windows Update, WebView2, core frameworks, printing, media playback, .NET Framework 3.5, Hyper-V/VBS and system pagefile remain.
- WinRE may be removed as an explicitly measured optional group; EFI and MSR boot partitions remain. The report must record the actual ISO bytes recovered and clearly state that local WinRE recovery is unavailable.
- The selected primary language's `Language.Basic` capability is retained; `Language.Basic` is removed only for explicitly identified non-primary locales. Font FODs are preserved. If no single image language can be identified, no `Language.Basic` pruning occurs.
- Language FOD removal respects dependencies: Speech/Handwriting/OCR/Text-to-Speech dependents are removed before secondary `Language.Basic` packages.
- `/ResetBase` and `/StartComponentCleanup` are prohibited in this profile. Preserve the complete component store, servicing stack, cumulative-update payload, package metadata and update rollback data; do not run component-store cleanup to chase ISO size.
- CompactOS remains at the Windows default; do not force CompactOS or full LZX compression in the gaming profile without measured benefit.
- Windows Pro uses Required diagnostic data, optional diagnostic logs are disabled, dump collection is limited to mini/triage dumps, CEIP scheduled tasks are disabled when present, and the diagnostic service is not disabled.
- UAC/LUA and standard administrator/user elevation prompts remain enabled.

## Must work
- Microsoft Store opens, signs in, searches, installs, updates, and launches apps.
- Windows Update Agent successfully searches and installs available cumulative updates; the installed-system validator can run `-InstallAvailableUpdates` and records result codes.
- App Installer / WinGet source update and package install work.
- Defender payload remains installed; Defender real-time protection defaults to ON. The optional user choice may disable real-time monitoring only; it may not remove Defender. Firewall, SmartScreen and Windows Update remain enabled.
- WebView2 runtime and Store frameworks remain available.
- Windows activation and cumulative updates work.
- AMD chipset, NVIDIA RTX 3080, MSI LAN/Wi-Fi/Bluetooth/audio, USB, NVMe and 400 Hz DisplayPort are detected.
- REA Installer opens and its application, driver and diagnostics actions work.

## Performance measurements
- Idle measurement after first update pass and 5-minute stabilization.
- Report physical memory in use, available memory, process count, thread count and C: usage.
- Capture WPR traces for DPC/ISR and CPU scheduling.
- Capture PresentMon results in the same game scene/settings for baseline and REA.
- Run at least five repetitions; compare median, p95/p99 frame time and 1%/0.1% lows.
- Do not apply unmeasured HPET, timer-resolution, CPU-affinity, IRQ-affinity, core-parking, network-stack or service-disabling tweaks.
- No WHEA errors, unexpected reboots, Store breakage, Defender failure or Windows Update failure.

## Disk/ISO measurements
- Hard publication limit: 3 GB (3,000,000,000 bytes). The size objective is not allowed to override mandatory component protection. If the candidate exceeds 3 GB, do not publish the ISO; write a failure report with candidate size, gap, preserved mandatory components and removal-group measurements.
- Record source ISO size, source install image size, final `install.esd` size, boot.wim size, other Setup-file bytes, staged-media size and final ISO size.
- Every permitted cleanup group (ConsumerApps, OneDrive, EdgeBrowser, EastAsianFonts, UnusedLanguages, WinRE) must have an isolated measurement. Use consecutive single-index DISM `/Compress:recovery` ESD checkpoints and actual matching `oscdimg` UDF 1.02 ISO outputs; report ESD delta and actual ISO delta in bytes. For Setup payload groups, restore only that group's removed source files temporarily, master a measurement ISO, record its actual size delta, then remove the restored files before final mastering.
- Do not infer reclaimed ISO bytes from logical file lengths or sum overlapping group deltas as a final total; hardlinks, UDF deduplication and container metadata can change the result.
- If the 3 GB threshold is not met, report the gap. Never remove mandatory Windows components to force the target.
- Record C: used after updates and drivers but before third-party apps.
- Record C: used after CompactOS.
- Keep a clean baseline before/after each optimization.

The project is not accepted based solely on low process count, one RAM screenshot, or a single-edition ISO. The optimized image must build, install, update and preserve required gaming/security components.
