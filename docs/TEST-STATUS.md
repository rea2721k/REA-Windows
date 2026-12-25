# REA validation status

## Current source milestone: 0.4.0-prebuild

The main branch contains:
- Edition-matched single-image Windows 11 Pro selection for the reference build host.
- Native 26H2 support and eligible 24H2-to-26H2 enablement through Microsoft's KB5121794, with post-DISM offline CBS package-state verification.
- 7-Zip source ISO extraction without Mount-DiskImage.
- Direct DISM metadata checks for every image index, working WIM and final ESD.
- Offline consumer Appx, optional capability (including optional language-companion FODs) and legacy-feature cleanup.
- WinRE removal and no-Recovery disk layout by default.
- DISM StartComponentCleanup / ResetBase by default, with an explicit rollback-data opt-out.
- Recovery-compressed one-image install.esd.
- A Setup boot-image optimizer that exports the actual Windows Setup WinPE index to a single-index, maximum-compressed, bootable boot.wim and replaces the stock image only when the validated candidate is smaller.
- Default omission of the local .NET Framework 3.5 CAB source from media while retaining the NetFx3 optional Windows feature; an explicit switch keeps the offline source.
- A build report with source install image, final ESD, boot.wim before/after/saved bytes, NetFx3 source bytes omitted, other Setup payload, largest 25 Setup files, top-level directory sizes, final ISO size and SHA-256.
- First-boot CompactOS, security policies, Store/App Installer retention, REA Installer, driver workflow, System Audit, WPR/PresentMon and optional WPA.

## Reference hardware

Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / NVIDIA RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.

## Trade-offs

- ResetBase makes already-superseded updates non-uninstallable; future cumulative updates remain supported.
- WinRE and the Recovery partition are omitted by design.
- UAC administrator consent prompts are suppressed while UAC/LUA remains enabled.
- Optional speech/OCR/handwriting/text-to-speech companion capabilities are removed when installed and may need to be restored from Windows Update for those functions.
- The local NetFx3 CAB source is omitted from the ISO; the optional feature remains installable from Windows Update. Use -KeepNetFx3SetupPayload when offline NetFx3 source is required.
- CompactOS reduces installed C: usage after first boot; it does not reduce ISO size.
- Full LZX compression remains optional because it can increase CPU work and affect game loading.

## Validation state

- Source-level contract and required-path checks are defined in scripts/Test-Source.ps1 and now cover the boot-image helper and Setup-payload policy.
- A Windows GitHub Actions workflow exists, but recent runs completed with failure and no accessible job log/artifact was returned by the repository API. A successful CI/PowerShell parse run is **not** claimed.
- This authoring environment is Linux and cannot execute Windows PowerShell parsing, DISM, Windows Setup or oscdimg.

## Not yet produced or measured

- A bootable ISO built from the 0.4.0 MAX LEAN source.
- Actual boot.wim reduction and local NetFx3 payload savings on the user's ISO.
- Final ISO size and ESD/boot.wim/remaining Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's hardware.

The previous 5.53 GB ISO was produced before the boot.wim and optional Setup-payload reductions were integrated. It is not the 0.4.0 output and must not be treated as the final REA image. The next build report is the evidence for whether the new media reductions actually lowered its size.
