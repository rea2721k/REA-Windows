$ErrorActionPreference = 'Stop'

function Test-REAAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

if (-not (Test-REAAdministrator)) {
    $argumentLine = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
    $elevatedProcess=Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine -Wait -PassThru
    exit ([int]$elevatedProcess.ExitCode)
}

# Each run gets a unique candidate name so a failed size-gate report never blocks a corrected rerun.
$buildStamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$buildLogPath=Join-Path ([Environment]::GetFolderPath('Desktop')) ("REA-MAX-LEAN-26H2-3GB-CANDIDATE-{0}.Build.log" -f $buildStamp)
Start-Transcript -Path $buildLogPath -Append -Force | Out-Null
trap {
    try { Stop-Transcript | Out-Null } catch {}
    throw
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
    throw "Default source ISO was not found: $defaultIso. Place the verified source at this path; the unattended builder will not open a file picker."
}
if (-not (Test-Path -LiteralPath $sourceIso -PathType Leaf)) {
    throw "Source ISO not found: $sourceIso"
}
$sourceHash = (Get-FileHash -LiteralPath $sourceIso -Algorithm SHA256).Hash
$expectedSourceHash = '78EF171D3BA25C783C9B4372860339EE65BF21729037EE0FE8AD2D8133F02B6B'
if ($sourceHash -ne $expectedSourceHash) {
    throw ("Source ISO SHA-256 mismatch. Expected {0}; found {1}. No build was started." -f $expectedSourceHash,$sourceHash)
}
Write-Host ("Source ISO: {0}" -f $sourceIso) -ForegroundColor Cyan
Write-Host ("Source SHA256: {0}" -f $sourceHash) -ForegroundColor DarkGray
$configPath=Join-Path $PSScriptRoot '..\config\rea.json'
if(-not (Test-Path -LiteralPath $configPath -PathType Leaf)){throw "REA configuration is missing: $configPath"}
$configHash=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash
Write-Host ("Profile SHA256: {0}" -f $configHash) -ForegroundColor DarkGray

# Fixed, non-interactive release output. Existing R4 and any prior candidate are never overwritten.
$outputIso = Join-Path $desktopPath ("REA-MAX-LEAN-26H2-3GB-CANDIDATE-{0}.iso" -f $buildStamp)
$reportBaseName=[IO.Path]::GetFileNameWithoutExtension($outputIso)
$reportPath=Join-Path (Split-Path -Parent $outputIso) ($reportBaseName+'.BuildReport.json')
$buildMarkerPath=Join-Path (Split-Path -Parent $outputIso) ($reportBaseName+'.BuildMarker.json')
$workRoot=Join-Path $env:USERPROFILE 'REA-Build'
$finalizerScript=Join-Path $PSScriptRoot 'Finalize-REA-ISO.ps1'
if(-not (Test-Path -LiteralPath $finalizerScript -PathType Leaf)){
    throw "REA staged-media finalizer is missing: $finalizerScript"
}

