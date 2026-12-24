# REA validation status

## Current source milestone: 0.3.1-prebuild

The main branch now includes:
- Single-image Windows 11 Pro selection matching the reference build host's Professional edition.
- 24H2-to-26H2 enablement through Microsoft KB5121794 or native 26H2 media.
- 7-Zip-based source ISO extraction; no Mount-DiskImage dependency.
- Direct DISM metadata checks for every image index, working WIM and final ESD.
- Dedicated MAX LEAN offline optimizer for curated Appx packages, optional capabilities and legacy Windows features.
- WinRE removal and DISM /StartComponentCleanup /ResetBase by default; rollback preservation is an explicit opt-out.
- Recovery-compressed, one-image install.esd.
- Build report with source install image, final ESD, boot.wim, other setup payload, staged media, total ISO size and SHA-256.
- First-boot CompactOS, security policies, Store/App Installer retention, REA Installer, driver workflow, System Audit, WPR/PresentMon and optional WPA.

## Reference hardware

Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / NVIDIA RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.

## Important trade-offs

- ResetBase prevents uninstalling existing superseded updates from the image; future cumulative updates remain supported.
- WinRE and the Recovery partition are omitted by design.
- UAC administrator consent prompts are suppressed while UAC/LUA remains enabled.
- CompactOS reduces installed C: usage after first boot; it does not reduce ISO size.
- Full LZX compression remains optional because it can increase CPU work and affect game loading.

## Validation state

The source has static contract checks and a GitHub Actions Windows PowerShell syntax/configuration workflow. The previous run used an earlier validator revision and failed; a corrected validator is now on main and will be checked by the latest run.

Not yet produced/measured:
- A bootable ISO built from the 0.3.x MAX LEAN optimizer.
- Final ISO size and ESD/boot.wim/setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime, and input latency on the creator's hardware.

This Linux authoring environment cannot run Windows DISM, Windows Setup, or oscdimg. Do not treat the source milestone as a completed measured release.
