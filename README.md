# REA Windows

**REA MAX LEAN** is a personal, hardware-focused Windows 11 build project created for the maintainer's own gaming PC.

The goal is simple: **make Windows as lean as reasonably possible without stripping away the components that keep it secure, compatible, updateable, and dependable.** REA is being designed around low idle resource use, a small installed footprint, high-refresh-rate gaming, consistent frame times, and low input latency.

> REA is not intended to be a universal, one-size-fits-all Windows distribution. Its primary hardware reference is the creator's own system, documented below.

---

## The creator's system

This is the physical PC that guides REA's driver choices, firmware notes, and performance priorities.

| Component | Creator's hardware |
|---|---|
| CPU | AMD Ryzen 7 7800X3D |
| GPU | NVIDIA GeForce RTX 3080 |
| Motherboard | MSI MAG B650 GAMING PLUS WIFI |
| Memory | 32 GB DDR5-6000 (2 × 16 GB) |
| Storage | NVMe SSD |
| Display | 400 Hz monitor |
| Display connection | DisplayPort |

The build is tuned and documented for this configuration first. Other systems may work, but hardware detection, driver selection, firmware settings, and performance results must be validated separately.

## Project goals

REA prioritizes the following, in this order:

1. **Low latency and consistent gaming performance** — minimize avoidable background activity and evaluate changes by frame-time consistency, 1%/0.1% lows, DPC/ISR activity, and input latency, not by process count alone.
2. **Low idle resource use** — reduce unnecessary startup applications, scheduled tasks, consumer services, and provisioned apps.
3. **Small installation footprint** — remove curated consumer Appx packages, unused optional capabilities and legacy features, omit WinRE, service the component store with ResetBase by default, and enable CompactOS after installation.
4. **A compact, single-edition installation image** — select one Windows edition from the source media and export only that image into the REA ISO.
5. **Usable Windows security and servicing** — keep Microsoft Defender, Firewall, SmartScreen, Windows Update, Microsoft Store, App Installer, WebView2, required frameworks, and the pagefile.
6. **Simple post-install setup** — provide one local place to install applications, drivers, runtimes, and diagnostic tools.

All size and performance figures are **engineering targets until measured on the creator's physical PC**. No particular ISO size, C: usage, idle RAM value, FPS uplift, or latency reduction is claimed as achieved yet.

## What REA keeps

The following components are intentionally retained because they support security, compatibility, application installation, or ongoing maintenance:

- Microsoft Defender and real-time protection
- Windows Firewall
- Microsoft SmartScreen
- Windows Update and the servicing stack
- Microsoft Store, App Installer, WinGet, and Store deployment/licensing services
- WebView2 Runtime and required Windows application frameworks
- Core networking, Plug and Play, USB, audio, storage, and driver infrastructure
- System-managed pagefile

The goal is to remove unnecessary software around Windows, not to disable the security and servicing foundation.

## What REA removes or minimizes

The current image policy targets:

- Windows Recovery Environment (WinRE) and the Recovery partition
- OneDrive client and sync integration
- Copilot and Widgets / consumer content surfaces
- Unneeded provisioned consumer applications (while retaining Store, App Installer and core frameworks)
- Unused optional Windows capabilities and legacy features (SMB1, Telnet, TFTP, PowerShell 2, Steps Recorder, XPS Viewer and Work Folders)
- Superseded component-store payloads through DISM `/StartComponentCleanup /ResetBase` by default
- Advertising ID, tailored consumer suggestions, and optional diagnostic data where the selected Windows edition permits it
- Hibernation file and local System Restore
- Unnecessary startup entries and nonessential background activity

The Microsoft Edge browser is a best-effort removal item. **WebView2 Runtime is retained** because other applications and Windows components may depend on it.

The installer suppresses administrator UAC consent prompts while leaving UAC/LUA enabled. This is a deliberate convenience-versus-security trade-off: applications launched with an administrator account may elevate without the usual consent prompt. REA does not disable Defender to achieve this behavior.

## REA Installer

After Windows Setup, REA creates:

`C:\rea-installer`

The directory contains the application catalog, driver workflow, helper tools, configuration, logs, and backups. A desktop shortcut opens the REA Installer.

### Application Center

The current catalog includes:

- Google Chrome
- FACEIT Client / Anti-Cheat
- Steam
- Discord
- OBS Studio
- Stremio
- EA app
- Spotify
- SteelSeries GG
- WhatsApp and Instagram through Microsoft Store search
- Microsoft Visual C++ runtimes
- WebView2 Runtime
- DirectX legacy runtime
- PresentMon
- Optional Windows Performance Analyzer (WPA)

