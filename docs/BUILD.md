# Building a REA ISO

## Target and source media

- Target: Windows 11 26H2 x64, one image only.
- Size objective: 2.75 GB, with an accepted measurement band of 2.5–3.0 GB. This is a target, not a guaranteed output; the final size must be confirmed from a native Windows build report.
- Native 26H2 (build family 26300) media is accepted directly.
- Windows 11 24H2 x64 media on build 26100.9546 or later is accepted and upgraded offline with Microsoft's KB5121794 enablement package.
- The wizard matches the image to the edition installed on the build host. The reference build host is Professional, so the expected source image is Windows 11 Pro.
- Use original Microsoft Windows installation media and a valid license for the selected edition.

## Build host

Requirements: Windows 11 x64, elevated PowerShell, DISM PowerShell module, ADK Deployment Tools (oscdimg.exe), 45 GB free before source extraction, and 30 GB free after extraction. The build does not require Mount-DiskImage or the Windows virtual-disk provider.

The one-click launcher installs the official Microsoft ADK Deployment Tools component if oscdimg.exe is missing. The source-media helper installs 7-Zip only when absent, verifies its pinned SHA-256, and extracts the ISO to the REA workspace.

## Build steps

The one-click wizard reads its fixed MAX LEAN defaults from config/rea.json. It does not expose a collection of optional performance switches; the profile stays consistent across builds. Existing output ISOs and matching reports are never overwritten; collisions are rejected before extraction or image servicing.

The one-click wizard:

1. Checks for ADK Deployment Tools and reads the build-host Windows EditionID from the registry.
2. Automatically uses Desktop\Windows.iso when present.
3. Extracts the source ISO through 7-Zip without mounting it, into a source-hash-specific `SourceMedia-<SHA256-prefix>` folder. Reuses a matching REA-owned extraction; refuses to delete unmarked or invalid folders.
4. Reads every image index through DISM /Get-WimInfo and verifies the architecture, edition and version.
5. Selects exactly one x64 image matching the installed Windows edition.
6. Accepts native 26H2 or eligible 24H2 (26100.9546+) sources. For 24H2, downloads Microsoft's current x64 KB5121794 MSU and applies it to the mounted working WIM through offline DISM /Add-Package. Servicing applicability and signature checks are not bypassed. After DISM returns success, REA queries the offline image's CBS package inventory and requires KB5121794 to be registered as Installed, Install Pending or Staged before continuing.
7. Runs Optimize-REA-Image.ps1: removes curated consumer Appx packages, selected installed optional capabilities (language companions, East Asian font FODs, and Windows Hello Face when present), selected non-inbox/non-boot-critical third-party drivers for modem, WIA/image, infrared, floppy and biometric device classes, and legacy optional features; removes WinRE; and runs DISM /StartComponentCleanup /ResetBase by default.
8. Exports exactly one recovery-compressed install.esd.
9. Rebuilds sources\boot.wim from the actual Windows Setup WinPE index into a one-index, maximum-compressed, bootable WIM. It verifies name, architecture, version, image count, boot index and integrity; the original boot.wim is retained if the candidate is not strictly smaller.
10. Removes only recognized .NET Framework 3.5 on-demand CAB files from sources\sxs. Unrelated files are preserved even when mixed into the same folder; the remaining SxS file count and bytes are reported. The NetFx3 optional feature itself remains in Windows and can be acquired later through Windows Update.
11. When the selected Windows image reports exactly one language and the configured policy is single-language, examines `sources\\langpacks` CABs. It removes only CABs whose locale is identifiable in the filename or language subfolder and differs from the image language. The removed relative paths are listed in the build report. Unknown CABs and sources with multiple/ambiguous image languages are preserved and counted. After any CAB removal, DISM `/Gen-LangINI` regenerates `sources\\lang.ini`; the build stops if regeneration fails or the file is missing.
12. Removes only the exact Japanese, Simplified Chinese, Traditional Chinese and Korean boot-font files from the Setup and EFI boot-font folders when present. Latin/Turkish boot fonts remain; every removed path and byte count is recorded.
13. Adds C:\rea-installer and first-boot configuration through Windows Setup's sources\$OEM$ mechanism.
14. Creates the UEFI-bootable UDF 1.02 ISO with oscdimg duplicate-file optimization (`-o`, compatible with `-u2`) and writes to a unique temporary ISO first; it publishes the final filename only after mastering succeeds. It writes one report named `<ISO adı>.BuildReport.json` beside it. The report records the final ISO size against staged file bytes.

