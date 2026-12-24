[CmdletBinding()]
param(
  [string]$SourceIso,
  [string]$WorkRoot = (Join-Path $PSScriptRoot '..\work')
)
$ErrorActionPreference='Stop'
function Test-Admin {
  $p=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
Write-Host 'REA Build Host Preflight' -ForegroundColor Cyan
Write-Host "OS: $([Environment]::OSVersion.VersionString)"
if($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows){throw 'Run this tool on Windows.'}
if(-not (Test-Admin)){throw 'Open Windows PowerShell as Administrator.'}
try {Import-Module Dism -ErrorAction Stop} catch {throw 'DISM PowerShell module is missing. Install Windows ADK Deployment Tools.'}
if(-not (Get-Command Get-WindowsImage -ErrorAction SilentlyContinue)){throw 'Get-WindowsImage is unavailable after importing the DISM module.'}
if(-not (Get-Command Mount-DiskImage -ErrorAction SilentlyContinue)){throw 'Storage module / Mount-DiskImage is missing.'}
$adkKey='HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots'
$adk=Get-ItemProperty $adkKey -ErrorAction SilentlyContinue
$oscdimg=(Get-Command oscdimg.exe -ErrorAction SilentlyContinue).Source
if(-not $oscdimg){
  $kitsRoot=if($adk.KitsRoot10){$adk.KitsRoot10}else{'C:\Program Files (x86)\Windows Kits\10\'}
  $candidate=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe'
  if(Test-Path $candidate){
    $env:Path=(Split-Path $candidate -Parent)+';'+$env:Path
    $oscdimg=$candidate
  }
}
if(-not $oscdimg){throw 'oscdimg.exe missing. Install Windows ADK 10.1.26100.9457 Deployment Tools.'}
if($adk.KitsRoot10){Write-Host "Windows Kits: $($adk.KitsRoot10)" -ForegroundColor Green}
$oscdimgVersion=(Get-Item $oscdimg).VersionInfo.ProductVersion
Write-Host "Oscdimg: $oscdimg | Version: $oscdimgVersion" -ForegroundColor Green
$workFull=[IO.Path]::GetFullPath($WorkRoot)
$workDrive=[IO.Path]::GetPathRoot($workFull)
$driveLetter=$workDrive.TrimEnd('\').TrimEnd(':')
$volume=Get-Volume -DriveLetter $driveLetter -ErrorAction Stop
$freeGB=[math]::Round($volume.SizeRemaining/1GB,1)
Write-Host "Build volume: $workDrive | Free: $freeGB GB"
if($freeGB -lt 45){throw 'At least 45 GB free space is recommended for WIM/ESD staging and ISO generation.'}
if($SourceIso){
  if(-not (Test-Path $SourceIso -PathType Leaf)){throw "Source ISO not found: $SourceIso"}
  $hash=Get-FileHash $SourceIso -Algorithm SHA256
  Write-Host "Source ISO SHA256: $($hash.Hash)" -ForegroundColor Green
  $mount=Mount-DiskImage -ImagePath (Resolve-Path $SourceIso).Path -PassThru
  try {
    $letter=($mount | Get-Volume).DriveLetter
    $root=('{0}:\' -f $letter)
    $install=Join-Path $root 'sources\install.wim'
    if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
    if(-not (Test-Path $install)){throw 'No install.wim or install.esd found in source ISO.'}
    $sourceImages=@(Get-WindowsImage -ImagePath $install)
    $sourceImages | Format-Table ImageIndex,ImageName,Architecture,Version -AutoSize
    $valid26H2=@($sourceImages | Where-Object {$_.Architecture -in @('x64',9) -and $_.Version -match '^10\.0\.26300(\.|$)'})
    if($valid26H2.Count -eq 0){throw 'Selected ISO does not contain Windows 11 26H2 x64 images (build family 26300).'}
  } finally {Dismount-DiskImage -ImagePath (Resolve-Path $SourceIso).Path | Out-Null}
}
Write-Host 'Preflight passed. You can run Build-REA.ps1 with the selected x64 image index matching the installed Windows edition.' -ForegroundColor Green
