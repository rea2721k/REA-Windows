# REA validation status

## Repository source present
- Image builder, one-click build wizard, Windows host preflight, SetupComplete hook, post-install policies, installer, app catalog, driver workflow, compact experiment, and hardware audit.
- Reference hardware: Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.
- App catalog uses WinGet for supported apps, official Stremio and FACEIT pages, and Microsoft Store search for WhatsApp / Instagram.
- Installer creates desktop and Start Menu shortcuts.
- System audit reports RAM, C: usage, hardware, Defender, Firewall, TPM, Secure Boot, Store, WebView2 and WinRE state.

## Source validation
Run scripts/Test-Source.ps1 from Windows PowerShell 5.1. It validates JSON configuration, required retained components, app catalog entries and parses all project PowerShell scripts.

## Pending Windows image validation
- DISM image servicing, provisioned-app removal and ESD export.
- oscdimg bootable ISO creation and UEFI boot test.
- Windows Setup completion and C:\\rea-installer payload copy validation.
- Microsoft Store sign-in/search/install/update, WhatsApp and Instagram installation.
- App Installer / WinGet installs from every package manifest.
- Defender, Firewall, SmartScreen, Windows Update and WebView2 verification.
- AMD chipset, NVIDIA RTX 3080, Realtek LAN/Wi-Fi/Bluetooth/audio, USB and NVMe driver verification.
- Real hardware measurements: idle RAM, C: footprint, DPC/ISR, input latency, FPS, 1%/0.1% lows and frametime percentiles.
- CompactOS and LZX before/after disk, CPU and frametime comparison.

## Release policy
No bootable ISO or measured performance results are claimed. Do not install a test build on the daily-use Windows disk until the acceptance criteria pass.
