# REA validation status

## Current candidate milestone: 0.6.0 — mandatory-gate and size-accounting branch

Repository: `rea2721k/REA-Windows`  
Working branch: `fix/rea-0.4.2-build-output-guards`  
PR #2 remains open and Draft; it has not been merged.

### Current build policy

- Hard ISO publication maximum: **3,000,000,000 decimal bytes**. The configured target band is 2.5–3.0 decimal GB (2,500,000,000–3,000,000,000 bytes); GiB is display-only.
- If the candidate ISO exceeds 3 GB, the builder writes a failed-size report with candidate bytes, gap and per-group measurements, then refuses to publish the ISO. It does not remove mandatory Windows components to force the size target.
- `install.esd` is produced with DISM `/Export-Image /Compress:recovery /CheckIntegrity`.
- `/ResetBase` and `/StartComponentCleanup` are both prohibited. The component store, installed SSU/LCU packages and update rollback data are preserved without component-store cleanup.
- NetFx3 local source files remain included by default.
- WinRE removal is an explicitly measured optional group and is enabled in the current configuration. The report must state its actual ISO contribution and the loss of local WinRE recovery.
- Defender payload is always retained. `EnableDefender=true` is the default; `DefenderOption.UserCanOptOut=true` is an explicit configuration option that disables real-time monitoring only, not the Defender payload.
- Permitted cleanup groups are exactly: ConsumerApps, OneDrive, EdgeBrowser, EastAsianFonts, UnusedLanguages and WinRE. Driver packages, WIA/biometric/IR/floppy services, modem/image device classes and other hardware support are not removed by the current required profile.

### Mandatory offline and installed-system checks

Before final ESD export, `scripts/Test-REAOfflineRequirements.ps1` hard-fails if any required offline check fails:

- Installed Windows servicing-stack and cumulative-update packages, plus Windows Update service binaries.
- Provisioned Store, StorePurchaseApp and Desktop App Installer packages.
- WebView2 capability and a real `msedgewebview2.exe` runtime path.
- Code Integrity, Secure Kernel, TPM, UEFI Secure Boot boot files, WMI and core network/Wi-Fi/audio/Bluetooth binaries.
- Required Windows Update, AppX, Store, WMI, networking, Wi-Fi, audio and Bluetooth services are present and not disabled in every boot-selectable SYSTEM control set. Defender service is also gated when enabled.

After the OS is installed on the reference PC, `scripts/Test-REAInstalledSystem.ps1` validates the real hardware and runtime state: Win32_DeviceGuard/HVCI availability, TPM, UEFI Secure Boot, Store/App Installer/WinGet, WebView2, Defender real-time protection, service startup modes, PnP network/Wi-Fi/audio/Bluetooth devices and Windows Update Agent search. Use `-InstallAvailableUpdates` to download/install available updates and record result codes. This physical-system test has not yet been run on the user's PC.

### Exact removal-group size accounting

- Each image cleanup group is measured using consecutive one-index recovery-compressed ESD exports.
- Each checkpoint is placed into otherwise identical staged Setup/boot media and mastered as a temporary UDF 1.02 ISO with the same `oscdimg` flags as the final output. `ISOContributionBytes` is derived from actual ISO file-size deltas, not from logical directory totals.
- Setup-only payloads (CJK boot fonts and removed external language CABs) are restored one group at a time from the immutable source media, measured through another actual `oscdimg` output, and removed again before final mastering.
- The BuildReport records ESD delta, ISO before/after bytes, Setup-payload ISO delta, total contribution, method and final ISO/container measurements. Exactly six records are required even when a group's contribution is zero; the finalizer refuses a staged manifest missing a passed mandatory validation, Defender default-on/payload evidence, preserved component store or any of the six group records. Hard links and UDF deduplication are therefore measured by the generated ISO rather than estimated from directory listings.

### Physical low-latency measurement plan

The hardware-specific protocol and safe defaults are documented in [LOW-LATENCY-ENGINEERING-PLAN.md](LOW-LATENCY-ENGINEERING-PLAN.md). It uses WPR/WPA ETW DPC/ISR correlation, PresentMon/CapFrameX raw frame data, and direct input-to-photon instrumentation where supported. It explicitly rejects unmeasured HPET/timer/IRQ/MSI/core-affinity and network-registry tweak packs. No physical 7800X3D/RTX 3080 benchmark has been run yet.

