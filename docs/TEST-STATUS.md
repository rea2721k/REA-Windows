# REA validation status

## Current source milestone: 0.3.3-prebuild

The main branch now contains:
- Edition-matched single-image Windows 11 Pro selection for the reference build host.
- Native 26H2 support and eligible 24H2-to-26H2 enablement through Microsoft KB5121794.
- 7-Zip source ISO extraction; no Windows virtual-disk provider dependency.
- Direct DISM metadata checks for every image index, working WIM and final ESD.
- MAX LEAN offline Appx, capability and legacy-feature cleanup.
- WinRE removal and no-Recovery disk layout by default.
- DISM StartComponentCleanup / ResetBase by default, with an explicit rollback-data opt-out.
- Recovery-compressed one-image install.esd.
- Build report with source install image, final ESD, boot.wim, other Setup payload, staged media, final ISO size, size-reduction metrics and SHA-256.
- First-boot CompactOS, security policies, Store/App Installer retention, REA Installer, driver workflow, System Audit, WPR/PresentMon and optional WPA.

## Reference hardware

Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / NVIDIA RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.

## Important trade-offs

- ResetBase prevents uninstalling already-superseded update packages; future cumulative updates remain supported.
- WinRE and the Recovery partition are omitted by design.
- UAC administrator consent prompts are suppressed while UAC/LUA remains enabled.
- CompactOS reduces installed C: usage after first boot; it does not reduce ISO size.
- Full LZX compression remains optional because it can increase CPU work and affect game loading.

## Validation state

- Source-level contracts and required-path checks are defined in scripts/Test-Source.ps1.
- A Windows GitHub Actions workflow exists, but its latest runs completed with failure and no accessible job log or artifact was returned by the repository API. Therefore, a successful CI/PowerShell parse run is **not** claimed.
- This authoring environment is Linux and cannot execute Windows DISM, Windows Setup or oscdimg.

## Not yet produced or measured

- A bootable ISO built from the 0.3.3 MAX LEAN source.
- Final ISO size and ESD/boot.wim/Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's hardware.

Do not install the previous 5.51 GB output as the final REA release. It was produced before the MAX LEAN offline optimizer and ResetBase default were integrated. The current source must produce a new image; only its build report can establish the actual resulting size.
