# REA Windows

**Status: bootstrap / experimental.** This repository contains the initial source scaffold for the REA custom Windows deployment image and post-install toolkit.

## Reference hardware

- AMD Ryzen 7 7800X3D
- MSI MAG B650 Gaming Plus WiFi
- NVIDIA GeForce RTX 3080
- 32 GB (2x16 GB) DDR5-6000
- NVMe SSD
- 400 Hz DisplayPort monitor

## Design goals

- Minimize ISO size, installed footprint, idle memory, background CPU activity, and gaming latency.
- Preserve Defender, Firewall, SmartScreen, Microsoft Store / App Installer, Windows Update, WebView2 and required dependencies.
- Remove consumer extras such as OneDrive, Copilot and Widgets. Edge browser removal is best-effort; WebView2 Runtime is retained.
- Install optional apps and hardware tools from `C:\\rea-installer`.
- Omit WinRE from the image and do not create a recovery partition in the documented manual UEFI layout; retain EFI/MSR boot partitions.
- Validate optimizations with reproducible RAM, disk, DPC/ISR, frametime and input-latency tests.

## Repository layout

- `scripts/Build-REA.ps1` — DISM/ADK image builder.
- `scripts/Start-Build-REA.cmd` — one-click ISO build wizard.
- `scripts/Prepare-BuildHost.ps1` — ADK, disk space and source ISO preflight.
- `docs/BUILD.md` — build instructions and known limitations.
- `scripts/Apply-PostInstall.ps1` — post-install Windows policy.
- `scripts/Install-Apps.ps1` and `config/apps.json` — optional app catalog.
- `scripts/Install-Drivers.ps1` and `config/drivers.json` — hardware detection and vendor driver workflow.
- `scripts/Compact-REA.ps1` — optional CompactOS and full-core LZX compression experiments (benchmark before accepting).
- `scripts/Test-REA.ps1` — hardware, RAM, process and C: audit.
- `scripts/Capture-Latency.ps1` — toggle Windows Performance Recorder ETW traces for DPC/ISR and scheduling review.
- Installer catalog includes Visual C++ runtimes, WebView2, DirectX legacy runtime and PresentMon.
- `tools/REA-NoRecoveryLayout.txt` — manual GPT layout reference.
- `tools/Prepare-REA-Disk.cmd` — guided destructive disk preparation that verifies the disk and asks for an exact confirmation before erasing.
- `docs/` — component policy, workflow and acceptance criteria.

The build script generates the Windows Setup `sources/$OEM# REA Windows

**Status: bootstrap / experimental.** This repository contains the initial source scaffold for the REA custom Windows deployment image and post-install toolkit.

## Reference hardware

- AMD Ryzen 7 7800X3D
- MSI MAG B650 Gaming Plus WiFi
- NVIDIA GeForce RTX 3080
- 32 GB (2x16 GB) DDR5-6000
- NVMe SSD
- 400 Hz DisplayPort monitor

## Design goals

- Minimize ISO size, installed footprint, idle memory, background CPU activity, and gaming latency.
- Preserve Defender, Firewall, SmartScreen, Microsoft Store / App Installer, Windows Update, WebView2 and required dependencies.
- Remove consumer extras such as OneDrive, Copilot and Widgets. Edge browser removal is best-effort; WebView2 Runtime is retained.
- Install optional apps and hardware tools from `C:\\rea-installer`.
- Omit WinRE from the image and do not create a recovery partition in the documented manual UEFI layout; retain EFI/MSR boot partitions.
- Validate optimizations with reproducible RAM, disk, DPC/ISR, frametime and input-latency tests.

## Repository layout

- `scripts/Build-REA.ps1` — DISM/ADK image builder.
- `scripts/Start-Build-REA.cmd` — one-click ISO build wizard.
- `scripts/Prepare-BuildHost.ps1` — ADK, disk space and source ISO preflight.
- `docs/BUILD.md` — build instructions and known limitations.
- `scripts/Apply-PostInstall.ps1` — post-install Windows policy.
- `scripts/Install-Apps.ps1` and `config/apps.json` — optional app catalog.
- `scripts/Install-Drivers.ps1` and `config/drivers.json` — hardware detection and vendor driver workflow.
- `scripts/Compact-REA.ps1` — optional LZX compression experiment (benchmark before accepting).
- `scripts/Test-REA.ps1` — hardware, RAM, process and C: audit.
- `tools/REA-NoRecoveryLayout.txt` — manual, destructive GPT layout template. Review the target disk number carefully.
- `docs/` — component policy, workflow and acceptance criteria.

 payload so Setup copies the installer files to `C:\\rea-installer`. SetupComplete also creates a desktop shortcut.

## Build prerequisites

Run on Windows 11 in an elevated PowerShell session with Windows ADK Deployment Tools (`oscdimg.exe`) and an original Microsoft Windows 11 Enterprise x64 ISO. First inspect the source image indexes with DISM and pass the correct Enterprise index to `scripts/Build-REA.ps1`.

The repository does **not** include Microsoft installation media, product keys, third-party installers, or driver binaries. Keep source media and generated ISO/WIM/ESD files out of Git history.

## Important status

This is a bootstrap scaffold, not a tested release. The scripts have not yet been executed on Windows, a bootable ISO has not been produced, and Store / Defender / Update / driver / performance validation is pending. No RAM, ISO-size, or installed-footprint figure is claimed until measured on the reference PC. Build and test on a spare disk or virtual test target before installing on a daily-use system.

## License

All rights reserved unless a license is added by the repository owner. Microsoft Windows components remain subject to Microsoft's license terms.