Apps are installed on demand rather than embedded into the Windows image. This keeps the base installation smaller and avoids adding app background processes before the user chooses to install them.

### Driver Center

The driver workflow is based on the creator's hardware and official vendor sources:

- AMD chipset drivers
- NVIDIA GeForce drivers for the RTX 3080
- MSI motherboard support for LAN, Wi-Fi, Bluetooth, and audio
- Optional INF staging through Windows PnPUtil

BIOS updates are kept separate and manual through MSI M-FLASH. REA does not automatically flash firmware.

### Diagnostics and maintenance

- System Audit: hardware inventory, RAM use, process/thread counts, C: usage, security state, Store/WebView2 presence, and CompactOS state
- Latency capture: Windows Performance Recorder ETW traces
- PresentMon: frame-time and performance capture
- Windows Performance Analyzer: optional, installed only when needed
- CompactOS and LZX controls: compression options that must be evaluated for disk savings and CPU/frame-time overhead

## Build architecture

The repository contains a Windows-based image build workflow:

1. Start from original Microsoft Windows 11 x64 installation media. Native 26H2 (build 26300) is accepted directly; eligible 24H2 (26100.9546 or later) media is upgraded offline with Microsoft's KB5121794 enablement package.
2. Match one image to the Windows edition installed on the build host.
3. Verify package applicability and add KB5121794 to eligible 24H2 images through offline DISM before removing optional components.
4. Run the REA MAX LEAN offline optimizer: remove curated consumer apps, optional capabilities and legacy features, omit WinRE, then run DISM `/StartComponentCleanup /ResetBase` by default.
5. Export a single-image ESD using DISM recovery compression. The build report breaks out `install.esd`, `boot.wim`, remaining setup files and total staged media bytes.
6. Add the REA Installer payload through Windows Setup's `$OEM# REA Windows

**REA MAX LEAN** is a personal, hardware-focused Windows 11 build project created for the maintainer's own gaming PC.

The goal is simple: **make Windows as lean as reasonably possible without stripping away the components that keep it secure, compatible, updateable, and dependable.** REA is being designed around low idle resource use, a small installed footprint, high-refresh-rate gaming, consistent frame times, and low input latency.

> REA is not intended to be a universal, one-size-fits-all Windows distribution. Its primary hardware reference is the creator's own system, documented below.

---

## The creator's system

This is the physical PC that guides REA's driver choices, firmware notes, and performance priorities.

| Component | Creator's hardware |
|---|---|
| CPU | AMD Ryzen 7 7800X3D |
| GPU | NVIDIA GeForce RTX 3080 |
| Motherboard | MSI MAG B650 GAMING PLUS WIFI |
| Memory | 32 GB DDR5-6000 (2 × 16 GB) |
| Storage | NVMe SSD |
| Display | 400 Hz monitor |
| Display connection | DisplayPort |

The build is tuned and documented for this configuration first. Other systems may work, but hardware detection, driver selection, firmware settings, and performance results must be validated separately.

## Project goals

REA prioritizes the following, in this order:

1. **Low latency and consistent gaming performance** — minimize avoidable background activity and evaluate changes by frame-time consistency, 1%/0.1% lows, DPC/ISR activity, and input latency, not by process count alone.
2. **Low idle resource use** — reduce unnecessary startup applications, scheduled tasks, consumer services, and provisioned apps.
3. **Small installation footprint** — remove curated consumer Appx packages, unused optional capabilities and legacy features, omit WinRE, service the component store with ResetBase by default, and enable CompactOS after installation.
4. **A compact, single-edition installation image** — select one Windows edition from the source media and export only that image into the REA ISO.
5. **Usable Windows security and servicing** — keep Microsoft Defender, Firewall, SmartScreen, Windows Update, Microsoft Store, App Installer, WebView2, required frameworks, and the pagefile.
6. **Simple post-install setup** — provide one local place to install applications, drivers, runtimes, and diagnostic tools.

All size and performance figures are **engineering targets until measured on the creator's physical PC**. No particular ISO size, C: usage, idle RAM value, FPS uplift, or latency reduction is claimed as achieved yet.

## What REA keeps

The following components are intentionally retained because they support security, compatibility, application installation, or ongoing maintenance:

- Microsoft Defender and real-time protection
- Windows Firewall
- Microsoft SmartScreen
- Windows Update and the servicing stack
- Microsoft Store, App Installer, WinGet, and Store deployment/licensing services
- WebView2 Runtime and required Windows application frameworks
- Core networking, Plug and Play, USB, audio, storage, and driver infrastructure
- System-managed pagefile

The goal is to remove unnecessary software around Windows, not to disable the security and servicing foundation.

