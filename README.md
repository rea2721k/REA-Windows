# REA Windows

**REA MAX LEAN** is a personal, hardware-focused Windows 11 deployment project for the maintainer's own gaming PC.

The current size objective is **2.75 GB with a 2.5–3.0 GB accepted range**, subject to a fresh native build measurement. The goal is to produce a **single-edition Windows installation image** with a smaller setup footprint, a leaner installed system, minimal unnecessary background activity, and consistent high-refresh-rate gaming performance—without removing the security, servicing, Store, driver, or framework components needed for a dependable daily-use PC.

REA is not marketed as a universal Windows distribution. Its primary reference system is the creator's own hardware below.

## Creator's reference system

| Component | Hardware |
|---|---|
| CPU | AMD Ryzen 7 7800X3D |
| GPU | NVIDIA GeForce RTX 3080 |
| Motherboard | MSI MAG B650 GAMING PLUS WIFI |
| Memory | 32 GB DDR5-6000 (2 × 16 GB) |
| Storage | NVMe SSD |
| Display | 400 Hz monitor |
| Connection | DisplayPort |

Driver choices, firmware notes, and performance priorities are designed around this system first. Other hardware configurations require their own driver and performance validation.

## Project priorities

1. **Latency and frametime consistency.** Reduce unnecessary background activity. Judge performance by median and tail frametime, 1%/0.1% lows, DPC/ISR activity, and input latency—not by process count alone.
2. **Low idle resource use.** Avoid bundling applications, scheduled tasks, consumer services, and startup items that are not needed for the Windows platform or selected apps.
3. **Lean installed footprint without breaking recovery.** Remove curated consumer apps and unused optional capabilities while preserving WinRE, System Restore, rollback data, .NET 3.5 installation sources, gaming components, and core Windows utilities.
4. **Small single-edition media.** Export exactly one licensed Windows edition into the installation ESD and report the sizes of all major ISO components.
5. **Security and servicing.** Retain Defender, Firewall, SmartScreen, Windows Update, Store, App Installer/WinGet, WebView2, common frameworks, networking, storage, audio, USB, drivers, and the system pagefile.
6. **Simple setup.** Create C:\rea-installer with the application catalog, driver center, logs, tools, and system audit.

No specific ISO size, C: usage, idle RAM value, FPS gain, or latency reduction is claimed as achieved until the image is built and measured on the creator's physical PC.

## What REA keeps

- Microsoft Defender and real-time protection
- Windows Firewall and SmartScreen
- Windows Update and the servicing stack
- Microsoft Store, App Installer, WinGet, Store deployment and licensing services
- WebView2 Runtime and required Windows application frameworks
- Core networking, Plug and Play, USB, audio, NVMe/storage, and driver infrastructure
- Printing and media playback
- .NET Framework 3.5 and modern .NET/Store frameworks
- Hyper-V/VBS platform components and the system-managed pagefile

The goal is to remove unnecessary consumer software and unused optional payloads, not to disable the platform's security and update foundation.

## What REA removes or minimizes

- OneDrive client and synchronization integration (both `Microsoft.OneDrive` and `Microsoft.OneDriveSync` provisioned package identities)
- Copilot, Widgets and consumer content surfaces
- Curated consumer Appx packages such as Clipchamp, consumer news/weather, Solitaire, Sticky Notes, Teams consumer components, and Dev Home
- Unused optional capabilities such as Quick Assist, Steps Recorder, Math Recognizer, XPS Viewer, Work Folders Client, OpenSSH Client, East Asian font FODs and Windows Hello Face
- Legacy optional features such as SMB1, Telnet, TFTP, PowerShell 2, Steps Recorder, XPS Viewer, and Work Folders
- Superseded component-store payloads through DISM StartComponentCleanup without ResetBase by default; update rollback data remains available
- Advertising ID, tailored consumer suggestions and feedback notifications disabled; Windows Pro stays at Required diagnostic data, with optional diagnostic logs disabled, dump collection limited to mini/triage dumps, and optional CEIP tasks disabled
- Hibernation file; System Restore remains available
- East Asian Setup/EFI boot fonts, third-party non-inbox/non-boot-critical modem, WIA/image, infrared, floppy and biometric OEM drivers; inbox and boot-critical drivers are preserved
- Biometric authentication, Notification Center, WIA/infrared/floppy services and the Windows Features/Optional Features UI (the underlying servicing stack remains available)

