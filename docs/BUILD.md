# Building a REA ISO

## Host requirements

- A Windows 11 x64 build host.
- Run PowerShell as Administrator.
- Windows ADK Deployment Tools installed (requires oscdimg.exe).
- Original Microsoft Windows 11 Enterprise x64 ISO.
- At least 45 GB free space on the build volume.
- A valid Windows Enterprise license for the target installation.

## One-click build

Run scripts\Start-Build-REA.cmd as Administrator. Select the original ISO and output location. The wizard identifies Enterprise x64 image indexes and runs the host preflight before building.

## Command-line build

First inspect available image indexes:

    Get-WindowsImage -ImagePath 'D:\sources\install.wim' |
      Format-Table ImageIndex,ImageName,Architecture,Version

Then build:

    .\scripts\Build-REA.ps1 -SourceIso 'D:\ISO\Windows11-Enterprise-x64.iso' -ImageIndex 1 -OutputIso 'D:\Output\REA-Windows-preview.iso'

Use the Enterprise x64 image index shown by DISM. The builder copies Windows Setup media, exports the selected image to a working WIM, removes the curated provisioned consumer-app set and WinRE image, applies component cleanup, exports a Recovery-compressed ESD, injects the REA Installer under the Windows Setup $OEM$ mechanism, and creates a UEFI-bootable ISO with ADK oscdimg.

## No-Recovery partition layout

The image does not include WinRE. To omit a recovery partition, use the manual DiskPart layout under tools\REA-NoRecoveryLayout.txt during Setup. This is destructive and must be used only after confirming the target disk model and capacity. EFI and MSR partitions remain required.

## After installation

- C:\rea-installer\Start-REA-Installer.cmd launches the application / driver / audit center.
- A desktop shortcut is created by SetupComplete.
- Verify Store, Defender, Firewall, SmartScreen, Windows Update and WebView2 before daily use.
- Run the System Audit before and after installing drivers.
- Test compact/LZX mode separately; do not accept it until game frametime and input-latency results are compared.

## Known limitations

- Edge browser removal is best-effort; WebView2 is retained.
- Driver pages are opened from official vendors; download the exact package for the detected hardware. Extracted INF packages can be staged with PnPUtil.
- WinRE and local recovery are intentionally omitted.
- No ISO size, C: footprint, or idle-RAM target is claimed until a real build and hardware validation complete.