## What REA removes or minimizes

The current image policy targets:

- Windows Recovery Environment (WinRE) and the Recovery partition
- OneDrive client and sync integration
- Copilot and Widgets / consumer content surfaces
- Unneeded provisioned consumer applications (while retaining Store, App Installer and core frameworks)
- Unused optional Windows capabilities and legacy features (SMB1, Telnet, TFTP, PowerShell 2, Steps Recorder, XPS Viewer and Work Folders)
- Superseded component-store payloads through DISM /StartComponentCleanup /ResetBase by default
- Advertising ID, tailored consumer suggestions, and optional diagnostic data where the selected Windows edition permits it
- Hibernation file and local System Restore
- Unnecessary startup entries and nonessential background activity

The Microsoft Edge browser is a best-effort removal item. **WebView2 Runtime is retained** because other applications and Windows components may depend on it.

The installer suppresses administrator UAC consent prompts while leaving UAC/LUA enabled. This is a deliberate convenience-versus-security trade-off: applications launched with an administrator account may elevate without the usual consent prompt. REA does not disable Defender to achieve this behavior.

## REA Installer

After Windows Setup, REA creates:

`C:\rea-installer`

The directory contains the application catalog, driver workflow, helper tools, configuration, logs, and backups. A desktop shortcut opens the REA Installer.

### Application Center

The current catalog includes:

- Google Chrome
- FACEIT Client / Anti-Cheat
- Steam
- Discord
- OBS Studio
- Stremio
- EA app
- Spotify
- SteelSeries GG
- WhatsApp and Instagram through Microsoft Store search
- Microsoft Visual C++ runtimes
- WebView2 Runtime
- DirectX legacy runtime
- PresentMon
- Optional Windows Performance Analyzer (WPA)

Apps are installed on demand rather than embedded into the Windows image. This keeps the base installation smaller and avoids adding app background processes before the user chooses to install them.

### Driver Center

The driver workflow is based on the creator's hardware and official vendor sources:

- AMD chipset drivers
- NVIDIA GeForce drivers for the RTX 3080
- MSI motherboard support for LAN, Wi-Fi, Bluetooth, and audio
- Optional INF staging through Windows PnPUtil

BIOS updates are kept separate and manual through MSI M-FLASH. REA does not automatically flash firmware.

### Diagnostics and maintenance

- System Audit: hardware inventory, RAM use, process/thread counts, C: usage, security state, Store/WebView2 presence, and CompactOS state
- Latency capture: Windows Performance Recorder ETW traces
- PresentMon: frame-time and performance capture
- Windows Performance Analyzer: optional, installed only when needed
- CompactOS and LZX controls: compression options that must be evaluated for disk savings and CPU/frame-time overhead

## Build architecture

The repository contains a Windows-based image build workflow:

 mechanism.
7. Add first-boot configuration and the no-Recovery disk preparation utility.
8. Create a UEFI-bootable ISO and write a JSON build report with exact output size, source base version, applied enablement package and SHA-256.

The resulting REA installation media is intended to contain **one Windows edition only**, even when the original Microsoft source ISO contains multiple editions.

## Repository map

| Path | Purpose |
|---|---|
| `scripts/Start-Build-REA.cmd` | One-click ISO build launcher |
| `scripts/Start-Build-REA.ps1` | Build wizard and edition selection |
| `scripts/Install-REA-BuildHost.ps1` | Microsoft ADK Deployment Tools setup |
| `scripts/Prepare-REA-SourceMedia.ps1` | SHA-256-verified 7-Zip installer and ISO extraction without Mount-DiskImage |
| `scripts/Prepare-BuildHost.ps1` | Build host, source ISO, and disk-space preflight |
| `scripts/Get-REAImageMetadata.ps1` | Reads each ESD/WIM index's name, architecture, edition, and OS version directly with DISM; identifies eligible 24H2/26H2 bases |
| `scripts/Install-REA-26H2Enablement.ps1` | Downloads Microsoft's KB5121794 package and adds it to a 24H2 image using offline DISM |
| `scripts/Optimize-REA-Image.ps1` | Curated offline Appx/capability/feature cleanup, WinRE removal and default ResetBase |
| `scripts/Optimize-REA-Image.ps1` | Curated offline Appx/capability/feature cleanup, WinRE removal and default ResetBase |
| `scripts/Build-REA.ps1` | DISM image servicing, ESD export, Setup payload, and ISO creation |
| `scripts/Apply-PostInstall.ps1` | First-boot REA configuration |
| `scripts/Start-REA-Installer.ps1` | Application, driver, audit, and latency UI |
| `scripts/Install-Apps.ps1` | Application installation actions |
| `scripts/Install-Drivers.ps1` | Hardware detection and driver staging |
| `scripts/Test-REA.ps1` | System Audit report |
| `scripts/Capture-Latency.ps1` | Windows Performance Recorder capture |
| `scripts/Compact-REA.ps1` | CompactOS and optional LZX controls |
| `tools/Prepare-REA-Disk.cmd` | Guided UEFI/GPT layout without a Recovery partition |
| `config/` | Hardware, application, driver, and REA policy configuration |
| `docs/` | Build instructions, component policy, acceptance criteria, and status |

