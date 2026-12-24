# REA acceptance criteria

## Image integrity
- Source ISO SHA-256 is recorded.
- Selected image is Enterprise x64; image name, build, and index are recorded.
- ISO boots in UEFI mode and Windows Setup completes.
- EFI/MSR/Windows partition layout boots without WinRE when the manual no-recovery layout is used.

## Must work
- Microsoft Store opens, signs in, searches, installs, updates, and launches WhatsApp/Instagram.
- App Installer / WinGet source update and package install work.
- Defender real-time protection, Firewall, SmartScreen, and Windows Update remain enabled.
- Microsoft Store, App Installer, WebView2 and runtime frameworks continue to function after capability cleanup.
- WebView2 runtime remains available.
- Windows activation and cumulative updates work.
- AMD chipset, NVIDIA RTX 3080, Realtek LAN/Wi-Fi/Bluetooth/audio, USB, NVMe and 400 Hz DisplayPort are detected.

## Performance measurements
- Idle measurement after first update pass and 5-minute stabilization.
- Report physical memory in use, available memory, process count, thread count, C: used.
- Capture WPR traces for DPC/ISR and CPU scheduling.
- Capture PresentMon results in the same game scene/settings for baseline and REA.
- Run at least five repetitions; compare median, p95/p99 frame time and 1%/0.1% lows.
- No WHEA errors, unexpected reboots, Store breakage, Defender failure, or Windows Update failure.

## Disk/ISO measurements
- Record ISO byte size.
- Record C: used after updates and drivers but before third-party apps.
- Record C: used after enabling Compact OS, if tested.
- Keep a clean baseline before/after each optimization.

The project is not accepted based solely on low process count or a single RAM screenshot.