The Xbox identity provider, Xbox overlays, GamingApp and gaming services are retained for Game Bar/Game Pass compatibility. Calculator, Notepad, Photos, Camera, Paint, Snipping Tool and Sound Recorder are retained as core utilities. Store, App Installer, WebView2, .NET 3.5 source files and core frameworks are explicitly retained.

The offline optimizer removes only the standalone Edge browser Application directories after confirming a separate WebView2 payload exists. It traverses those exact directories without following junctions or symbolic links: a reparse-point entry is unlinked by itself and its destination is never traversed or deleted. If a file or directory disappears between enumeration and attribute/size lookup, that volatile entry is skipped and recorded rather than aborting cleanup; access-denied and other unexpected I/O errors are recorded as a best-effort skip. If an ordinary node denies deletion, ownership and Administrators rights are repaired on that exact allow-listed node only, without recursive ACL changes or parent-tree changes. When the separate WebView2 executable is confirmed, the helper verifies that Edge directories are absent after cleanup and that WebView2 remains. When WebView2 cannot be confirmed in the standalone Application paths, best-effort cleanup records `SkippedWebView2NotConfirmed`, leaves Edge browser payloads untouched and continues the build; EdgeUpdate, EdgeCore, WebView2, WinSxS, SystemApps, Setup and migration metadata are not directly deleted. The report records removed browser paths, logical bytes, unlinked reparse-point paths and volatile paths skipped during inventory. The optimizer also removes the standalone machine-level OneDrive setup bootstrapper files from System32/SysWOW64 when present and reports their SHA-256 and logical byte lengths; CloudFiles, user data and WinSxS servicing metadata are not removed. Windows Hello for Business provisioning and biometric sign-in are disabled by policy; WbioSrvc, WIA, infrared and floppy services are set to disabled in every boot-selectable offline SYSTEM control set. Device Installation Restrictions block new and retroactive modem/IR/floppy/biometric setup-class installs while preserving inbox drivers and the broad Image/camera class. The Optional Features UI is hidden while DISM servicing remains available. Individual optional Appx, capability, legacy OEM driver, OneDrive bootstrapper, legacy service-policy, WinRE and feature removals are best-effort: a failed item is recorded in the build report and the next item proceeds. A failed ResetBase attempt retries ordinary component cleanup; if both component-cleanup modes fail, the existing component store is retained and the image still proceeds to DISM save/export integrity checks. Source-image mounting/saving, ESD validation, image identity checks and ISO mastering remain hard integrity gates.

UAC/LUA remains enabled with standard administrator consent prompts and standard-user credential prompts. WinRE, System Restore and Windows Update rollback data are preserved. Defender is not disabled. Windows Pro's diagnostic-data policy cannot be set to a true off state; REA uses the Required level and limits optional logs/dumps without disabling the diagnostic service.

## MAX LEAN image servicing

The build process:

1. Starts from original Microsoft Windows 11 x64 media.
2. Selects one image matching the build PC's installed Windows edition.
3. Accepts native 26H2 media or eligible 24H2 x64 media (build 26100.9546 or later). Eligible 24H2 media receives Microsoft's KB5121794 enablement package through offline DISM; the build verifies that CBS registers the package before continuing.
4. Exports only the selected image to a working WIM.
5. Runs the dedicated offline optimizer to remove the curated Appx, capability, and feature lists; omit WinRE; and clean the component store.
6. Uses DISM StartComponentCleanup / ResetBase by default. Existing superseded updates become non-uninstallable; future cumulative updates remain supported. The one-click MAX LEAN profile uses a single ResetBase policy; there are no extra build switches for alternate cleanup modes.
7. Exports one recovery-compressed ESD and creates a UEFI-bootable ISO containing one Windows image.
8. Rebuilds `boot.wim` from the actual Windows Setup WinPE index into a single-index, maximum-compressed, bootable image. The stock image is replaced only when the rebuilt image validates and is smaller.
9. Omits only recognized local .NET Framework 3.5 CABs from sources\\sxs, preserving unrelated payloads and keeping the optional NetFx3 Windows feature available from Windows Update.
10. Adds the REA Installer payload through Windows Setup's $OEM$ mechanism.

### ISO size report

