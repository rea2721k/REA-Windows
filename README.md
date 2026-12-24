# REA Windows

**REA MAX LEAN** is a custom Windows 11 deployment project for a low-background, low-latency gaming PC.

## Target hardware

- AMD Ryzen 7 7800X3D
- MSI MAG B650 Gaming Plus WiFi
- NVIDIA GeForce RTX 3080
- 32 GB (2x16 GB) DDR5-6000
- NVMe SSD
- 400 Hz DisplayPort monitor

## Build policy

- Target: Windows 11 version 26H2 x64.
- Edition: automatically match the edition installed on the build PC (Pro/Home/Enterprise/Education) so the existing license entitlement is not accidentally mismatched.
- Remove WinRE and omit a Recovery partition; EFI and MSR remain.
- Remove OneDrive, Copilot, Widgets and curated consumer apps.
- Keep Microsoft Store, App Installer/WinGet, Defender, Firewall, SmartScreen, Windows Update, WebView2, required frameworks and pagefile.
- Suppress administrator UAC consent prompts while keeping UAC/LUA enabled.
- Use the original Microsoft ISO and ADK only. Do not commit ISO/WIM/ESD, installers, drivers, or product keys to Git.

## Repository layout

- `scripts/Start-Build-REA.cmd` — one-click build launcher.
- `scripts/Start-Build-REA.ps1` — detects the source ISO's editions and matches the build host's current Windows edition.
- `scripts/Prepare-BuildHost.ps1` — checks ADK, DISM and build-volume space.
- `scripts/Build-REA.ps1` — DISM image cleanup, WIM/ESD export and UEFI ISO creation.
- `scripts/SetupComplete.cmd` / `scripts/Apply-PostInstall.ps1` — installs the post-setup policies and creates the REA Installer shortcut.
- `scripts/Start-REA-Installer.ps1` — application, driver, audit and latency UI.
- `scripts/Install-Apps.ps1` / `config/apps.json` — Chrome, Steam, Discord, OBS, Stremio, EA, Spotify, SteelSeries GG, FACEIT, WhatsApp, Instagram, runtimes and PresentMon.
- `scripts/Install-Drivers.ps1` / `config/drivers.json` — MSI, AMD and NVIDIA driver workflow.
- `scripts/Test-REA.ps1` — system inventory and RAM/C: report.
- `scripts/Capture-Latency.ps1` — Windows Performance Recorder ETW capture helper.
- `scripts/Compact-REA.ps1` — optional CompactOS and LZX compression experiments.
- `tools/Prepare-REA-Disk.cmd` — guided no-Recovery GPT disk setup (destructive; requires exact typed confirmation).

## Build prerequisites

Use a Windows 11 x64 build host, an original Microsoft Windows 11 26H2 x64 ISO, Windows ADK Deployment Tools (including `oscdimg.exe`), PowerShell as Administrator, and at least 45 GB free staging space.

Microsoft's current Windows 11 download page: https://www.microsoft.com/software-download/windows11

Microsoft ADK installation guidance: https://learn.microsoft.com/windows-hardware/get-started/adk-install/

The 26H2 Enterprise Evaluation ISO is a 90-day evaluation, not a substitute for a licensed retail/volume edition. Use media matching the Windows edition your device is entitled to run.

## Build

Run `scripts/Start-Build-REA.cmd` as Administrator. Select the original ISO and output location. The wizard identifies the current installed Windows edition and selects the matching standard (non-N) x64 image.

Or run `scripts/Build-REA.ps1` directly after identifying the correct image index with DISM.

## Status

The source project is in active bootstrap development. No bootable ISO, RAM result, installed-footprint result, or latency result is claimed until produced on a Windows ADK build host and measured on the reference PC.

## License

All rights reserved unless a license is added by the repository owner. Microsoft Windows components remain subject to Microsoft's license terms.