If `Build-REA.ps1` successfully publishes the ISO but fails only while calculating/reporting the final byte-size gap (for example because an Int32 overload is selected for a multi-gigabyte value), keep the existing ISO and staging workspace. After updating the scripts, run `Finalize-REA-ISO.ps1` with `-UseExistingIso`, the same source ISO, and the exact published output ISO path. This computes the missing BuildReport from the existing ISO and matching manifest without rerunning DISM or oscdimg. It refuses to overwrite an existing report.

If the DISM work and staging completed but ISO mastering failed, do not repeat the full build immediately. The validated staging folder is retained. Run `scripts\\Finalize-REA-ISO.ps1` as Administrator with the same source ISO and a new output filename; it finds the latest matching source-hash workspace, validates its ownership marker and build manifest, then creates the ISO without repeating DISM servicing. Byte totals and target-gap calculations use 64-bit arithmetic to support large multi-gigabyte images. Its report lists any original runtime values that were not persisted in `ReportUnavailableFields`.

## MAX LEAN image cleanup

The optimizer removes curated consumer Appx packages, including Photos, Calculator, Notepad, Snipping Tool, Paint, OneDrive package remnants, Widgets/Web Experience and Copilot where provisioned; Store, App Installer/WinGet, WebView2 and shared frameworks are kept. DISM `/Optimize-ProvisionedAppxPackages` then hard-links identical payloads among retained provisioned packages, with success and exit code recorded. Selected capabilities are removed when installed: Quick Assist, Steps Recorder, Math Recognizer, XPS Viewer, Work Folders, OpenSSH Client, PowerShell ISE, OneSync, speech/OCR/handwriting/text-to-speech companions, East Asian font FODs (`Jpan`, `Kore`, `Hans`, `Hant`) and Windows Hello Face. `Language.Basic` is removed only for explicitly identified non-primary locales and after dependent capabilities; the Turkish/Latin base language and Latin fonts remain. The Setup/EFI boot-font cleanup removes only the four known CJK font files from both boot-font directories and records the removed paths/bytes.

The legacy-driver pass inventories DISM driver packages and removes only third-party `oem*.inf` packages in the modem, image/WIA, infrared, floppy or biometric classes when they are not inbox and not boot-critical. Inbox drivers and boot-critical packages are retained and listed in the build report. Chipset, NVIDIA display, audio, Ethernet/Wi-Fi/Bluetooth, USB, NVMe/storage and other driver classes are not targeted. First boot disables biometric authentication and the WIA (`stisvc`), infrared (`irmon`) and floppy (`flpydisk`) services when present; it hides Notification Center and the Windows Features/Optional Features UI. Hiding the UI does not remove the underlying Windows servicing engine. OneSync removal disables synchronization for legacy UWP Mail/Calendar/People apps.

The profile keeps Microsoft Store, App Installer/WinGet, Defender, Firewall, SmartScreen, Windows Update, WebView2, common frameworks, printing, media playback, .NET Framework 3.5, Hyper-V/VBS, networking, audio, USB, storage and the system pagefile. Windows Hello Face capability removal uses a `Hello.Face` prefix match so version-suffixed capability identifiers are covered when present. Optional language companion capabilities can be re-added through Windows Update if later required.

ResetBase is enabled by default. This removes superseded component versions from the offline image; those superseded update packages can no longer be uninstalled. Future cumulative updates remain installable. The one-click MAX LEAN profile uses ResetBase consistently; there is no alternate rollback-preservation switch in this build. Existing superseded packages cannot be uninstalled afterwards, but future cumulative updates remain supported.

## Build report and size accounting

The previous source-only REA build measured `install.esd` at 4,872,519,970 bytes and the finished ISO at 5,793,789,952 bytes. That build predates the current removal profile. The former 1.17 GB stretch target has been retired. The new objective is 2.75 GB, with an accepted range of 2.5–3.0 GB. This remains an engineering target rather than a result: only a fresh native build using the updated component-removal profile can confirm whether the range is achievable while retaining Defender, Windows Update, Store, WebView2, core frameworks, gaming services and required drivers. The ESD already uses Setup-compatible solid LZMS compression; Rust may automate inventory and validation but cannot turn an arbitrary zstd/zip archive into a Setup-readable ESD.

