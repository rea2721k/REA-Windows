# REA MAX LEAN component policy

This document describes the default offline image profile and first-boot behavior for the REA reference system (Ryzen 7 7800X3D, RTX 3080, MSI MAG B650 Gaming Plus WiFi, 32 GB DDR5-6000, NVMe, 400 Hz DisplayPort).

## Retain

- Microsoft Store, Store licensing, AppX Deployment, App Installer and WinGet.
- Windows Update and the servicing stack.
- Microsoft Defender and real-time protection, Windows Firewall, SmartScreen.
- WebView2 Runtime, VCLibs, .NET Native, UI.Xaml and other Store/application frameworks.
- Core networking, audio, USB, NVMe/storage, Plug and Play, driver store and system services.
- Printing, media playback and .NET Framework 3.5.
- Hyper-V/VBS platform components; do not change VBS/Memory Integrity without a separate hardware-specific decision.
- System-managed pagefile.

## Remove from the base image

- OneDrive client and synchronization integration, including either `Microsoft.OneDrive` or `Microsoft.OneDriveSync` provisioned package identity when present. The offline optimizer also removes only the standalone `Windows\System32\OneDriveSetup.exe` and `Windows\SysWOW64\OneDriveSetup.exe` bootstrapper files when present; it records their SHA-256 and logical file lengths. It does not remove CloudFiles, user-profile data, migration metadata, or WinSxS servicing content.
- Copilot and Windows Widgets / consumer content surface.
- Windows Hello for Business provisioning is disabled by the documented machine and user GPO policy (`SOFTWARE\\Policies\\Microsoft\\PassportForWork\\Enabled=0`) for the current administrator and Default user profile. Biometrics are disabled by policy and `WbioSrvc` is set to disabled in every boot-selectable offline SYSTEM control set. The optional Hello Face capability is removed when present. Only non-inbox, non-boot-critical OEM biometric drivers are removed; inbox and boot-critical drivers remain for servicing safety.
- WIA (`stisvc`), infrared (`irmon`) and floppy (`flpydisk`) services are disabled in every boot-selectable offline SYSTEM control set. New/retroactive device installation is blocked for biometric, infrared, floppy and modem setup classes through Device Installation Restrictions. The broad Image setup class is deliberately not blocked because it includes cameras and still-image capture devices; WIA is disabled by service and only non-inbox, non-boot-critical OEM Image drivers are eligible for removal. Inbox/boot-critical packages remain.
- Notification Center UI and Windows Features / Optional Features entry points are hidden or disabled by policy; the DISM and Windows Update servicing infrastructure is retained.
- East Asian font FODs and matching Setup/EFI boot fonts; retain Turkish/Latin fonts.
- Curated nonessential provisioned consumer Appx packages: Clipchamp, consumer news/weather/translation, Get Help/Started, OfficeHub, Solitaire, Sticky Notes, OneNote, People, Power Automate, Skype, To Do, Windows Alarms, Camera, Feedback Hub, Maps, Sound Recorder, Your Phone, Zune media apps, consumer Teams, Dev Home, 3D Viewer, Mixed Reality Portal, Print 3D, Photos, Calculator, Notepad, Snipping Tool, Paint, and selected Xbox overlays.
- After the curated removal pass, DISM `/Optimize-ProvisionedAppxPackages` hard-links identical files among the retained provisioned packages. This keeps Store and application frameworks while reducing duplicated package payloads where available.
- Xbox overlay packages only. Xbox identity provider and Gaming Services are intentionally retained for Store/Game Pass sign-in compatibility.
- Optional capabilities when present: Quick Assist, Steps Recorder, Math Recognizer, XPS Viewer, Work Folders client, OpenSSH client, PowerShell ISE, OneSync (Mail/Calendar/People sync), Internet Explorer, Windows OCR, Telnet Client, TFTP Client, Simple TCP/IP Services, ADAM Client content, Extended Wallpapers, and speech/OCR/handwriting/text-to-speech companion FODs. The selected primary language's `Language.Basic` capability is retained; `Language.Basic` is removed only for a locale explicitly identified as non-primary. Speech, handwriting, OCR and text-to-speech dependents are removed before secondary Basic packages to respect DISM dependency order. Font capabilities are preserved. Optional language companions can be restored from Windows Update when required.
- Legacy optional features when present: SMB1, Telnet, TFTP, Work Folders, PowerShell 2, Steps Recorder and XPS Viewer.
- WinRE image by default. The manual UEFI/GPT layout creates EFI + MSR + Windows only; no Recovery partition is created.
- Superseded component-store payloads with DISM StartComponentCleanup / ResetBase by default.

- Optional consumer utilities removed from the base image can be reinstalled from Microsoft Store. Removing OneSync also removes the old UWP Mail/Calendar/People synchronization engine; it is not needed by the retained Store, WinGet, security, driver or gaming platform.

## First-boot policies

