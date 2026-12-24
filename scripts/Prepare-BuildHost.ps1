[CmdletBinding()]
param(
  [Parameter(Mandatory=$true)][string]$SourceIso,
  [string]$SourceMediaPath,
  [string]$WorkRoot = (Join-Path $PSScriptRoot '..\work')
)
$ErrorActionPreference='Stop'

function Test-REAAdmin {
  $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
  $principal=New-Object Security.Principal.WindowsPrincipal($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

Write-Host 'REA Build Host Preflight' -ForegroundColor Cyan
Write-Host "OS: $([Environment]::OSVersion.VersionString)"
if($PSVersionTable.PSEdition -eq 'Core' -and -not $IsWindows){throw 'Run this tool on Windows.'}
if(-not (Test-REAAdmin)){throw 'Open PowerShell as Administrator.'}
if(-not (Test-Path -LiteralPath $SourceIso -PathType Leaf)){throw "Source ISO not found: $SourceIso"}

try {Import-Module Dism -ErrorAction Stop} catch {throw 'DISM PowerShell module is missing. Install Windows ADK Deployment Tools.'}
$imageMetadataScript=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $imageMetadataScript)){throw "REA image metadata helper is missing: $imageMetadataScript"}
. $imageMetadataScript
if(-not (Get-Command Get-WindowsImage -ErrorAction SilentlyContinue)){throw 'Get-WindowsImage is unavailable after importing the DISM module.'}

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
$driveInfo=[System.IO.DriveInfo]::new($workDrive)
if(-not $driveInfo.IsReady){throw "Build work drive is not ready: $workDrive"}
$freeGB=[math]::Round($driveInfo.AvailableFreeSpace/1GB,1)
Write-Host "Build volume: $workDrive | Free after source extraction: $freeGB GB"
if($freeGB -lt 30){throw 'At least 30 GB free space is required after the source ISO has been extracted. Free more disk space and retry.'}

$sourceHash=(Get-FileHash -LiteralPath $SourceIso -Algorithm SHA256).Hash
Write-Host "Source ISO SHA256: $sourceHash" -ForegroundColor Green

if(-not $SourceMediaPath){
  $SourceMediaPath=Join-Path $workFull 'SourceMedia'
  $helper=Join-Path $PSScriptRoot 'Prepare-REA-SourceMedia.ps1'
  if(-not (Test-Path -LiteralPath $helper)){throw "ISO extraction helper missing: $helper"}
  & $helper -SourceIso $SourceIso -DestinationPath $SourceMediaPath | Out-Null
}
$SourceMediaPath=[IO.Path]::GetFullPath($SourceMediaPath)
$install=Join-Path $SourceMediaPath 'sources\install.wim'
if(-not (Test-Path -LiteralPath $install)){$install=Join-Path $SourceMediaPath 'sources\install.esd'}
if(-not (Test-Path -LiteralPath $install)){throw "Extracted installation image not found under $SourceMediaPath"}

$sourceImages=@(Get-WindowsImage -ImagePath $install -ErrorAction Stop)
Write-Host ("Verifying {0} image indexes directly with DISM..." -f $sourceImages.Count) -ForegroundColor Cyan
$valid26H2=@()
foreach($entry in $sourceImages){
  $metadata=Get-REAImageMetadata -ImagePath $install -Index ([int]$entry.ImageIndex)
  Write-Host ("Index {0}: {1} | {2} | {3}" -f $metadata.ImageIndex,$metadata.ImageName,$metadata.Architecture,$metadata.Version)
  $baseState=$null
  try {$baseState=Get-REA26H2BaseState -Version $metadata.Version} catch {}
  if($metadata.ImageName -like 'Windows 11*' -and
     $metadata.Architecture -match 'x64' -and
     $baseState){
    $metadata | Add-Member -NotePropertyName REABaseState -NotePropertyValue $baseState -Force
    $valid26H2+=$metadata
  }
}
if($valid26H2.Count -eq 0){throw 'Selected ISO has no eligible Windows 11 x64 image. REA accepts native 26H2 build 26300 or 24H2 build 26100.9546+ for offline KB5121794 enablement. The per-index DISM details above show the actual image architecture and version.'}

Write-Host 'Preflight passed. Source ISO will be read from extracted files; Mount-DiskImage is not required.' -ForegroundColor Green