The matching `<ISO adı>.BuildReport.json` records:
- Source ISO SHA-256, extracted source-media file count/bytes, original `install.wim`/`install.esd` and `boot.wim` bytes, `sources\\sxs` and `sources\\langpacks` counts/bytes, 100 largest original source files, and top-level source directory totals
- Selected edition, image index, base image version, 26H2 enablement package and package SHA-256
- Removed provisioned apps, capabilities, optional features and third-party legacy drivers; preserved inbox/boot-critical driver inventory; East Asian boot-font paths/bytes; post-install policy state; and AppX optimization success/exit status
- ResetBase state and WinRE state
- Final install.esd bytes
- boot.wim bytes before/after, saved bytes, and whether a one-image Setup export was smaller
- Local NetFx3 CAB files omitted, exact bytes saved, unrelated SxS files preserved, and remaining SxS payload file count/bytes (the OS optional feature is not removed)
- Selected image language metadata, primary-language decision/status, list/count/bytes of non-primary CABs removed, unclassified CAB count preserved, remaining `sources\\langpacks` file count/bytes, and whether DISM regenerated `sources\\lang.ini`
- Other Setup file bytes, the 100 largest files by path/size, top-level directory totals, and actual WinRE bytes removed
- Total staged-media bytes and source-to-staged media reduction (negative means extra setup payload was added)
- Final ISO bytes and SHA-256, the 2.75 GB objective, accepted 2.5–3.0 GB range, exact target gap, and whether the result falls within the accepted range

Use this breakdown to identify the remaining size. A single-edition image alone does not guarantee a small ISO: boot.wim and required Setup files remain part of installation media. Each build uses a new unique `REA-Build-*` workspace and requires at least 30 GB free space before DISM servicing; prior work folders are not deleted automatically.

## No-Recovery installation layout

WinRE is removed from the image. To omit a Recovery partition, boot the ISO and press Shift+F10 in Windows Setup. Run diskpart, then list volume, then exit to identify the ISO drive letter. Run <ISO-LETTER>:\Prepare-REA-Disk.cmd. The tool lists disks, displays the selected disk details, and requires typing ERASE DISK plus the selected disk number before wiping. It creates EFI + MSR + Windows only. This destroys all data on the selected disk; verify the disk model and capacity carefully. After it finishes, return to Setup and select the REA-Windows partition.

## First boot

The generated autounattend.xml runs the post-install script in the Windows specialize pass. SetupComplete.cmd remains as a fallback. The script:
- sets the computer name to rea;
- suppresses administrator UAC consent prompts while keeping EnableLUA enabled (administrator applications can elevate without the usual consent dialog);
- disables OneDrive synchronization and removes the client;
- sets diagnostic data to the minimum supported by the installed edition (Windows Pro remains at Required diagnostic data); disables optional diagnostic log collection, limits dump collection to kernel mini/user-mode triage dumps, suppresses feedback prompts, tailored experiences and advertising ID;
- disables only optional CEIP scheduled tasks when present; keeps the Connected User Experiences/Telemetry service and Windows Error Reporting intact;
- disables hibernation and local System Restore;
- enables CompactOS;
- disables biometric authentication and the WIA, infrared and floppy services when present; hides Notification Center and the Optional Features/Windows Features UI while retaining Windows Update and DISM servicing;
- retains Defender, Firewall, SmartScreen and Windows Update;
- keeps Defender real-time protection, Firewall and SmartScreen enabled;
- creates desktop and Start Menu shortcuts to REA Installer.

Microsoft Store, App Installer, Windows Update, WebView2, required frameworks and the system pagefile remain. Windows Pro does not support a true diagnostic-data-off setting: REA uses Required diagnostic data and separately limits optional logs/dumps. The diagnostic service is not disabled.

## Latency diagnostics

The REA Installer Diagnostics profile includes PresentMon and offers Windows Performance Toolkit (WPA) as an optional Microsoft-signed ADK component. WPA is not embedded in the base Windows image. Capture ETL traces with Windows Performance Recorder, then inspect DPC/ISR and CPU scheduling in WPA.

## Storage policy

CompactOS is enabled after installation to reduce installed C: usage; it does not reduce ISO size. On this NVMe/7800X3D system it is a storage trade-off, not a promised FPS or latency improvement. Full LZX compression of Windows/Program Files is not enabled by default because additional decompression work can affect file-read and game-loading performance.

## Official technical references

- Windows 11 26H2 enablement package KB5121794: https://support.microsoft.com/en-us/servicing/os/windows-11/2026/09/kb5121794-feature-update-to-windows-11-version-26h2
- DISM operating-system package servicing: https://learn.microsoft.com/windows-hardware/manufacture/desktop/dism-operating-system-package-servicing-command-line-options
- WinSxS cleanup and ResetBase: https://learn.microsoft.com/windows-hardware/manufacture/desktop/clean-up-the-winsxs-folder
- Windows ADK installation: https://learn.microsoft.com/windows-hardware/get-started/adk-install
- Windows diagnostic-data policy (edition support, optional logs and dumps): https://learn.microsoft.com/windows/client-management/mdm/policy-csp-system
- User Account Control policy settings: https://learn.microsoft.com/en-us/windows/security/application-security/application-control/user-account-control/settings-and-configuration