$existingIso=Test-Path -LiteralPath $outputIso -PathType Leaf
$existingReport=Test-Path -LiteralPath $reportPath -PathType Leaf
$existingBuildMarker=Test-Path -LiteralPath $buildMarkerPath -PathType Leaf
if($existingIso -or $existingReport -or $existingBuildMarker){
    if(-not $existingIso -or -not $existingBuildMarker){
        throw 'An incomplete REA output/report/marker set already exists. No file was overwritten; inspect the output folder before retrying.'
    }
    $existingMarker=Get-Content -LiteralPath $buildMarkerPath -Raw | ConvertFrom-Json -ErrorAction Stop
    $existingIsoHash=(Get-FileHash -LiteralPath $outputIso -Algorithm SHA256).Hash
    if($existingMarker.Project -ne 'REA' -or
       $existingMarker.ManagedBy -ne 'REA-ISO-Publisher' -or
       [int]$existingMarker.SchemaVersion -ne 1 -or
       $existingMarker.SourceSHA256 -ne $sourceHash -or
       $existingMarker.ConfigSHA256 -ne $configHash -or
       -not [string]::Equals([IO.Path]::GetFullPath([string]$existingMarker.OutputISO),[IO.Path]::GetFullPath($outputIso),[StringComparison]::OrdinalIgnoreCase) -or
       $existingMarker.OutputSHA256 -ne $existingIsoHash -or
       [string]::IsNullOrWhiteSpace([string]$existingMarker.BuildWorkspace)){
        throw 'Existing REA output marker or ISO hash does not match this source and output. No file was overwritten.'
    }
    if($existingReport){
        $existingReportData=Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json -ErrorAction Stop
        if($existingReportData.SourceSHA256 -ne $sourceHash -or $existingReportData.ConfigSHA256 -ne $configHash -or $existingReportData.OutputSHA256 -ne $existingIsoHash){
            throw 'Existing BuildReport does not match the source/ISO marker. No file was overwritten.'
        }
        Write-Host 'A complete, hash-verified REA MAX LEAN output already exists. Nothing was rebuilt.' -ForegroundColor Green
        Write-Host ("Output: {0}" -f $outputIso) -ForegroundColor Green
        Write-Host ("Build report: {0}" -f $reportPath) -ForegroundColor Green
        Write-Host ("SHA256: {0}" -f $existingIsoHash) -ForegroundColor Green
        Write-Host ("Build log: {0}" -f $buildLogPath) -ForegroundColor DarkGray
        Stop-Transcript | Out-Null
        return
    }

    Write-Host 'The ISO was completed but its BuildReport is missing. Verifying the marker and recovering the report without rebuilding.' -ForegroundColor Cyan
    & $finalizerScript -SourceIso $sourceIso -OutputIso $outputIso -BuildWorkspace ([IO.Path]::GetFullPath([string]$existingMarker.BuildWorkspace)) -UseExistingIso
    if(-not (Test-Path -LiteralPath $reportPath -PathType Leaf)){
        throw 'BuildReport recovery did not produce the expected report.'
    }
    $recoveredReport=Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json -ErrorAction Stop
    if($recoveredReport.SourceSHA256 -ne $sourceHash -or $recoveredReport.ConfigSHA256 -ne $configHash -or $recoveredReport.OutputSHA256 -ne $existingIsoHash){
        throw 'Recovered BuildReport does not match the existing ISO marker.'
    }
    Write-Host 'REA BuildReport recovered successfully; the existing ISO was not rebuilt.' -ForegroundColor Green
    Write-Host ("Output: {0}" -f $outputIso) -ForegroundColor Green
    Write-Host ("Build report: {0}" -f $reportPath) -ForegroundColor Green
    Write-Host ("SHA256: {0}" -f $existingIsoHash) -ForegroundColor Green
    Write-Host ("Build log: {0}" -f $buildLogPath) -ForegroundColor DarkGray
    Stop-Transcript | Out-Null
    return
}
# Resume a fully staged, hash-owned build before starting DISM servicing again.
$reusableWorkspaces=New-Object System.Collections.Generic.List[object]
if(Test-Path -LiteralPath $workRoot -PathType Container){
    foreach($candidate in Get-ChildItem -LiteralPath $workRoot -Directory -Filter 'REA-Build-*' -ErrorAction Stop){
        $markerPath=Join-Path $candidate.FullName '.rea-build-work.json'
        $stagePath=Join-Path $candidate.FullName 'ISO'
        $manifestPath=Join-Path $stagePath 'sources\$OEM$\$1\rea-installer\build-manifest.json'
        $requiredStagedFiles=@(
            $markerPath,$manifestPath,
            (Join-Path $stagePath 'sources\install.esd'),
            (Join-Path $stagePath 'sources\boot.wim'),
            (Join-Path $stagePath 'boot\etfsboot.com'),
            (Join-Path $stagePath 'efi\microsoft\boot\efisys.bin')
        )
        if(@($requiredStagedFiles | Where-Object { -not (Test-Path -LiteralPath $_ -PathType Leaf) }).Count -gt 0){continue}
        try {
            $marker=Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -ErrorAction Stop
            $manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -ErrorAction Stop
            if($marker.Project -eq 'REA' -and $marker.ManagedBy -eq 'REA-Build' -and
               [int]$marker.SchemaVersion -eq 1 -and $marker.SourceSHA256 -eq $sourceHash -and $marker.ConfigSHA256 -eq $configHash -and
               $manifest.Project -eq 'REA' -and $manifest.SourceSha256 -eq $sourceHash -and $manifest.ConfigSHA256 -eq $configHash -and
               $manifest.TargetRelease -eq 'Windows 11 26H2'){
                $reusableWorkspaces.Add([pscustomobject]@{
                    Path=$candidate.FullName
                    Modified=(Get-Item -LiteralPath $manifestPath).LastWriteTime
                })
            }
        } catch {
            Write-Warning ("Ignoring an unverified REA workspace marker or manifest: {0}" -f $candidate.FullName)
        }
    }
}
if($reusableWorkspaces.Count -gt 0){
    $selectedWorkspace=$reusableWorkspaces | Sort-Object Modified -Descending | Select-Object -First 1
    Write-Host ("Resuming verified staged REA media without repeating DISM servicing: {0}" -f $selectedWorkspace.Path) -ForegroundColor Cyan
    & $finalizerScript -SourceIso $sourceIso -OutputIso $outputIso -BuildWorkspace $selectedWorkspace.Path
    if(-not (Test-Path -LiteralPath $outputIso -PathType Leaf) -or -not (Test-Path -LiteralPath $reportPath -PathType Leaf)){
        throw 'REA staged-media recovery returned without both the requested ISO and matching BuildReport.'
    }
    $recoveredHash=(Get-FileHash -LiteralPath $outputIso -Algorithm SHA256).Hash
    Write-Host 'REA staged-media recovery completed successfully.' -ForegroundColor Green
    Write-Host ("Output: {0}" -f $outputIso) -ForegroundColor Green
    Write-Host ("Build report: {0}" -f $reportPath) -ForegroundColor Green
    Write-Host ("SHA256: {0}" -f $recoveredHash) -ForegroundColor Green
    Write-Host ("Build log: {0}" -f $buildLogPath) -ForegroundColor DarkGray
    Stop-Transcript | Out-Null
    return
}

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
Write-Host ("Build report: {0}" -f $reportPath) -ForegroundColor Green
Write-Host ("Build log: {0}" -f $buildLogPath) -ForegroundColor DarkGray
Stop-Transcript | Out-Null
