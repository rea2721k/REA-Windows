# REA validation status

## Source project
- Main branch contains the image builder, 26H2 / edition-matched build wizard, signed Microsoft ADK Deployment Tools installer, first-boot specialize policy, fallback SetupComplete, no-Recovery disk preparation, REA Installer, app catalog, driver center, System Audit, WPR capture and optional WPA installer.
- Hardware profile: Ryzen 7 7800X3D / MSI MAG B650 Gaming Plus WiFi / RTX 3080 / 32 GB DDR5-6000 / NVMe / 400 Hz DisplayPort.
- App catalog includes Chrome, Steam, Discord, OBS, Stremio, EA app, Spotify, SteelSeries GG, FACEIT, WhatsApp Store search, Instagram Store search, runtimes, PresentMon and optional WPA.
- Microsoft Store, App Installer, Defender, Firewall, SmartScreen, Windows Update, WebView2 and pagefile are retained.
- CompactOS is enabled during first boot. Full LZX is optional and remains off by default.

## Remaining production prerequisites
- An original Microsoft Windows 11 x64 ISO containing the licensed edition: native 26H2 (build 26300), or 24H2 (build 26100.9546+) that can be enabled to 26H2 with KB5121794.
- A Windows 11 x64 build host with DISM/Storage modules and at least 45 GB free space. The launcher installs Microsoft ADK Deployment Tools if missing.

## Not yet produced in this environment
- A bootable REA ISO and its SHA-256 build report.
- Real post-install C: footprint and idle-RAM numbers.
- Hardware-specific DPC/ISR, FPS, frametime and input-latency measurements.

The GitHub project is prepared for the Windows build host. This Linux authoring environment cannot execute DISM, Windows Setup or oscdimg, and no original Microsoft ISO was provided here. Do not treat this source milestone as a completed or measured ISO release.


## 0.2.2 build wizard hotfix
- Replaced the corrupted edition-selection wizard with a clean single-copy script.
- Reads `EditionID` from the Windows servicing registry rather than calling `Get-WindowsEdition -Online` first.
- Prefills `Desktop\Windows.iso` when that file exists.
- Maps one matching edition, requires Windows 11 26H2 build family 26300, and writes a one-image output.
- Direct downloadable script provided because this GitHub repository is private and raw links may return 404 when opened without repository authentication.

## 0.2.3 auto-source wizard update
- If `Desktop\Windows.iso` exists, the wizard now uses that file directly and skips the redundant file-picker dialog.
- Adds visible source hash, ISO mount, DISM image enumeration, and image table output.
- Clarifies that `ProductName` can be a legacy registry label on customized systems; `EditionID` and the build number are used for selection/validation.

## 0.2.5 no-virtual-disk-provider hotfix
- Added `Prepare-REA-SourceMedia.ps1`: installs official 7-Zip 26.06 x64 only when missing, verifies its pinned SHA-256, and extracts the source ISO without the Windows virtual-disk provider.
- Wizard, preflight and DISM Builder now use the same extracted source folder.
- Removed all executable `Mount-DiskImage` calls from the ISO build path.
- Pre-extraction free-space requirement: 45 GB. Post-extraction staging requirement: 30 GB.
- This directly addresses HRESULT 0xC03A0014 from `Mount-DiskImage` on the stripped build host.

## 0.2.7 7-Zip path-resolution hotfix
- Root cause: PowerShell enumerated a one-result pipeline into a scalar string; indexing it with [0] returned only the first character of the path (C).
- Both discovered-install and newly-installed path candidate collections now use explicit array wrapping before filtering and indexing.
- Both return values are explicitly cast to string.
- Source validator checks the array-wrapping regression guard.
- Deliver the complete main-branch repository archive as one ZIP; do not ask the user to overwrite individual files.

## 0.2.8 DISM image metadata fix
- The source ISO extracted successfully and DISM listed four editions, but Get-WindowsImage returned blank Architecture and Version fields on the Media Creation Tool ESD.
- Added Get-REAImageMetadata.ps1, which queries each image index through dism.exe /English /Get-WimInfo and parses Name, Architecture, Version and Edition.
- The wizard, preflight and image builder now use that direct metadata for x64 / Windows 11 26H2 selection and final single-image validation.
- The 26H2 check remains based on image metadata 10.0.26300; Microsoft's release records identify 26H2 as build family 26300.

## 0.2.8 user-ISO metadata hotfix
- Root cause shown by the user's run: Get-WindowsImage enumerated the four editions but returned blank Architecture and Version fields, so the x64 filter rejected every image.
- The wizard now queries DISM directly for every ESD image index, verifies x64 and build family 26300, then applies the installed Professional edition matcher. In the displayed ISO, Windows 11 Pro is index 4.
- Preflight and Build-REA repeat the direct metadata checks on the selected source image, working WIM, and final one-image ESD.
- No change is made to the original Desktop Windows.iso.

## 0.2.9 24H2-to-26H2 enablement
- User's ISO contains Windows 11 Pro 10.0.26100.9549 (24H2), not native 26H2. This is not an architecture bug; the prior strict 26300 check correctly rejected a 24H2 image, but failed to offer the supported enablement path.
- Microsoft KB5121794 upgrades eligible 24H2/25H2 images to 26H2; prerequisite is KB5124010 build 26100.9546 or later. The user's 26100.9549 image satisfies it.
- Builder, Wizard and Preflight now accept either native 26H2 build 26300 or eligible 24H2 build 26100.9546+.
- Added Install-REA-26H2Enablement.ps1 to retrieve the x64 KB5121794 MSU from Microsoft's delivery CDN and add it to the mounted offline WIM with DISM. No /IgnoreCheck flag is used.
- Build manifest and report record the original base version and enablement package SHA-256.
- If DISM rejects the EKB or final image cannot be validated, the builder stops instead of labelling a 24H2 image as 26H2.
