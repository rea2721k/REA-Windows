Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$ErrorActionPreference='Stop'
$admin=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if(-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
  $argumentLine='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine
  exit 0
}
$sourceDialog=New-Object System.Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select original Microsoft Windows 11 Enterprise x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$source=$sourceDialog.FileName
$mount=Mount-DiskImage -ImagePath $source -PassThru
try {
  $letter=($mount | Get-Volume).DriveLetter
  $root=('{0}:\' -f $letter)
  $install=Join-Path $root 'sources\install.wim'
  if(-not (Test-Path $install)){$install=Join-Path $root 'sources\install.esd'}
  if(-not (Test-Path $install)){throw 'The selected ISO does not contain sources\install.wim or install.esd.'}
  $images=@(Get-WindowsImage -ImagePath $install | Where-Object {$_.ImageName -match 'Enterprise' -and $_.Architecture -in @('x64',9)})
} finally {Dismount-DiskImage -ImagePath $source | Out-Null}
if($images.Count -eq 0){throw 'No Enterprise x64 image was found in the selected ISO.'}
# Match the existing Windows edition so the device's existing digital entitlement is most likely to remain applicable.
$hostEdition=(Get-WindowsEdition -Online).Edition
$editionPattern=switch -Regex ($hostEdition){
  '^Professional' {'\bPro
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  '^CoreSingleLanguage
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
 {'Home Single Language
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  '^Core
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
 {'Home
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  '^Enterprise' {'Enterprise
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  '^Education' {'Education
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  '^ProfessionalWorkstation
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
 {'Pro for Workstations
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
}
  default {throw "Cannot safely map the current Windows edition '$hostEdition'. Use media containing the same licensed edition."}
}
$matching=@($images | Where-Object {$_.ImageName -match $editionPattern -and $_.ImageName -notmatch '\sN
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
})
if($matching.Count -eq 0){
  $available=($images | ForEach-Object {$_.ImageName}) -join '; '
  throw "The selected ISO does not contain the current edition ($hostEdition). Available images: $available. Use official media matching the existing Windows license."
}
$preferred=$matching | Sort-Object Version -Descending | Select-Object -First 1
$index=$preferred.ImageIndex
Write-Host "Build host edition: $hostEdition" -ForegroundColor Cyan
Write-Host "REA selected matching image index $index : $($preferred.ImageName) | $($preferred.Version)" -ForegroundColor Green
$outputDialog=New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
[System.Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
