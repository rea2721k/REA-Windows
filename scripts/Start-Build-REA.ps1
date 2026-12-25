Add-Type -AssemblyName System.Windows.Forms
[System.Windows.Forms.Application]::EnableVisualStyles()
$ErrorActionPreference = 'Stop'

function Test-REAAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-REAAdministrator)) {
    $argumentLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine
    exit 0
}

Write-Host ''
Write-Host '==============================================' -ForegroundColor Cyan
Write-Host ' REA MAX LEAN - SINGLE EDITION ISO BUILDER' -ForegroundColor Cyan
Write-Host '==============================================' -ForegroundColor Cyan

Import-Module Dism -ErrorAction Stop
$imageMetadataScript=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $imageMetadataScript)){throw "REA image metadata helper is missing: $imageMetadataScript"}
. $imageMetadataScript

# Reuse the ADK Deployment Tools installed by the previous setup step.
$kitsRoot = 'C:\Program Files (x86)\Windows Kits\10\'
$oscDir = Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg'
$oscPath = Join-Path $oscDir 'oscdimg.exe'

if ((-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)) -and (Test-Path -LiteralPath $oscPath)) {
    $env:Path = $oscDir + ';' + $env:Path
}
if (-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)) {
    $buildTools = Join-Path $PSScriptRoot 'Install-REA-BuildHost.ps1'
    if (-not (Test-Path -LiteralPath $buildTools)) {
        throw "ADK Deployment Tools are missing and the REA ADK installer was not found: $buildTools"
    }
    Write-Host 'Installing Microsoft ADK Deployment Tools...' -ForegroundColor Yellow
    & $buildTools
    if (Test-Path -LiteralPath $oscPath) {
        $env:Path = $oscDir + ';' + $env:Path
    }
    if (-not (Get-Command oscdimg.exe -ErrorAction SilentlyContinue)) {
        throw 'ADK installation completed, but oscdimg.exe is still unavailable. Close and reopen the REA Builder.'
    }
}

Write-Host 'ADK Deployment Tools: ready.' -ForegroundColor Green

# Do not call Get-WindowsEdition -Online: customized Windows images can throw a DISM COMException.
$cvPath = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$cv = Get-ItemProperty -LiteralPath $cvPath -ErrorAction Stop
$hostEdition = [string]$cv.EditionID
if ([string]::IsNullOrWhiteSpace($hostEdition)) {
    throw 'Windows EditionID is empty in the registry. REA will not guess which edition to build.'
}
$hostEdition = $hostEdition.Trim()
$displayVersion = [string]$cv.DisplayVersion
Write-Host ("Detected installed edition: {0}" -f $hostEdition) -ForegroundColor Green
Write-Host ("Windows release/build: {0} / {1}.{2}" -f $displayVersion, $cv.CurrentBuild, $cv.UBR) -ForegroundColor DarkGray
Write-Host ("Registry product label (may be legacy on customized images): {0}" -f $cv.ProductName) -ForegroundColor DarkGray

# Map registry EditionID to the matching image name in Microsoft's multi-edition ISO.
$editionPattern = switch -Exact ($hostEdition) {
    'ProfessionalWorkstation' { '^Windows 11 Pro for Workstations$' }
    'ProfessionalEducationN'  { '^Windows 11 Pro Education N$' }
    'ProfessionalEducation'   { '^Windows 11 Pro Education$' }
    'ProfessionalN'           { '^Windows 11 Pro N$' }
    'Professional'            { '^Windows 11 Pro$' }
    'CoreSingleLanguage'      { '^Windows 11 Home Single Language$' }
    'CoreCountrySpecific'     { '^Windows 11 Home China$' }
    'CoreN'                   { '^Windows 11 Home N$' }
    'Core'                    { '^Windows 11 Home$' }
    'EnterpriseEval'          { '^Windows 11 Enterprise Evaluation$' }
    'EnterpriseS'             { '^Windows 11 Enterprise LTSC.*$' }
    'EnterpriseSN'            { '^Windows 11 Enterprise LTSC.*$' }
    'EnterpriseN'             { '^Windows 11 Enterprise N$' }
    'Enterprise'              { '^Windows 11 Enterprise$' }
    'EducationN'              { '^Windows 11 Education N$' }
    'Education'               { '^Windows 11 Education$' }
    'IoTEnterpriseS'          { '^Windows 11 IoT Enterprise LTSC.*$' }
    'IoTEnterprise'           { '^Windows 11 IoT Enterprise$' }
    default {
        throw "REA does not have a safe mapping for registry EditionID '$hostEdition'. No source or output image has been changed."
    }
}

