Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName Microsoft.VisualBasic
[Windows.Forms.Application]::EnableVisualStyles()
$ErrorActionPreference='Stop'
$admin=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
if(-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
  [Windows.Forms.MessageBox]::Show('Start REA Builder as Administrator.','REA Builder')|Out-Null
  exit 1
}
$sourceDialog=New-Object Windows.Forms.OpenFileDialog
$sourceDialog.Title='Select original Microsoft Windows 11 Enterprise x64 ISO'
$sourceDialog.Filter='Windows ISO (*.iso)|*.iso'
if($sourceDialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){exit 0}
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
if($images.Count -gt 1){
  $menu=($images | ForEach-Object {"Index $($_.ImageIndex): $($_.ImageName)"}) -join [Environment]::NewLine
  $indexText=[Microsoft.VisualBasic.Interaction]::InputBox("Multiple Enterprise images were found. Enter the index to build:"+[Environment]::NewLine+$menu,'REA Builder')
  $index=0
  if(-not [int]::TryParse($indexText,[ref]$index) -or -not ($images.ImageIndex -contains $index)){throw 'A valid Enterprise image index was not selected.'}
} else {$index=$images[0].ImageIndex}
$outputDialog=New-Object Windows.Forms.SaveFileDialog
$outputDialog.Title='Save REA ISO'
$outputDialog.Filter='ISO image (*.iso)|*.iso'
$outputDialog.FileName='REA-Windows-0.1.0-preview.iso'
if($outputDialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK){exit 0}
$preflight=Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
& $preflight -SourceIso $source
if($LASTEXITCODE -ne 0){throw 'Build host preflight failed.'}
$builder=Join-Path $PSScriptRoot 'Build-REA.ps1'
& $builder -SourceIso $source -ImageIndex $index -OutputIso $outputDialog.FileName
if($LASTEXITCODE -ne 0){throw 'REA image build failed.'}
[Windows.Forms.MessageBox]::Show("Build process completed. Review the ISO size and test the ISO before installing."+[Environment]::NewLine+$outputDialog.FileName,'REA Builder')|Out-Null
