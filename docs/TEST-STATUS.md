# Bootstrap validation status

## Repository checks completed
- The GitHub repository tree was inspected after merging the bootstrap PR.
- Target hardware and app/driver catalogs are present.
- The source tree contains the image builder, SetupComplete hook, REA Installer, driver workflow, compact experiment, and audit script.
- Destructive no-Recovery partition layout is documented separately and is not run automatically.

## Pending Windows validation
- PowerShell parser / runtime validation on Windows.
- DISM image servicing and ESD export.
- oscdimg bootable ISO creation and UEFI boot test.
- Windows Setup completion and C:\\rea-installer copy validation.
- Microsoft Store sign-in/search/install/update, WhatsApp and Instagram installation.
- App Installer / WinGet package installation.
- Defender, Firewall, SmartScreen, Windows Update and WebView2 verification.
- AMD chipset, NVIDIA RTX 3080, Realtek LAN/Wi-Fi/Bluetooth/audio, USB and NVMe driver verification.
- Real hardware measurements: idle RAM, C: footprint, DPC/ISR, input latency, FPS, 1%/0.1% lows and frametime percentiles.

No bootable ISO or performance results are claimed yet. Do not install a test build on the daily-use Windows disk until the acceptance criteria pass.
