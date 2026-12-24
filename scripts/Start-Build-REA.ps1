Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$ErrorActionPreference='Stop'

function Test-Administrator {
  $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
  $principal=New-Object Security.Principal.WindowsPrincipal($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if(-not (Test-Administrator)){
  $argumentLine='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine
  exit 0
}

Import-Module Dism -ErrorAction Stop

# Reuse ADK if already installed; otherwise install Microsoft's signed Deployment Tools component.
$kitsRoot='C:\Program Files (x86)\Windows Kits\10\'
$oscDir=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg'
if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path $oscDir 'oscdimg.exe'))){
  $env:Path=$oscDir+';'+$env:Path
}
if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)){
  $buildTools=Join-Path $PSScriptRoot 'Install-REA-BuildHost.ps1'
  if(-not (Test-Path $buildTools)){throw 'REA build host installer is missing.'}
  & $buildTools
  if(Test-Path $oscDir){$env:Path=$oscDir+';'+$env:Path}
  if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)){throw 'Microsoft ADK Deployment Tools are not available after installation.'}
}

# Read the installed edition from the Windows servicing registry first.
# This avoids a DISM online-edition COMException on heavily customized images.
$cvPath='HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$cv=Get-ItemProperty -LiteralPath $cvPath -ErrorAction Stop
$hostEdition=[string]$cv.EditionID
if([string]::IsNullOrWhiteSpace($hostEdition)){
  try {
    $hostEdition=(Get-WindowsEdition -Online -ErrorAction Stop).Edition
  } catch {
    throw "Could not determine this PC's Windows edition from registry or DISM. Registry EditionID is empty; DISM error: $($_.Exception.Message)"
  }
}
$hostEdition=$hostEdition.Trim()
Write-Host ("Detected Windows edition: {0} | Product: {1} | Build: {2}" -f $hostEdition,$cv.ProductName,$cv.CurrentBuild) -ForegroundColor Cyan

$editionPattern=switch -Exact ($hostEdition) {
  'ProfessionalWorkstation' {'Pro for Workstations

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'ProfessionalEducationN' {'Pro Education N

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'ProfessionalEducation' {'Pro Education

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'ProfessionalSingleLanguage' {'Pro Single Language

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'ProfessionalN' {'Pro N

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'Professional' {'Pro

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'CoreSingleLanguage' {'Home Single Language

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'CoreCountrySpecific' {'Home China

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'CoreN' {'Home N

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'Core' {'Home

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'EnterpriseEval' {'Enterprise Evaluation

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'EnterpriseS' {'Enterprise LTSC

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'EnterpriseSN' {'Enterprise LTSC

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'EnterpriseN' {'Enterprise N

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'Enterprise' {'Enterprise

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'EducationN' {'Education N

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'Education' {'Education

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'IoTEnterpriseS' {'IoT Enterprise LTSC

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  'IoTEnterprise' {'IoT Enterprise

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
}
  default {throw "Installed Windows EditionID '$hostEdition' is not mapped by REA. No image was modified. Add the exact edition mapping before continuing."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
$sourceDialog.CheckFileExists=$true
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'No sources\install.wim or sources\install.esd exists in this ISO. The source may not be standard Windows installation media.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {
    $_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'
  })
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName) [$($_.Version)]"}) -join [Environment]::NewLine
  throw ("The ISO does not contain the installed Windows edition '{0}'. Available images:{1}{2}{3}Use Microsoft media that includes the edition licensed for this PC." -f $hostEdition,[Environment]::NewLine,$available,[Environment]::NewLine)
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=[int]$preferred.ImageIndex
Write-Host "Build-host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected single edition: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save the single-edition REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt=$true
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "Single-edition REA ISO creation completed."+[Environment]::NewLine+[Environment]::NewLine+$outputDialog.FileName+[Environment]::NewLine+[Environment]::NewLine+"Check REA-BuildReport.json for exact size and SHA-256.",
  'REA Builder'
)|Out-Null
