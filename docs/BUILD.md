# Building a REA ISO

## Target

- Windows 11 version 26H2 x64 (OS build family 26300).
- The wizard matches the source image edition to the Windows edition currently installed on the build PC. This avoids accidentally producing Pro when the device has Home, or Enterprise when the device has a Pro entitlement.
- Use an original Microsoft multi-edition ISO from https://www.microsoft.com/software-download/windows11. The source image must include the same edition and 26H2 x64 build family.

## Build host

The builder requires a Windows 11 x64 host, elevated PowerShell, DISM PowerShell module, ADK Deployment Tools (`oscdimg.exe`), 45 GB free space before extraction, and 30 GB free space after extraction. The builder does not require the Windows virtual-disk provider or `Mount-DiskImage`.

Run `scripts/Start-Build-REA.cmd`. If Oscdimg is missing, the launcher invokes `Install-REA-BuildHost.ps1`, which downloads the official ADK setup bootstrapper, verifies its Microsoft Authenticode signature, and installs only `OptionId.DeploymentTools`. Microsoft documents the Deployment Tools feature-selection syntax; no WinPE add-on is needed just to obtain Oscdimg.

The ISO extractor downloads the official 7-Zip 26.06 x64 installer only when 7z.exe is absent, verifies its SHA-256 before installation, and uses it to extract the ISO. This avoids the virtual-disk provider error on stripped Windows images.

Current recommended ADK for 26H2: **10.1.26100.9457 (September 2026)**. Do not use the 10.1.28000.3481 package intended for 26H1 only.

## Build steps

The one-click wizard:
1. Checks for the ADK Deployment Tools.
2. Detects the current build-host Windows edition.
3. Verifies/installs 7-Zip using a pinned SHA-256, extracts the selected ISO to the REA build workspace without mounting it, and lists its images.
4. Selects the matching x64 edition (including supported N / Single Language variants).
5. Verifies the source image is Windows 11 26H2, build family 26300.
6. Exports one selected image to a working WIM, removes curated consumer packages and optional capabilities, removes WinRE, cleans the component store, and exports a recovery-compressed ESD.
7. Adds the `C:\rea-installer` payload through Windows Setup's `sources\$OEM$` mechanism.
8. Creates a UEFI-bootable ISO and writes `REA-BuildReport.json` beside it with source/output SHA-256 and exact output size.

## No-Recovery installation layout

WinRE is removed from the image. To omit a Recovery partition, boot the ISO and press Shift+F10 in Windows Setup. Run `diskpart`, then `list volume`, then `exit` to identify the ISO's drive letter. Run `<ISO-LETTER>:\Prepare-REA-Disk.cmd`. It lists disks, displays the selected disk details, and requires typing `ERASE DISK` plus the selected disk number before wiping. It creates EFI + MSR + Windows only. This destroys all data on the selected disk; verify the model and capacity carefully. After it finishes, return to Setup and select the `REA-Windows` partition.

## First boot

The generated `autounattend.xml` runs the post-install script in the Windows `specialize` pass. `SetupComplete.cmd` is retained as a fallback. This matters because Microsoft documents that SetupComplete may be skipped when OEM product keys are used on Home/Pro installs. The script:
- suppresses administrator UAC consent prompts while keeping EnableLUA enabled;
- removes OneDrive and attempts to remove Edge only when a separate WebView2 runtime is confirmed;
- disables hibernation and local System Restore;
- applies the minimum diagnostic-data policy allowed by the selected edition and disables the Windows advertising ID;
- enables CompactOS;
- creates desktop and Start Menu shortcuts to REA Installer.

Microsoft Store, App Installer, Defender, Firewall, SmartScreen, Windows Update, WebView2, runtime frameworks and pagefile remain.

## Latency diagnostics (optional)

The REA Installer Diagnostics profile installs PresentMon and offers Windows Performance Toolkit (WPA) as an optional Microsoft-signed ADK component. The base Windows image does not include WPA, so it does not consume C: space or background memory unless selected. `Capture-Latency.ps1` uses Windows Performance Recorder to create ETL traces; open those traces in Windows Performance Analyzer to inspect DPC/ISR, CPU scheduling and system activity.

## Compact storage policy

CompactOS is enabled by default to reduce the installed Windows footprint. Full LZX compression of Windows / Program Files / ProgramData remains opt-in through `Compact-REA.ps1 -EnableLzxCore`, because it can increase CPU work and affect file-read latency. The ISO and C: footprints are reported exactly after building; no fixed 2–3 GB claim is made in advance.

## Licensing

Use an ISO containing the edition the PC is licensed to run. Microsoft Windows 11 Enterprise Evaluation is a 90-day evaluation, not a permanent substitute for a valid Enterprise license.

## 7-Zip path-resolution correction (0.2.7)

The source-media helper explicitly wraps filtered candidate paths in arrays before reading the first entry. PowerShell can unwrap a one-item pipeline into a scalar string; applying `[0]` to that scalar returns its first character rather than the executable path. This was the cause of the observed `resolved path: C` error. The corrected helper returns a typed string and the local source validator checks both path-resolution branches.

## Direct ESD metadata handling

Some Media Creation Tool ESDs return the edition name and index through the DISM PowerShell cmdlet but leave its Architecture and Version properties blank. REA therefore uses `Get-REAImageMetadata.ps1` to run `dism.exe /English /Get-WimInfo` for each index. The wizard, preflight, builder and final ESD check all use this direct DISM output rather than filtering on blank PowerShell object fields.