# Use Desktop\Windows.iso automatically when it exists. Do not show a redundant file picker.
$desktopPath = [Environment]::GetFolderPath('Desktop')
$defaultIso = Join-Path $desktopPath 'Windows.iso'
if (Test-Path -LiteralPath $defaultIso -PathType Leaf) {
    $sourceIso = $defaultIso
    Write-Host ("Automatically selected source ISO: {0}" -f $sourceIso) -ForegroundColor Green
}
else {
    $sourceDialog = New-Object System.Windows.Forms.OpenFileDialog
    $sourceDialog.Title = 'Select the original Microsoft Windows 11 26H2 x64 ISO'
    $sourceDialog.Filter = 'Windows ISO (*.iso)|*.iso'
    $sourceDialog.CheckFileExists = $true
    $sourceDialog.Multiselect = $false
    if ($sourceDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
        Write-Host 'Build cancelled by user.' -ForegroundColor Yellow
        exit 0
    }
    $sourceIso = $sourceDialog.FileName
}
if (-not (Test-Path -LiteralPath $sourceIso -PathType Leaf)) {
    throw "Source ISO not found: $sourceIso"
}
$sourceHash = (Get-FileHash -LiteralPath $sourceIso -Algorithm SHA256).Hash
Write-Host ("Source ISO: {0}" -f $sourceIso) -ForegroundColor Cyan
Write-Host ("Source SHA256: {0}" -f $sourceHash) -ForegroundColor DarkGray

$outputDialog = New-Object System.Windows.Forms.SaveFileDialog
$outputDialog.Title = 'Save the single-edition REA ISO'
$outputDialog.Filter = 'ISO image (*.iso)|*.iso'
$outputDialog.InitialDirectory = $desktopPath
$outputDialog.FileName = 'REA-Windows-26H2.iso'
$outputDialog.OverwritePrompt = $false
if ($outputDialog.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) {
    Write-Host 'Build cancelled by user.' -ForegroundColor Yellow
    exit 0
}
$outputIso = $outputDialog.FileName
$reportBaseName=[IO.Path]::GetFileNameWithoutExtension($outputIso)
$reportPath=Join-Path (Split-Path -Parent $outputIso) ($reportBaseName+'.BuildReport.json')
if(Test-Path -LiteralPath $outputIso){throw "Choose a new output filename; REA never overwrites an existing ISO: $outputIso"}
if(Test-Path -LiteralPath $reportPath){throw "Choose a new output filename; the matching build report already exists: $reportPath"}

# Extract the ISO with 7-Zip instead of Mount-DiskImage.
# This works on Superlite images where the Windows virtual-disk provider was removed.
$workRoot=Join-Path $env:USERPROFILE 'REA-Build'
$sourceMediaPath=Join-Path $workRoot ('SourceMedia-'+$sourceHash.Substring(0,12))
$sourcePrepScript=Join-Path $PSScriptRoot 'Prepare-REA-SourceMedia.ps1'
if(-not (Test-Path -LiteralPath $sourcePrepScript)){
    throw "REA ISO extraction helper is missing: $sourcePrepScript"
}
Write-Host 'Preparing ISO contents without the Windows virtual-disk provider...' -ForegroundColor Cyan
& $sourcePrepScript -SourceIso $sourceIso -DestinationPath $sourceMediaPath | Out-Null

$installImage=Join-Path $sourceMediaPath 'sources\install.wim'
if(-not (Test-Path -LiteralPath $installImage)){
    $installImage=Join-Path $sourceMediaPath 'sources\install.esd'
}
if(-not (Test-Path -LiteralPath $installImage)){
    throw 'Extracted source media does not contain sources\install.wim or sources\install.esd.'
}
Write-Host ("Reading image index and edition information from {0}..." -f (Split-Path -Leaf $installImage)) -ForegroundColor Cyan
Write-Host 'Reading each image directly with DISM. Keep this window open.' -ForegroundColor Yellow
$allImages=@(Get-WindowsImage -ImagePath $installImage -ErrorAction Stop)
Write-Host ("DISM enumerated {0} image indexes. Verifying architecture and build metadata..." -f $allImages.Count) -ForegroundColor Green
$verifiedImages=@()
foreach($entry in $allImages){
    $metadata=Get-REAImageMetadata -ImagePath $installImage -Index ([int]$entry.ImageIndex)
    Write-Host ("Index {0}: {1} | {2} | {3}" -f $metadata.ImageIndex,$metadata.ImageName,$metadata.Architecture,$metadata.Version)
    $baseState=$null
    try {$baseState=Get-REA26H2BaseState -Version $metadata.Version} catch {}
    if($metadata.ImageName -like 'Windows 11*' -and
       $metadata.Architecture -match 'x64' -and
       $baseState){
        $metadata | Add-Member -NotePropertyName REABaseState -NotePropertyValue $baseState -Force
        $verifiedImages+= $metadata
    }
}

