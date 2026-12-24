# REA Windows

**REA MAX LEAN** is a custom Windows 11 deployment project for a low-background, low-latency gaming PC.

## Reference hardware

- AMD Ryzen 7 7800X3D
- MSI MAG B650 Gaming Plus WiFi
- NVIDIA GeForce RTX 3080
- 32 GB (2x16 GB) DDR5-6000
- NVMe SSD
- 400 Hz DisplayPort monitor

## Build policy

- Target: Windows 11 version 26H2 x64 (OS build family 26300).
- Installed Windows computer name: `rea`.
- Edition: automatically match the build PC's currently installed Windows edition (Home/Pro/Enterprise/Education and supported N variants) to reduce activation mismatch.
- Remove WinRE and omit a Recovery partition; EFI and MSR remain.
- Remove OneDrive, Copilot, Widgets and curated consumer apps.
- Keep Microsoft Store, App Installer/WinGet, Defender, Firewall, SmartScreen, Windows Update, WebView2, runtime frameworks and pagefile.
- Suppress administrator UAC consent prompts while keeping UAC/LUA enabled.
- Enable CompactOS for a smaller installed footprint; full LZX compression remains optional because it may affect CPU and file-read performance.
- Use original Microsoft installation media and signed ADK components only. Never commit ISO/WIM/ESD, installers, drivers, or product keys to Git.

## Repository layout

- `scripts/Start-Build-REA.cmd` — one-click ISO build wizard.
- `scripts/Install-REA-BuildHost.ps1` / `scripts/Setup-REA-BuildHost.cmd` — downloads the Microsoft-signed ADK bootstrapper and installs only Deployment Tools.
- `scripts/Start-Build-REA.ps1` — auto-matches the source image to the installed Windows edition.
- `scripts/Prepare-BuildHost.ps1` — checks DISM, ADK, source ISO and build disk space.
- `scripts/Build-REA.ps1` — DISM image cleanup, WIM/ESD export, Setup payload and UEFI ISO creation.
- `scripts/SetupComplete.cmd` / `scripts/Apply-PostInstall.ps1` — first-boot configuration and REA Installer shortcuts.
- `scripts/Start-REA-Installer.ps1` — application, driver, audit and latency UI.
- `scripts/Install-Apps.ps1` / `config/apps.json` — apps, Store links, runtimes and PresentMon.
- `scripts/Install-Drivers.ps1` / `config/drivers.json` — MSI, AMD and NVIDIA driver workflow.
- `scripts/Test-REA.ps1` — hardware, RAM and C: report.
- `scripts/Capture-Latency.ps1` — Windows Performance Recorder ETW capture.
- Optional Windows Performance Toolkit (WPA) installs on demand from Microsoft's signed ADK setup.
- `scripts/Compact-REA.ps1` — optional CompactOS and LZX controls.
- `tools/Prepare-REA-Disk.cmd` — guided no-Recovery GPT disk setup. Destructive: requires exact typed confirmation.

## Build prerequisites

- Windows 11 x64 build host.
- Original Microsoft Windows 11 26H2 x64 ISO from https://www.microsoft.com/software-download/windows11
- Windows ADK Deployment Tools. The REA build launcher can install this automatically from Microsoft's signed bootstrapper; the current ADK 10.1.26100.9457 supports Windows 11 26H2.
- At least 45 GB free space on the build/staging volume.
- A valid license for the edition selected from the source media.

Microsoft ADK guidance: https://learn.microsoft.com/windows-hardware/get-started/adk-install/

The Enterprise Evaluation ISO is a 90-day evaluation and is not a replacement for a licensed retail or volume edition.

## Build

Run `scripts/Start-Build-REA.cmd` as Administrator. It installs ADK Deployment Tools if missing, asks for the original ISO and output path, selects the edition matching the current Windows installation, verifies 26H2, and creates the ISO plus a SHA-256 build report.

## Status

The GitHub source is prepared. The actual ISO still requires the original Microsoft ISO and execution on a Windows host with DISM/ADK. No bootable ISO or measured RAM/C: result is claimed until the builder has run on that host.

## License

All rights reserved unless a license is added by the repository owner. Microsoft Windows components remain subject to Microsoft's license terms.
