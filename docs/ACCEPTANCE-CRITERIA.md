# REA acceptance criteria

## Image integrity
- Source ISO SHA-256 and selected source image metadata are recorded.
- ISO extraction uses a source-hash-specific directory. Existing unmarked folders, filesystem roots and source/destination-overlapping paths are preserved/rejected safely.
- Every build uses an isolated unique working directory; it never reuses or deletes prior work folders and checks available free space before DISM servicing.
- Build report inventories original source-media bytes/files, source install/boot image sizes, SxS and langpack sizes, largest 100 source files and top-level source directory sizes.
- Exactly one Windows image exists in the final ESD.
- The selected image matches the PC's licensed edition (reference build host: Professional / Windows 11 Pro) and x64 architecture.
- The final image targets 26H2: native 26300 media, or eligible 24H2 media with KB5121794 applied through DISM and registered in the offline CBS package inventory.
- ISO boots in UEFI mode and Windows Setup completes.
- EFI/MSR/Windows partition layout boots without WinRE when the no-Recovery layout is used.
- Build report includes source install image and language metadata, primary-language pruning status, exact removed CAB paths/count/bytes, unclassified CAB count preserved, remaining `sources\\langpacks` count/bytes, `lang.ini` regeneration state, final ESD, boot.wim before/after/saved bytes, exact NetFx3 CAB bytes omitted, unrelated and remaining SxS payload, WinRE bytes removed, AppX hard-link optimization result, largest 100 Setup files, top-level directory totals, 2.75 GB objective and 2.5–3.0 GB accepted size range, staged-media/ISO sizes and SHA-256. The UDF 1.02 ISO is mastered with oscdimg duplicate-file optimization (`-o` with `-u2`, without the incompatible `-oi` flag), written to a unique temporary file and published only after successful mastering; the report records the staged-versus-final container delta.
- If boot.wim is reduced, its final image contains exactly one Windows Setup WinPE index, is marked bootable, and matches the source Setup image name, architecture and version.
- If ISO mastering fails after staging completes, the finalizer can reuse only a workspace whose REA ownership marker and build manifest both match the source ISO SHA-256; it does not rerun DISM or delete staged media, uses UDF-compatible `-o` + `-u2`, and publishes from a temporary ISO.
- Only files matching the known NetFx3 on-demand CAB pattern are omitted from sources\\sxs; unrelated payload files are preserved. The .NET Framework 3.5 optional feature remains in Windows and can be installed later through Windows Update.

## Image optimization
- MAX LEAN offline cleanup removes curated consumer Appx packages, selected installed optional capabilities (including optional speech/OCR/handwriting/text-to-speech companions), and legacy features.
- The two standalone machine-level OneDrive setup bootstrapper files (`Windows\\System32\\OneDriveSetup.exe` and `Windows\\SysWOW64\\OneDriveSetup.exe`) are removed when present; the report records before-state, removed paths, SHA-256 values and logical byte lengths. No CloudFiles, user data, migration metadata or WinSxS servicing data is removed by this step.
- Edge browser and WebView2 payloads are inventoried separately before/after cleanup, and Edge-related CBS/Appx package identities are reported. Edge is not claimed to be removed offline unless a supported and validated servicing method is established; the current fallback is the installer-owned specialize/first-boot uninstall, guarded by a separate WebView2 presence check. WebView2 must remain.
- East Asian font FODs and the four known CJK Setup/EFI boot fonts are removed when present; Latin/Turkish fonts remain and all removals are reported.
- Third-party OEM driver packages for modem, image/WIA, infrared, floppy and biometric classes are removed only when non-inbox and non-boot-critical. Inbox and boot-critical drivers are preserved and reported.
- Biometric sign-in, Notification Center, WIA/infrared/floppy services and the Optional Features/Windows Features UI are disabled or hidden; Defender, Windows Update, Store, WinGet, WebView2, networking, audio, USB and storage are retained.
- Microsoft Store, App Installer/WinGet, Defender, Firewall, SmartScreen, Windows Update, WebView2, core frameworks, printing, media playback, .NET Framework 3.5, Hyper-V/VBS and system pagefile remain.
- WinRE is omitted by design; EFI and MSR boot partitions remain.
- The selected primary language's `Language.Basic` capability is retained; `Language.Basic` is removed only for explicitly identified non-primary locales. Font FODs are preserved. If no single image language can be identified, no `Language.Basic` pruning occurs.
- Language FOD removal respects dependencies: Speech/Handwriting/OCR/Text-to-Speech dependents are removed before secondary `Language.Basic` packages.
- DISM `/StartComponentCleanup /ResetBase` is used by default. The report confirms whether ResetBase was applied.
- CompactOS is enabled during first boot. Full LZX compression is not applied to Windows core files by default.
- Windows Pro uses Required diagnostic data, optional diagnostic logs are disabled, dump collection is limited to mini/triage dumps, CEIP scheduled tasks are disabled when present, and the diagnostic service is not disabled.
- UAC/LUA remains enabled while administrator consent prompts are suppressed.

## Must work
- Microsoft Store opens, signs in, searches, installs, updates, and launches WhatsApp/Instagram.
- App Installer / WinGet source update and package install work.
- Defender real-time protection, Firewall, SmartScreen, and Windows Update remain enabled.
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
- Record source ISO size, source install image size, final install.esd size, boot.wim size, other setup-file bytes, staged media size and final ISO size.
- Record C: used after updates and drivers but before third-party apps.
- Record C: used after CompactOS.
- Keep a clean baseline before/after each optimization.

The project is not accepted based solely on low process count, one RAM screenshot, or a single-edition ISO. The optimized image must build, install, update and preserve required gaming/security components.