if($verifiedImages.Count -eq 0){
    $details=($allImages | ForEach-Object {
        try {
            $m=Get-REAImageMetadata -ImagePath $installImage -Index ([int]$_.ImageIndex)
            'Index {0}: {1} | {2} | {3}' -f $m.ImageIndex,$m.ImageName,$m.Architecture,$m.Version
        } catch {
            'Index {0}: metadata error: {1}' -f $_.ImageIndex,$_.Exception.Message
        }
    }) -join [Environment]::NewLine
    throw ("No eligible Windows 11 x64 source image was found. REA accepts native 26H2 build 26300 or 24H2 build 26100.9546+ (which will be upgraded offline with KB5121794). DISM metadata:{0}{1}" -f [Environment]::NewLine,$details)
}
$windowsImages=$verifiedImages
$matchingImages=@($windowsImages | Where-Object { $_.ImageName -match $editionPattern })
if ($matchingImages.Count -eq 0) {
    $availableImages = ($windowsImages | ForEach-Object {
        'Index {0}: {1} | {2}' -f $_.ImageIndex, $_.ImageName, $_.Version
    }) -join [Environment]::NewLine
    throw (
        "The source ISO does not contain this PC's installed edition ('$hostEdition')." +
        [Environment]::NewLine +
        'Images available in the ISO:' +
        [Environment]::NewLine +
        $availableImages +
        [Environment]::NewLine +
        'Use official media that includes the edition licensed for this PC.'
    )
}

# The selected edition becomes the only image in the output ISO.
$selectedImage = $matchingImages | Sort-Object ImageIndex | Select-Object -First 1
$imageIndex = [int]$selectedImage.ImageIndex
$imageVersion = [string]$selectedImage.Version
$baseState=Get-REA26H2BaseState -Version $imageVersion
if ($selectedImage.Architecture -notmatch 'x64') {
    throw ("Selected image is not x64: {0}, {1}. No output ISO was created." -f $selectedImage.ImageName,$selectedImage.Architecture)
}

Write-Host ''
Write-Host 'Selected single image:' -ForegroundColor Green
Write-Host ("  Name:    {0}" -f $selectedImage.ImageName)
Write-Host ("  Index:   {0}" -f $imageIndex)
Write-Host ("  Version: {0}" -f $imageVersion)
if($baseState -eq '24H2-Requires-KB5121794'){
    Write-Host 'Source is 24H2 with the KB5124010 prerequisite. REA will add Microsoft KB5121794 offline to convert the single image to 26H2.' -ForegroundColor Yellow
} else {
    Write-Host 'Source is already Windows 11 26H2.' -ForegroundColor Green
}
Write-Host 'The resulting REA ISO will contain this one Windows image only.' -ForegroundColor Green
Write-Host ''


$preflightScript = Join-Path $PSScriptRoot 'Prepare-BuildHost.ps1'
$builderScript = Join-Path $PSScriptRoot 'Build-REA.ps1'
if (-not (Test-Path -LiteralPath $preflightScript)) {
    throw "Build preflight script is missing: $preflightScript"
}
if (-not (Test-Path -LiteralPath $builderScript)) {
    throw "REA image builder is missing: $builderScript"
}

& $preflightScript -SourceIso $sourceIso -SourceMediaPath $sourceMediaPath -WorkRoot $workRoot
& $builderScript -SourceIso $sourceIso -SourceMediaPath $sourceMediaPath -WorkRoot $workRoot -ImageIndex $imageIndex -OutputIso $outputIso

if (-not (Test-Path -LiteralPath $outputIso -PathType Leaf)) {
    throw 'The REA builder ended without producing the requested ISO file.'
}
$reportBaseName = [IO.Path]::GetFileNameWithoutExtension($outputIso)
$reportPath = Join-Path (Split-Path -Parent $outputIso) ($reportBaseName + '.BuildReport.json')
if (Test-Path -LiteralPath $reportPath) {
    Write-Host ("Build report: {0}" -f $reportPath) -ForegroundColor Green
}

Write-Host ''
Write-Host 'REA single-edition ISO build finished.' -ForegroundColor Green
Write-Host ("Output: {0}" -f $outputIso) -ForegroundColor Green
$finalMessage = 'REA single-edition ISO build finished:' + [Environment]::NewLine + $outputIso
[System.Windows.Forms.MessageBox]::Show(
    $finalMessage,
    'REA Builder',
    [System.Windows.Forms.MessageBoxButtons]::OK,
    [System.Windows.Forms.MessageBoxIcon]::Information
) | Out-Null
