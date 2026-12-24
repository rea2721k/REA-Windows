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

Use the Enterprise x64 image index shown by DISM. The builder copies Windows Setup media, exports the selected Enterprise x64 image to a single-index working WIM using DISM, verifies the selected image version, removes the curated provisioned consumer-app set and unused optional capabilities, removes the WinRE image, applies component cleanup, exports and verifies a Recovery-compressed ESD using DISM, injects the REA Installer under the Windows Setup $OEM$ mechanism, and creates a UEFI-bootable ISO with ADK oscdimg.

## No-Recovery partition layout

WinRE is removed from the image. To omit a recovery partition, boot the ISO, press Shift+F10 in Windows Setup, and run `Prepare-REA-Disk.cmd` from the ISO root. The script displays the selected disk model/capacity and requires typing `ERASE DISK` plus the disk number before it wipes anything. It creates EFI + MSR + Windows only; no Recovery partition. This is destructive, so verify the target disk carefully. EFI and MSR remain required.

## After installation

- C:\rea-installer\Start-REA-Installer.cmd launches the application / driver / audit center.
- A desktop shortcut is created by SetupComplete.
- Verify Store, Defender, Firewall, SmartScreen, Windows Update and WebView2 before daily use.
- Run the System Audit before and after installing drivers.
- Run `Compact-REA.ps1 -AnalyzeOnly` first. Test `-EnableCompactOS` separately, then `-EnableLzxCore` only as an opt-in experiment. It compresses Windows, Program Files, Program Files (x86), and ProgramData with LZX. Compare C: use, CPU overhead, loading, p95/p99 frametime, 1% lows, and input latency over at least five identical runs. Keep LZX only if performance does not regress.

## Known limitations

- Edge browser removal is best-effort; WebView2 is retained.
- Driver pages are opened from official vendors; download the exact package for the detected hardware. Extracted INF packages can be staged with PnPUtil.
- WinRE and local recovery are intentionally omitted.
- No ISO size, C: footprint, or idle-RAM target is claimed until a real build and hardware validation complete.