Every build reads one fixed profile from `config/rea.json`, rejects ISO/report filename collisions before image servicing, refuses to overwrite existing outputs, and writes one `<ISO adı>.BuildReport.json` with:
- Source ISO and source install image byte sizes
- Final install.esd bytes
- boot.wim bytes before and after single-index Setup export, plus saved bytes
- Whether the local .NET Framework 3.5 CAB source was omitted and its byte size
- Remaining Setup-file bytes, the largest 100 files, top-level directory totals, remaining SxS payload and WinRE bytes removed
- Total staged-media bytes
- Final ISO bytes and SHA-256
- Selected edition, base image version, enablement-package name/hash, ResetBase state, and removed component lists

This is deliberate: a single ISO-size number does not explain whether the remaining size is the Windows image, Windows PE/Setup, or required installation files.

### Installed C: footprint

CompactOS is left at the Windows default in the 0.5.0 gaming profile. It reduces installed system-file usage but does not reduce the ISO file size; REA does not force filesystem compression without target-hardware A/B measurements.

## REA Installer

Windows Setup creates C:\rea-installer with Apps, Drivers\Incoming, Tools, Config, Logs, and Backups folders. A desktop and Start Menu shortcut opens REA Installer.

### Application Center

The catalog includes Google Chrome, FACEIT Client/Anti-Cheat, Steam, Discord, OBS Studio, Stremio, EA app, Spotify, SteelSeries GG, WhatsApp and Instagram through Microsoft Store search, Visual C++ runtimes, WebView2 Runtime, DirectX legacy runtime, PresentMon, and optional Windows Performance Analyzer.

Apps are installed on demand rather than embedded in the Windows image. This avoids putting unused applications and their background processes into the base installation.

### Driver Center

The driver workflow provides official vendor support sources for AMD chipset, NVIDIA GeForce RTX 3080, MSI LAN/Wi-Fi/Bluetooth/audio, plus optional signed INF staging through Windows PnPUtil. BIOS updates remain separate and manual through MSI M-FLASH; REA never automatically flashes firmware.

### Diagnostics

- System Audit: hardware, physical memory, process/thread counts, C: usage, security state, Store/WebView2, WinRE and CompactOS
- Windows Performance Recorder ETW capture
- PresentMon frame-time capture
- Optional Windows Performance Analyzer (WPA)
- CompactOS and opt-in LZX controls

## Repository map

| Path | Purpose |
|---|---|
| scripts/Start-Build-REA.cmd | One-click ISO build launcher |
| scripts/Start-Build-REA.ps1 | Build wizard and edition selection |
| scripts/Install-REA-BuildHost.ps1 | Microsoft ADK Deployment Tools setup |
| scripts/Prepare-REA-SourceMedia.ps1 | SHA-256-verified 7-Zip installer and ISO extraction without Mount-DiskImage |
| scripts/Prepare-BuildHost.ps1 | Build-host, source ISO, and disk-space preflight |
| scripts/Get-REAImageMetadata.ps1 | Direct DISM metadata reader and 24H2/26H2 base classifier |
| scripts/Install-REA-26H2Enablement.ps1 | Microsoft KB5121794 offline enablement package integration |
| scripts/Optimize-REA-Image.ps1 | Offline Appx, capability, legacy-feature and component-store cleanup |
| scripts/Set-REAOfflineServices.ps1 | Safely loads the offline SYSTEM hive and disables selected legacy service startup types in each boot-selectable control set |
| scripts/Remove-REAEdgeBrowserPayload.ps1 | Removes only isolated Edge browser Application payloads, safely unlinks junctions without following destinations, repairs ACLs only on exact allow-listed nodes, verifies WebView2 and records byte savings |
| tests/Test-OfflineServiceDisable.ps1 | Windows runner regression test for offline SYSTEM hive service changes |
| scripts/Optimize-REA-BootImage.ps1 | Validates and compacts boot.wim to one bootable Windows Setup image |
| scripts/Build-REA.ps1 | DISM image servicing, ESD export, Setup payload and ISO creation |
| scripts/Finalize-REA-ISO.ps1 | Completes ISO mastering from an existing SHA-256-matched staged build without repeating DISM |
| scripts/Apply-PostInstall.ps1 | First-boot REA policies |
| scripts/Start-REA-Installer.ps1 | Application, driver, audit and latency UI |
| scripts/Install-Apps.ps1 | Application installation actions |
| scripts/Install-Drivers.ps1 | Hardware detection and driver staging |
| tests/Test-OfflineServiceDisable.ps1 | Windows CI regression test for offline SYSTEM hive service startup changes |
| tests/Test-EdgeOfflineRemoval.ps1 | Windows CI regression test for Edge deletion boundaries, junction unlinking without destination deletion, and WebView2 retention |
| scripts/Test-REA.ps1 | System Audit report |
| scripts/Capture-Latency.ps1 | Windows Performance Recorder capture |
| scripts/Compact-REA.ps1 | CompactOS and optional LZX controls |
| tools/Prepare-REA-Disk.cmd | Guided UEFI/GPT layout without a Recovery partition |
| config/ | Hardware, app, driver and REA policy configuration |
| docs/ | Build instructions, policy, acceptance criteria and status |

