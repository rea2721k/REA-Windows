# Component policy

## Keep
- Microsoft Store, Store licensing, AppX Deployment, App Installer / WinGet.
- Windows Update and servicing stack.
- Microsoft Defender, Windows Firewall, SmartScreen.
- WebView2 runtime, system frameworks and runtime dependencies.
- Core networking, audio, USB, storage and Plug and Play components.
- Pagefile; system-managed by default.

## Remove / disable
- OneDrive client and shell integration.
- Widgets / Windows Web Experience package.
- Copilot consumer surface.
- Nonessential provisioned consumer apps (curated list in Build-REA.ps1).
- Unused optional capabilities when present: Quick Assist, Steps Recorder, Math Recognizer, XPS Viewer, Work Folders client and OpenSSH client.
- Hibernation file; System Restore (user accepts no local restore points).
- WinRE image and recovery partition only when using the explicit no-recovery deployment layout.
- Edge browser best-effort, while retaining WebView2. Verify Store and apps before accepting build.

## Do not blindly tweak
- SysMain, Windows Search, core scheduler, SMT, CPPC, timer resolution, HPET, interrupt moderation, core parking, CPU affinity, VBS/Memory Integrity.
- Do not disable Defender, Firewall, SmartScreen or Windows Update to achieve a RAM/ISO target.
- Do not remove Store, ClipSVC, AppXSvc, InstallService, StateRepository, WebView2 or runtime frameworks.

## Trade-offs
- UAC administrator consent is suppressed, but EnableLUA remains on. An admin-launched malicious process can elevate without a consent prompt.
- Removing WinRE means Windows Advanced Startup local recovery is unavailable. Keep a tested bootable installation USB.
- DISM ResetBase makes existing update packages non-removable.
- Compact OS/LZX reduces disk use but must be performance-tested for the 7800X3D/RTX 3080 system.
