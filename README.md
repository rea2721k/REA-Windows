# REA Windows

**Status: bootstrap / experimental.** This repository contains the first source scaffold for building a minimal Windows deployment image and its post-install toolkit.

## Target hardware

- AMD Ryzen 7 7800X3D
- MSI MAG B650 Gaming Plus WiFi
- NVIDIA GeForce RTX 3080
- 32 GB (2x16 GB) DDR5-6000
- NVMe SSD
- 400 Hz DisplayPort monitor

## Design goals

- Minimize ISO size, installed footprint, idle memory, background CPU activity, and gaming latency.
- Preserve Microsoft Defender, Firewall, SmartScreen, Microsoft Store / App Installer, Windows Update, WebView2 and required component dependencies.
- Remove consumer extras such as OneDrive, Copilot, Widgets, and bundled Edge browser where safely supported; keep WebView2 Runtime.
- Place optional app and driver setup tools in `C:\\rea-installer`.
- Exclude WinRE and recovery partition from the deployment layout; retain boot-critical EFI/MSR partitions.
- Validate every optimization with reproducible RAM, disk, DPC/ISR, frametime and input-latency tests.

## Repository layout

- `scripts/Build-REA.ps1` — DISM/ADK-based image build entry point.
- `scripts/Apply-PostInstall.ps1` — post-install configuration.
- `scripts/Install-Apps.ps1` and `config/apps.json` — optional app installation catalog.
- `scripts/Install-Drivers.ps1` and `config/drivers.json` — hardware driver workflow.
- `scripts/Compact-REA.ps1` — optional Compact OS experiment.
- `scripts/Test-REA.ps1` — machine audit / test report.
- `media/sources/$OEM$` — Windows Setup copy payload for `C:\\rea-installer`.
- `docs/` — policies and acceptance criteria.

## Build prerequisites

Run the builder on Windows 11 with an elevated PowerShell session, Windows ADK Deployment Tools (`oscdimg.exe`), and an original Microsoft Windows 11 Enterprise x64 ISO. Supply the source ISO path to `scripts/Build-REA.ps1`.

The project does **not** include Microsoft installation media, product keys, third-party installers, or driver binaries.

## Important status

This is a bootstrap scaffold, not a tested release. It has not yet produced a bootable ISO or passed hardware validation. No RAM, ISO-size, or installed-footprint figure is claimed until measured on the target PC. Review all scripts before use and build/test on a spare disk or virtual test target before installing on the daily system.

## License

All rights reserved unless a license is added by the repository owner. Microsoft Windows components remain subject to Microsoft's license terms.