### WebView2 / Edge reparse handling

- `scripts/Get-REAReparseInfo.ps1` reads the actual Windows reparse tag with `FSCTL_GET_REPARSE_POINT`.
- WOF-backed files (tag `0x80000017`) are treated as file payloads, including WebView2 runtime executables. Symbolic links and mount points are not traversed; unknown tags remain conservative and are recorded.
- Edge removal remains restricted to the two standalone Edge Application paths; WebView2 and EdgeUpdate stay outside the deletion allow-list.

### Latest CI validation

**CI #429 — 6/6 passed on PR head `7dcb57b45f6f9aeeb2e506782cca39ea63b0eb53`.** Run: https://github.com/rea2721k/REA-Windows/actions/runs/51946811105

CI #428 passed 6/6 on head `be07fc7b27738f1f14c231b5a5dcc0a7fbece502`: https://github.com/rea2721k/REA-Windows/actions/runs/51946756934

CI #427 passed 6/6 on head `87e4dc20ce152aaabe2c012dbb1e21976e74e906`: https://github.com/rea2721k/REA-Windows/actions/runs/51946662666

CI #425 passed 6/6 on head `1c4a0bbf8a359a7ecc5ffcd8d84d4e63ce1fb1bc`: https://github.com/rea2721k/REA-Windows/actions/runs/51946564199

Earlier CI #420 passed 6/6: https://github.com/rea2721k/REA-Windows/actions/runs/51945910278

Passed jobs:
1. Ubuntu JSON/source-contract/PowerShell syntax validation.
2. Windows offline SYSTEM-hive service test.
3. Windows Edge payload-removal boundary test.
4. Windows OneDrive ACL-recovery test.
5. Windows WOF/WebView2 component-inventory and reparse-tag test.
6. Windows mandatory offline component hard-gate test, including a negative cumulative-update fixture. Final source contracts also verify all six per-group selectors, OneDrive best-effort inventory recovery, finalizer manifest gates and PowerShell syntax for every script.

These are source and isolated Windows fixture tests. They do not mount the user's source ISO, perform a complete native DISM servicing build, create the release ISO, or prove installation compatibility on the physical 7800X3D/RTX 3080 system.

### Measurement pipeline regression fixed

The previous local candidate log stopped after the ConsumerApps checkpoint because the measurement helper's `Copy-Item` success output leaked into the PowerShell function return pipeline, turning the single measurement object into an `Object[]` and breaking byte-delta subtraction. `scripts/Build-REA.ps1` now pipes that copy to `Out-Null`, validates that the baseline and every removal-group checkpoint each return exactly one measurement object, and `scripts/Test-Source.ps1` contains regression assertions for both safeguards. CI #426 through #429 passed after these fixes. The complete native build must still be rerun to verify the fix against the real DISM/ADK environment.

### Native build status and measured baselines

- Previous R4 ISO: 5,671,196,672 bytes (5.282 GiB). It is retained as a baseline and is outside the 3 GB limit.
- Previous `REA-MAX-LEAN-26H2-FINAL.iso`: 6,737,063,936 bytes (6.274 GiB). This older candidate is larger than R4 and is not a current release artifact.
- Neither ISO was built from the current 0.6.0 branch head. They are historical measurements only.
- No new native 0.6.0 ISO or matching BuildReport has yet been produced. The user's local source ISO/build workspace is not attached to this GitHub/CI execution environment.

### Not yet validated on the user's physical PC

- Fresh ISO boot, OOBE and Windows installation.
- Windows Update cumulative update download/install and rollback behavior.
- Store sign-in, AppX package installation and WinGet usage.
- Defender real-time protection, WebView2-based apps and anti-cheat compatibility.
- AMD chipset, RTX 3080, LAN/Wi-Fi/Bluetooth/audio/USB/NVMe and 400 Hz display.
- WPR/ETW DPC/ISR traces, PresentMon/CapFrameX frametimes, 1%/0.1% lows and direct input-latency measurements.

A low ISO size, low idle RAM or a single VM screenshot is not a performance proof. The final REA release requires both the mandatory compatibility checks and repeatable real-hardware performance measurements.
