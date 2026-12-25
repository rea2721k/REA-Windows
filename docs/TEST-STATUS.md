# REA validation status

## Current source milestone: 0.4.1-prebuild

The main branch contains:
- Edition-matched single-image Windows 11 Pro selection for the reference build host.
- Native 26H2 support and eligible 24H2-to-26H2 enablement through Microsoft's KB5121794, with post-DISM offline CBS package-state verification.
- 7-Zip source ISO extraction without Mount-DiskImage.
- Direct DISM metadata checks for every image index, working WIM and final ESD.
- One offline Appx/capability/legacy-feature cleanup path, including optional language companion FODs when configured.
- WinRE removal and no-Recovery disk layout by default.
- DISM StartComponentCleanup / ResetBase by default.
- Recovery-compressed one-image install.esd.
- A Setup boot-image optimizer that exports the actual Windows Setup WinPE index to a single-index, maximum-compressed, bootable boot.wim and replaces the stock image only when the validated candidate is smaller.
- Default omission of the local .NET Framework 3.5 CAB source from media only when the files match the known NetFx3 package pattern; the NetFx3 Windows feature remains available online.
- A build report with source install image, final ESD, boot.wim before/after/saved bytes, NetFx3 source bytes omitted, other Setup payload, largest 25 Setup files, top-level directory sizes, final ISO size and SHA-256.
- A single config-driven one-click build profile; the builder refuses to overwrite an existing ISO.
- First-boot minimum edition-aware diagnostics, optional log/dump limits, CEIP task suppression, UAC prompt suppression with LUA retained, CompactOS, Store/Defender/Firewall/SmartScreen/Update retention, REA Installer, driver workflow and diagnostics.

## Reference hardware

Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / NVIDIA RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.

## Important trade-offs

- Windows 11 Pro cannot set diagnostic data to fully off through the documented policy; REA uses Required diagnostic data, limits optional logs/dumps, and disables only optional CEIP scheduled tasks. The core diagnostic service is retained.
- UAC/LUA remains enabled but administrator elevation consent prompts are suppressed; administrator applications can elevate without the usual consent dialog.
- ResetBase makes already-superseded updates non-uninstallable; future cumulative updates remain supported.
- WinRE and the Recovery partition are omitted by design.
- Optional speech/OCR/handwriting/text-to-speech companion capabilities are removed when installed and may need to be restored from Windows Update for those functions.
- The local NetFx3 CAB source is omitted from the ISO; the optional feature remains installable from Windows Update.
- CompactOS reduces installed C: usage after first boot; it does not promise an FPS or latency gain.
- No HPET, timer-resolution, CPU/IRQ-affinity, core-parking, interrupt-moderation or arbitrary service-disable tweaks are applied without measurements.

## Validation state

- scripts/Test-Source.ps1 checks config JSON, required file paths, exactly one offline optimizer call, exactly one boot.wim optimizer call, one build-report block, early ISO/report collision guards, boot.wim verification contract, optional NetFx3 source handling, telemetry settings and PowerShell syntax.
- A Windows GitHub Actions workflow runs source validation on pushes and pull requests. Run #50 for commit `fe70038` was checked; GitHub marked the job failed before runner allocation (`runner_id: 0`, zero steps, and no downloadable logs/artifacts). This does not establish whether PowerShell parsing passed or failed, so CI is not marked green.
- This authoring environment cannot run Windows PowerShell, DISM, Windows Setup or oscdimg. No Windows build, install, Store/Update or performance result is claimed here.

## Not yet produced or measured

- A bootable ISO built from the 0.4.1 MAX LEAN source.
- Actual boot.wim reduction and NetFx3 payload savings on the creator's ISO.
- Final ISO size and ESD/boot.wim/remaining Setup-file size breakdown.
- Installed C: footprint after updates/drivers and after CompactOS.
- Idle RAM, DPC/ISR, FPS, frametime and input-latency results on the creator's physical hardware.

The previous 5.53 GB ISO was created before this repaired builder and targeted media reductions. Do not treat it as the 0.4.1 output. The next valid build must produce its matching `<ISO adı>.BuildReport.json` and a SHA-256; only those measurements establish the new ISO size.
