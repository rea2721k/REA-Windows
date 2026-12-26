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
3. **Lean image using an explicit removal allow-list.** Remove only consumer apps, OneDrive, the Edge browser (never WebView2), East Asian fonts, non-primary unused languages, and WinRE. Preserve Windows Update, Store/AppX, security, firmware support, drivers and platform services.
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

## Mandatory components — hard build gates

A build is rejected if any of these are absent or disabled in the offline image:

- Windows Update component store, servicing stack (SSU), cumulative update (LCU) servicing and Windows Update services.
- Microsoft Store, Store Purchase App, AppX deployment infrastructure and Microsoft App Installer/WinGet.
- VBS and Memory Integrity (HVCI) support, Secure Boot / UEFI boot support, TPM/TBS support, WMI and Code Integrity.
- WebView2 runtime, networking, Wi-Fi, audio and Bluetooth services and platform files.
- Defender payload remains installed. Its separate `EnableDefender` option defaults to `true`; opting out only requests that real-time monitoring be turned off, and does not remove the Defender payload.

The image build does not force-enable VBS, HVCI or Secure Boot. It preserves the platform support; actual firmware/runtime state is verified after installation.

## Allowed removal groups

Only these six groups may remove payloads:

1. **Consumer apps:** curated provisioned consumer Appx packages.
2. **OneDrive:** OneDrive provisioned packages and the standalone setup bootstrapper.
3. **Edge browser:** the browser Application payload only, after independently confirming and retaining the WebView2 runtime.
4. **East Asian fonts:** East Asian font Features on Demand and setup/EFI boot fonts.
5. **Unused languages:** language companion FODs and Setup language CABs only for cultures other than the selected image's primary language.
6. **WinRE:** the local Windows Recovery Environment image.

No optional Windows features, drivers, biometrics, WIA, modem, infrared, floppy, Notification Center, Optional Features UI, System Restore or .NET 3.5 source files are removed by this profile. The component store, installed SSU/LCU packages and update rollback data are not cleaned or reset. `ResetBase` is prohibited.

The Edge browser remover uses the exact reparse-point tag to distinguish WOF-compressed `msedgewebview2.exe` files from junctions and symbolic links. It can recognize a WOF-backed runtime executable without following a reparse directory. Unknown reparse points are never traversed. If WebView2 cannot be positively confirmed, Edge removal is skipped and the actual retained size is reported.

## MAX LEAN image servicing

The build process:

1. Starts from original Microsoft Windows 11 x64 media.
2. Selects one image matching the build PC's installed Windows edition.
3. Accepts native 26H2 media or eligible 24H2 x64 media (build 26100.9546 or later). Eligible 24H2 media receives Microsoft's KB5121794 enablement package through offline DISM; the build verifies that CBS registers the package before continuing.
4. Exports only the selected image to a working WIM.
5. Applies only the six explicitly allowed removal groups, one at a time. After each group, exports the working image to a temporary ESD with DISM `/Compress:recovery` and records the compressed ESD byte delta plus any Setup-file byte delta.
6. Preserves the component store, SSU/LCU packages and update rollback data. No `StartComponentCleanup` or `ResetBase` command is run.
7. Runs the offline mandatory-component validator. Missing Store/AppX, SSU/LCU, WebView2, security, WMI, network, audio or Bluetooth components make the build fail.
8. Exports one final recovery-compressed ESD and creates a UEFI-bootable ISO containing one Windows image.
8. Rebuilds `boot.wim` from the actual Windows Setup WinPE index into a single-index, maximum-compressed, bootable image. The stock image is replaced only when the rebuilt image validates and is smaller.
9. Preserves the local .NET Framework 3.5 source CABs so the optional feature can be installed without a separate source media download.
10. Adds the REA Installer payload through Windows Setup's $OEM$ mechanism.

### ISO size report

Every build reads one fixed profile from `config/rea.json`, rejects ISO/report filename collisions before servicing, and measures the six removal groups independently. The final ISO is published only if its byte size is at most 3 GiB; otherwise the temporary ISO is deleted, no final marker is written, and a failure report records the measured gap. The BuildReport contains:
- Source ISO and source install image byte sizes
- Final install.esd bytes
- boot.wim bytes before and after single-index Setup export, plus saved bytes
- Whether the local .NET Framework 3.5 CAB source was omitted and its byte size
- Remaining Setup-file bytes, the largest 100 files, top-level directory totals, remaining SxS payload and WinRE bytes removed
- Total staged-media bytes
- Final ISO bytes and SHA-256
- Selected edition, base image version, enablement-package name/hash, mandatory-component validation, each removal group's recovery-compressed ESD contribution, and removed component lists

This is deliberate: a single ISO-size number does not explain whether the remaining size is the Windows image, Windows PE/Setup, or required installation files.

### Installed C: footprint

CompactOS remains at the Windows default. It does not reduce ISO size; REA does not force filesystem compression without target-hardware A/B measurements.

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
| scripts/Optimize-REA-Image.ps1 | Six-group offline removal allow-list; component store and protected platform payloads are not cleaned |
| scripts/Set-REAOfflineServices.ps1 | Safely loads the offline SYSTEM hive and disables selected legacy service startup types in each boot-selectable control set |
| scripts/Remove-REAEdgeBrowserPayload.ps1 | Removes only isolated Edge browser Application payloads after a WOF-aware WebView2 runtime check; never follows junctions or symlinks |
| tests/Test-OfflineServiceDisable.ps1 | Windows runner regression test for offline SYSTEM hive service changes |
| scripts/Optimize-REA-BootImage.ps1 | Validates and compacts boot.wim to one bootable Windows Setup image |
| scripts/Build-REA.ps1 | DISM image servicing, ESD export, Setup payload and ISO creation |
| scripts/Test-REAOfflineRequirements.ps1 | Offline hard-gate validation of SSU/LCU, Store/AppX, WebView2, VBS/HVCI, Secure Boot/TPM, WMI, network/Wi-Fi, audio and Bluetooth |
| scripts/Get-REAReparseInfo.ps1 | Safe WOF, symlink and mount-point reparse-tag classification |
| scripts/Finalize-REA-ISO.ps1 | Completes ISO mastering only when the candidate is at or below 3 GiB; applies the same hard gate to report recovery |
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


Engineering references: [Acceptance criteria](docs/ACCEPTANCE-CRITERIA.md) · [Validation status](docs/TEST-STATUS.md) · [Nitro reference analysis](docs/NITRO-REFERENCE-ANALYSIS.md) · [Low-latency engineering plan](docs/LOW-LATENCY-ENGINEERING-PLAN.md)
