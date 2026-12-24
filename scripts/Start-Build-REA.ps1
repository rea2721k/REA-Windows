Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$ErrorActionPreference='Stop'

$identity=[Security.Principal.WindowsIdentity]::GetCurrent()
$principal=New-Object System.Security.Principal.WindowsPrincipal($identity)
if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
  $argumentLine='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine
  exit 0
}

Import-Module Dism -ErrorAction Stop
$kitsRoot='C:\Program Files (x86)\Windows Kits\10\'
$oscDir=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg'
if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue) -and (Test-Path (Join-Path $oscDir 'oscdimg.exe'))){
  $env:Path=$oscDir+';'+$env:Path
}

# Install only the Microsoft ADK Deployment Tools component if Oscdimg is not already available.
if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)){
  $buildTools=Join-Path $PSScriptRoot 'Install-REA-BuildHost.ps1'
  if(-not (Test-Path $buildTools)){throw 'REA build host installer is missing.'}
  Write-Host 'Installing Microsoft ADK Deployment Tools required for ISO creation...' -ForegroundColor Cyan
  & $buildTools
  $kitsRoot='C:\Program Files (x86)\Windows Kits\10\'
  $oscDir=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg'
  if(Test-Path $oscDir){$env:Path=$oscDir+';'+$env:Path}
  if(-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)){throw 'ADK Deployment Tools were not installed successfully.'}
}

$hostEdition=(Get-WindowsEdition -Online).Edition
$editionPattern=switch -Regex ($hostEdition){
  '^ProfessionalWorkstation
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
 {'Pro for Workstations
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
}
  '^ProfessionalEducationN
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
 {'Pro Education N
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
}
  '^ProfessionalEducation
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
 {'Pro Education
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
}
  '^ProfessionalN
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
 {'Pro N
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
}
  '^Professional$' {'Pro$'}
  '^CoreSingleLanguage$' {'Home Single Language$'}
  '^CoreCountrySpecific$' {'Home Single Language$'}
  '^CoreN$' {'Home N$'}
  '^Core$' {'Home$'}
  '^EnterpriseEval$' {'Enterprise Evaluation$'}
  '^EnterpriseN$' {'Enterprise N$'}
  '^Enterprise$' {'Enterprise$'}
  '^EducationN$' {'Education N$'}
  '^Education$' {'Education$'}
  default {throw "Cannot safely map installed Windows edition '$hostEdition' to a source image."}
}

$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select the original Microsoft Windows 11 26H2 x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName

$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  if(-not $letter){throw 'Could not assign a drive letter to the selected ISO.'}
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.Architecture -in @('x64',9) -and $_.ImageName -match '^Windows 11'})
} finally {
  Dismount-DiskImage -ImagePath $source | Out-Null
}

if($images.Count -eq 0){throw 'No Windows 11 x64 client images were found in the selected ISO.'}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The ISO has no image matching the installed edition '$hostEdition'. Available: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Installed Windows edition: $hostEdition" -ForegroundColor Cyan
Write-Host "Selected image: $($preferred.ImageName) | index $index | $($preferred.Version)" -ForegroundColor Green

$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA Windows 11 26H2 ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-26H2-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}

$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName

[System.Windows.Forms.MessageBox]::Show(
  "REA build process completed. Review the ISO size and SHA-256 report before installation."+
  [Environment]::NewLine+$outputDialog.FileName,
  'REA Builder'
)|Out-Null