## Build requirements

- Windows 11 x64 build host
- Original Microsoft Windows 11 x64 ISO: native 26H2 or eligible 24H2 build 26100.9546+
- Windows ADK Deployment Tools including oscdimg.exe
- Administrator PowerShell
- At least 45 GB free before ISO extraction and 30 GB free after extraction
- A valid license for the selected Windows edition

The launcher installs Microsoft ADK Deployment Tools if needed. The source-media helper installs 7-Zip only when needed and verifies its pinned SHA-256 before use.

- Microsoft Windows 11 download: https://www.microsoft.com/software-download/windows11
- Microsoft ADK installation guide: https://learn.microsoft.com/windows-hardware/get-started/adk-install/
- Microsoft DISM component cleanup guidance: https://learn.microsoft.com/windows-hardware/manufacture/desktop/clean-up-the-winsxs-folder

## Build

Run scripts/Start-Build-REA.cmd as Administrator. The wizard detects the current edition from the registry, uses Desktop\Windows.iso automatically when present, extracts it without the Windows virtual-disk provider, verifies the image indexes, and starts MAX LEAN servicing.

If a build finishes DISM servicing but stops during ISO mastering, the staged media remains in `REA-Build`. Run `scripts/Finalize-REA-ISO.ps1` as Administrator with the same `Windows.iso` and a new output filename to complete mastering without repeating the lengthy image servicing. The finalizer verifies the source SHA-256 and staging ownership marker; any non-persisted build facts are disclosed in the report.

ResetBase is enabled by default in the single MAX LEAN profile. Existing superseded updates cannot be uninstalled afterwards, while future cumulative updates remain supported.

## Important installation notes

- WinRE and the Recovery partition are intentionally omitted. Keep a bootable Windows installation USB available for repair/reinstallation.
- The no-Recovery disk preparation tool is destructive and requires an exact typed confirmation. Verify the selected disk model and capacity before wiping.
- EFI and MSR partitions remain for normal UEFI/GPT boot.
- Eligible 24H2 x64 media is converted to 26H2 through Microsoft's KB5121794 enablement package; native 26H2 media is used directly.
- Keep the original Microsoft ISO separate from the generated REA ISO.

## Project status

**Current phase: pre-build source development.**

The 0.4.2-prebuild candidate adds collision-safe per-ISO reports, source-hash-scoped extraction with ownership checks, isolated workspaces, source-media inventory, selective NetFx3 payload removal, curated consumer Appx/capability/feature cleanup, East Asian boot-font removal, dependency-ordered language FOD cleanup, non-inbox/non-boot-critical legacy driver filtering, offline OneDrive setup cleanup, guarded offline Edge browser payload removal with WebView2 preservation, offline Hello/WIA/IR/floppy service changes, Windows Hello/biometric and device-class policies, WinSxS/SystemApps top-folder inventories, DISM AppX hard-link optimization, guarded Setup language CAB pruning, WinRE/ResetBase cleanup, the 2.75 GiB target objective and 2.5–3.0 GiB accepted range, UDF-compatible ISO mastering and atomic output publication. GitHub CI now validates the source/contracts and an isolated Windows SYSTEM-hive service test. A new native ISO using the current branch has not yet been built; installed C: usage, Store/Update, anti-cheat, driver, DPC/ISR, FPS, frametime and input-latency measurements remain to be run on the creator's physical PC.

REA is not a finished release until the image builds, installs, updates and passes docs/ACCEPTANCE-CRITERIA.md.

## License and attribution

REA is a personal Windows deployment/configuration project. Microsoft Windows, Microsoft ADK, third-party applications, and hardware drivers remain the property of their respective owners and subject to their own licenses. Unless a separate license is added to this repository, REA source is all rights reserved.