- Computer name: rea.
- Administrator UAC consent prompts suppressed while EnableLUA stays enabled. This is intentionally convenient but weakens the elevation-consent boundary.
- OneDrive sync disabled and client removed. Both legacy and current provisioned package identities are covered. The offline optimizer removes only the standalone System32/SysWOW64 OneDrive setup bootstrapper files and records their SHA-256 and logical byte counts.
- Copilot/Widgets/consumer content disabled; Notification Center and Optional Features UI hidden by user and Settings-page policies. Windows Hello for Business provisioning and biometric sign-in are disabled for the computer, current administrator and new Default-profile users. WIA, infrared, floppy and biometric services are disabled offline; modem/IR/floppy/biometric device-class installs are blocked. Inbox drivers and the Image device class are preserved.
- Hibernation and local System Restore disabled.
- CompactOS enabled as a storage trade-off for the NVMe/7800X3D reference PC; it is not claimed to improve FPS or latency.
- Windows Pro diagnostic data set to Required (the lowest level supported on Pro); optional diagnostic log collection and full/heap dump collection are limited, feedback notifications and tailored experiences are disabled, and the advertising ID is disabled.
- Optional CEIP scheduled tasks are disabled when present. The Connected User Experiences/Telemetry service and Windows Error Reporting remain available; no unsupported 'telemetry completely off' claim is made.
- Defender real-time protection, Firewall and SmartScreen explicitly retained/enabled.
- Windows Update and Microsoft Store remain available.

## Do not blindly tweak

- SysMain, Windows Search, core scheduler, SMT, CPPC, timer resolution, HPET, interrupt moderation, core parking, CPU affinity, IRQ affinity or VBS/Memory Integrity.
- Do not disable Defender, Firewall, SmartScreen, Windows Update, AppX deployment, Store licensing or core networking to achieve a RAM/ISO target.
- Do not remove Store, ClipSVC, AppXSvc, InstallService, StateRepository, WebView2, VCLibs, .NET Native or UI.Xaml.
- Do not remove Xbox identity/sign-in packages while leaving the Store/Game Pass application dependencies in place.

## Component inventory

The offline optimizer records before/after inventories of provisioned Appx packages, installed capabilities, enabled optional features, installed CBS packages, Edge-related CBS/Appx package identities, legacy device-class drivers, and logical file sizes for WinSxS, WindowsApps, SystemApps, DriverStore, Windows fonts, Edge, WebView2 and OneDrive payload paths. WinSxS and SystemApps are traversed once each and grouped by immediate child folder; the largest 100 folders, file counts, logical bytes and enumeration-completeness/error counts are recorded for package-level review. When enabled, the offline Edge cleanup removes only the isolated `Program Files (x86)\\Microsoft\\Edge\\Application` and/or `Program Files\\Microsoft\\Edge\\Application` directories. It requires a separate WebView2 executable before removal and enumerates the Edge trees without following reparse points. Junction/symlink entries inside the allow-listed Edge directories are unlinked as links only; their destinations are not traversed or deleted. If ordinary file/directory deletion is denied, ownership and Administrators rights are repaired only on that exact allow-listed node, without recursive ACL changes or parent-tree changes. If an individual entry disappears between directory enumeration and attribute/size lookup, it is skipped and recorded; access-denied and other unexpected I/O errors are not suppressed. When a separate WebView2 executable is confirmed, it verifies Edge Application paths are absent after cleanup and verifies the previously present WebView2 executables remain. If no standalone WebView2 executable can be confirmed in the expected Application paths, the helper returns `SkippedWebView2NotConfirmed`, changes no Edge browser payload, and lets the rest of the build continue; the BuildReport records the status and reason. It does not delete EdgeUpdate, EdgeCore, WebView2, WinSxS, SystemApps or Setup/migration metadata. The report records removed Edge paths, file counts, logical bytes, unlinked reparse-point paths, volatile paths skipped during inventory and WebView2 retention state. OneDrive bootstrapper removals and offline service startup changes are likewise recorded. Optional removals are best-effort per item: failures to remove a provisioned Appx package, capability, eligible third-party legacy driver, optional feature, OneDrive setup payload or optional service policy are recorded in the BuildReport and do not stop later cleanup stages. Failure of `ResetBase` triggers a retry without `ResetBase`; if ordinary component cleanup also fails, the current component store is retained and build proceeds to image save/export validation. Inventory failures are reported as unavailable rather than being mistaken for successful removals. Mount/save integrity, final ESD identity/integrity validation and ISO mastering remain hard gates so a corrupt or mislabeled image is never published. Directory byte sums are logical file-length totals and may count hard links more than once; they are not guaranteed reclaimable bytes.

## Trade-offs

- UAC administrator consent is suppressed, but EnableLUA remains on. Administrator-launched applications can elevate without the normal consent prompt; this weakens a security boundary.
- WinRE and the Recovery partition are omitted. Keep a bootable Windows installation USB for repair/reinstallation.
- The stock Windows Setup `boot.wim` is rebuilt from its actual Setup WinPE index into a single-index, max-compressed bootable image only when the validated candidate is smaller.
- The local .NET Framework 3.5 CAB source is omitted from the ISO by default; the NetFx3 optional Windows feature remains available and can be installed through Windows Update. `config/rea.json` is the single profile source; there is no separate one-click payload switch.
- DISM ResetBase means already-superseded update packages cannot be uninstalled; future cumulative updates remain supported. The one-click profile is fixed rather than offering multiple rollback modes.
- CompactOS reduces installed C: usage after first boot; it does not reduce ISO size.
- Full LZX compression remains opt-in because decompression CPU work can affect file reads and game loading. Do not apply it to the Windows core by default.
- ISO and C: size targets are measured outputs, not promises. The build report separates install.esd, boot.wim, other Setup files, total staged media and final ISO size.
