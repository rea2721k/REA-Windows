# REA validation status

## Repository checks completed
- Main branch contains the bootstrap builder, installer, driver workflow, audit tools, build wizard, preflight script, policy docs and configuration.
- Hardware reference is set to Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.
- Installer includes app catalog entries for Chrome, FACEIT, Steam, Discord, OBS, Stremio, EA app, Spotify, SteelSeries GG, WhatsApp Store search and Instagram Store search.
- SetupComplete creates a desktop shortcut and logs post-install changes.

## Pending Windows validation
- PowerShell parser and runtime validation on Windows.
- DISM image servicing, provisioned-app removal and ESD export.
- oscdimg bootable ISO creation and UEFI boot test.
- Windows Setup completion and C:\\rea-installer payload copy validation.
- Microsoft Store sign-in/search/install/update, WhatsApp and Instagram installation.
- App Installer / WinGet package installation for all catalog entries.
- Defender, Firewall, SmartScreen, Windows Update and WebView2 verification.
- AMD chipset, NVIDIA RTX 3080, Realtek LAN/Wi-Fi/Bluetooth/audio, USB and NVMe driver verification.
- Real hardware measurements: idle RAM, C: footprint, DPC/ISR, input latency, FPS, 1%/0.1% lows and frametime percentiles.
- Compact/LZX before-and-after frametime and CPU overhead test.

## GitHub Actions
The source-validation workflow is configured on Ubuntu to parse JSON and PowerShell scripts. A prior Windows-hosted workflow attempt failed before runner assignment (no job steps executed); that failure is not a PowerShell test result.

## Release policy
No bootable ISO or performance results are claimed yet. Do not install a test build on the daily-use Windows disk until the acceptance criteria pass.