## Build requirements

- Windows 11 x64 build host
- Original Microsoft Windows 11 x64 ISO: native 26H2, or 24H2 build 26100.9546+ with KB5121794 enablement
- Windows ADK Deployment Tools, including `oscdimg.exe`
- PowerShell running with administrator privileges
- At least 45 GB of free staging space
- A valid license for the Windows edition installed

The REA launcher can install the Microsoft ADK Deployment Tools component if it is missing. The source-media helper also installs 7-Zip when needed and verifies its SHA-256; its executable-path resolver preserves single-result arrays correctly. The Enterprise Evaluation edition is time-limited and is not a substitute for a valid retail or volume license.

- [Microsoft Windows 11 download](https://www.microsoft.com/software-download/windows11)
- [Microsoft Windows ADK installation guide](https://learn.microsoft.com/windows-hardware/get-started/adk-install/)

## Build

Run `scripts/Start-Build-REA.cmd` as Administrator. The wizard checks the build host, reads the installed edition from the registry (avoiding the online DISM edition query), automatically uses `Desktop\Windows.iso` when present (no file-picker click is required), prints source hash and DISM image-enumeration progress, selects the matching edition, and starts the MAX LEAN offline cleanup and ISO build. ResetBase is enabled by default; pass `-PreserveRollbackData` to the lower-level builder only when update rollback is specifically required. The output ISO and `REA-BuildReport.json` are written to the selected output directory.

For the full procedure and the no-Recovery installation layout, see [docs/BUILD.md](docs/BUILD.md).

## Important installation notes

- WinRE and the Recovery partition are intentionally omitted. Keep a bootable Windows installation USB available for repair or reinstallation.
- The no-Recovery disk preparation tool is destructive. It lists available disks and requires an exact typed confirmation before cleaning the selected disk. Verify the disk model and capacity before proceeding.
- EFI and MSR partitions are retained because they are required for a normal UEFI/GPT Windows installation.
- Use installation media that matches the edition your device is licensed to run. Eligible 24H2 x64 media (26100.9546 or later) is converted to 26H2 by the builder using KB5121794; native 26H2 media can be used directly.
- Keep the original Microsoft ISO separate from the generated REA ISO.

## Project status

**Current phase: pre-build source development.**

The repository contains the builder, installer, configuration, and documentation. A bootable REA ISO has not yet been produced from this source in the current development environment. The PowerShell/DISM build, Windows Setup, Microsoft Store behavior, driver installation, installed C: footprint, idle RAM, DPC/ISR, FPS, frame-time, and input-latency results remain to be confirmed on a Windows build host and the creator's PC.

The project is not considered a finished release until the image builds, installs, updates, and passes the acceptance criteria in [docs/ACCEPTANCE-CRITERIA.md](docs/ACCEPTANCE-CRITERIA.md).

## License and attribution

REA is a personal Windows deployment and configuration project. Microsoft Windows, Microsoft ADK, third-party applications, and hardware drivers remain the property of their respective owners and are subject to their own licenses and terms.

Unless a separate license is added to this repository, the REA project source is all rights reserved.

### Size reporting and ResetBase

Every build report records the source ISO and install image sizes, final `install.esd`, `boot.wim`, remaining setup payload, total staged media, final ISO bytes and SHA-256. This makes it possible to see which part of the media controls the final size instead of judging the ISO by a single number. DISM ResetBase is enabled by default for the smallest serviced component store; this makes already-superseded updates non-uninstallable, while future cumulative updates remain supported. CompactOS is applied after Windows Setup and reduces installed C: usage; it does not shrink the ISO itself.


### Size reporting and ResetBase

Every build report records the source ISO and install image sizes, final `install.esd`, `boot.wim`, remaining setup payload, total staged media, final ISO bytes and SHA-256. This makes it possible to identify which part of the media controls the final size. DISM ResetBase is enabled by default for the smallest serviced component store; already-superseded updates become non-uninstallable, while future cumulative updates remain supported. CompactOS is applied after Windows Setup and reduces installed C: usage; it does not shrink the ISO itself.
