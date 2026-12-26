[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Leaf})][string]$SourceIso,
    [Parameter(Mandatory=$true)][string]$OutputIso,
    [string]$BuildWorkspace,
    [string]$WorkRoot = (Join-Path $env:USERPROFILE 'REA-Build'),
    [switch]$UseExistingIso
)
$ErrorActionPreference='Stop'

function Assert-REAAdmin {
    $identity=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=New-Object Security.Principal.WindowsPrincipal($identity)
    if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){
        throw 'Run ISO finalization from an elevated PowerShell session.'
    }
}

Assert-REAAdmin
Import-Module Dism -ErrorAction Stop

$sourceIsoFullPath=[IO.Path]::GetFullPath($SourceIso)
$outputIsoFullPath=[IO.Path]::GetFullPath($OutputIso)
if([string]::Equals($sourceIsoFullPath,$outputIsoFullPath,[StringComparison]::OrdinalIgnoreCase)){
    throw 'The output ISO path cannot be the same as the source ISO path.'
}
$OutputIso=$outputIsoFullPath
$sourceHash=(Get-FileHash -LiteralPath $sourceIsoFullPath -Algorithm SHA256).Hash
$configPath=Join-Path $PSScriptRoot '..\config\rea.json'
if(-not (Test-Path -LiteralPath $configPath -PathType Leaf)){throw "REA configuration is missing: $configPath"}
$configHash=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash
$sourceIsoBytes=[int64](Get-Item -LiteralPath $sourceIsoFullPath).Length
$reaDecimalGigabyteBytes=[int64]1000000000
$reaAbsoluteMaximumIsoBytes=[int64]3000000000

$reportDirectory=Split-Path -Parent $OutputIso
$reportBaseName=[IO.Path]::GetFileNameWithoutExtension($OutputIso)
if([string]::IsNullOrWhiteSpace($reportBaseName)){throw 'The output ISO must have a valid filename.'}
$reportPath=Join-Path $reportDirectory ($reportBaseName+'.BuildReport.json')
$buildMarkerPath=Join-Path $reportDirectory ($reportBaseName+'.BuildMarker.json')
$buildMarker=$null
if($UseExistingIso){
    if(-not (Test-Path -LiteralPath $OutputIso -PathType Leaf)){throw "The existing ISO selected for report recovery was not found: $OutputIso"}
    if([int64](Get-Item -LiteralPath $OutputIso).Length -le 0){throw "The existing ISO selected for report recovery is empty: $OutputIso"}
    if(-not (Test-Path -LiteralPath $buildMarkerPath -PathType Leaf)){
        throw "The existing ISO has no REA ownership marker; refusing automatic report recovery: $OutputIso"
    }
    $buildMarker=Get-Content -LiteralPath $buildMarkerPath -Raw | ConvertFrom-Json -ErrorAction Stop
    $existingIsoHash=(Get-FileHash -LiteralPath $OutputIso -Algorithm SHA256).Hash
    if($buildMarker.Project -ne 'REA' -or
       $buildMarker.ManagedBy -ne 'REA-ISO-Publisher' -or
       [int]$buildMarker.SchemaVersion -ne 1 -or
       $buildMarker.SourceSHA256 -ne $sourceHash -or
       $buildMarker.ConfigSHA256 -ne $configHash -or
       -not [string]::Equals([IO.Path]::GetFullPath([string]$buildMarker.OutputISO),$OutputIso,[StringComparison]::OrdinalIgnoreCase) -or
       $buildMarker.OutputSHA256 -ne $existingIsoHash -or
       [string]::IsNullOrWhiteSpace([string]$buildMarker.BuildWorkspace)){
        throw 'Existing ISO ownership marker, source hash, output path or SHA-256 validation failed; report recovery was refused.'
    }
    $markerWorkspace=[IO.Path]::GetFullPath([string]$buildMarker.BuildWorkspace)
    if($BuildWorkspace -and -not [string]::Equals([IO.Path]::GetFullPath($BuildWorkspace),$markerWorkspace,[StringComparison]::OrdinalIgnoreCase)){
        throw 'The requested build workspace does not match the existing ISO ownership marker.'
    }
    $BuildWorkspace=$markerWorkspace
}else{
    if(Test-Path -LiteralPath $OutputIso){throw "Refusing to overwrite an existing ISO: $OutputIso"}
    if(Test-Path -LiteralPath $buildMarkerPath){throw "Refusing to overwrite an existing build marker: $buildMarkerPath"}
}
if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite an existing build report: $reportPath"}
if(-not (Test-Path -LiteralPath $reportDirectory -PathType Container)){
    New-Item -ItemType Directory -Force -Path $reportDirectory | Out-Null
}

if(-not $BuildWorkspace){
    if(-not (Test-Path -LiteralPath $WorkRoot -PathType Container)){
        throw "REA build workspace root was not found: $WorkRoot"
    }
    $matchingWorkspaces=@()
    foreach($candidate in Get-ChildItem -LiteralPath $WorkRoot -Directory -Filter 'REA-Build-*' -ErrorAction Stop){
        $candidateStage=Join-Path $candidate.FullName 'ISO'
        $candidateMarkerPath=Join-Path $candidate.FullName '.rea-build-work.json'
        $candidateManifestPath=Join-Path $candidateStage 'sources\$OEM$\$1\rea-installer\build-manifest.json'
        if(-not (Test-Path -LiteralPath $candidateMarkerPath -PathType Leaf) -or
           -not (Test-Path -LiteralPath $candidateManifestPath -PathType Leaf)){
            continue
        }
        try {
            $candidateMarker=Get-Content -LiteralPath $candidateMarkerPath -Raw | ConvertFrom-Json -ErrorAction Stop
            $candidateManifest=Get-Content -LiteralPath $candidateManifestPath -Raw | ConvertFrom-Json -ErrorAction Stop
            if($candidateMarker.Project -eq 'REA' -and
               $candidateMarker.ManagedBy -eq 'REA-Build' -and
               [int]$candidateMarker.SchemaVersion -eq 1 -and
               $candidateMarker.SourceSHA256 -eq $sourceHash -and
               $candidateManifest.Project -eq 'REA' -and
               $candidateManifest.SourceSha256 -eq $sourceHash -and
               (Test-Path -LiteralPath (Join-Path $candidateStage 'sources\install.esd') -PathType Leaf) -and
               (Test-Path -LiteralPath (Join-Path $candidateStage 'sources\boot.wim') -PathType Leaf)){
                $matchingWorkspaces+= [pscustomobject]@{
                    Path=$candidate.FullName
                    LastWriteTime=$candidate.LastWriteTime
                }
            }
        } catch {
            continue
        }
    }
    if($matchingWorkspaces.Count -eq 0){
        throw 'No complete REA staging workspace matching this source ISO was found. The original build may have stopped before staging completed; use Start-Build-REA.cmd for a fresh build.'
    }
    $selectedWorkspace=$matchingWorkspaces | Sort-Object LastWriteTime -Descending | Select-Object -First 1
    $BuildWorkspace=$selectedWorkspace.Path
    if($matchingWorkspaces.Count -gt 1){
        Write-Warning ("Found {0} matching staged workspaces. Reusing the most recently modified one: {1}" -f $matchingWorkspaces.Count,$BuildWorkspace)
    }
}else{
    $BuildWorkspace=[IO.Path]::GetFullPath($BuildWorkspace)
}

if(-not (Test-Path -LiteralPath $BuildWorkspace -PathType Container)){
    throw "Build workspace not found: $BuildWorkspace"
}
$markerPath=Join-Path $BuildWorkspace '.rea-build-work.json'
$stage=Join-Path $BuildWorkspace 'ISO'
$manifestPath=Join-Path $stage 'sources\$OEM$\$1\rea-installer\build-manifest.json'
foreach($requiredPath in @(
    $markerPath,$manifestPath,
    (Join-Path $stage 'sources\install.esd'),
    (Join-Path $stage 'sources\boot.wim'),
    (Join-Path $stage 'boot\etfsboot.com'),
    (Join-Path $stage 'efi\microsoft\boot\efisys.bin')
)){
    if(-not (Test-Path -LiteralPath $requiredPath -PathType Leaf)){
        throw "The selected workspace is incomplete. Required staged file is missing: $requiredPath"
    }
}
$workMarker=Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -ErrorAction Stop
$manifest=Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json -ErrorAction Stop
if($workMarker.Project -ne 'REA' -or
   $workMarker.ManagedBy -ne 'REA-Build' -or
   [int]$workMarker.SchemaVersion -ne 1 -or
   $workMarker.SourceSHA256 -ne $sourceHash -or
   $workMarker.ConfigSHA256 -ne $configHash -or
   $manifest.Project -ne 'REA' -or
   $manifest.SourceSha256 -ne $sourceHash -or
   $manifest.ConfigSHA256 -ne $configHash -or
   $manifest.TargetRelease -ne 'Windows 11 26H2'){
    throw 'The workspace ownership marker, source ISO SHA-256 or build manifest does not match. No staged files were changed.'
}
if([string]$manifest.Version -ne '0.6.0' -or
   [string]$manifest.MandatoryRequirementValidationStatus -ne 'Passed' -or
   [string]$manifest.MandatoryRequirementValidation.Status -ne 'Passed' -or
   -not [bool]$manifest.ComponentStorePreserved -or
   -not [bool]$manifest.KeepDefenderPayload -or
   -not [bool]$manifest.EnableDefenderByDefault){
    throw 'The staged manifest does not prove that the current 0.6.0 mandatory component gates passed, the component store was preserved and Defender remains present/default-on. Finalization is blocked.'
}
$manifestRemovalGroups=@($manifest.RemovalGroupMeasurements | ForEach-Object {[string]$_.Group})
$requiredRemovalGroups=@('ConsumerApps','OneDrive','EdgeBrowser','EastAsianFonts','UnusedLanguages','WinRE')
if($manifestRemovalGroups.Count -ne $requiredRemovalGroups.Count -or
   @($requiredRemovalGroups | Where-Object {$_ -notin $manifestRemovalGroups}).Count -gt 0 -or
   @($manifestRemovalGroups | Group-Object | Where-Object Count -ne 1).Count -gt 0){
    throw 'The staged manifest does not contain exactly one measurement record for each of the six approved removal groups. Finalization is blocked.'
}
if($UseExistingIso){
    $manifestHash=(Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
    if($buildMarker.BuildManifestSHA256 -ne $manifestHash -or $buildMarker.ConfigSHA256 -ne $configHash -or
       -not [string]::Equals([IO.Path]::GetFullPath($BuildWorkspace),[IO.Path]::GetFullPath([string]$buildMarker.BuildWorkspace),[StringComparison]::OrdinalIgnoreCase)){
        throw 'Existing ISO marker does not match the staged workspace manifest; report recovery was refused.'
    }
}
foreach($requiredProperty in @(
    'SourceMediaBytes','SourceMediaFileCount','SourceInstallImageBytes','SourceBootWimBytes',
    'SourceOtherSetupFilesBytes','SourceSxsFiles','SourceSxsBytes','SourceLangpacksFiles',
    'SourceLangpacksBytes','TargetISOSizeGB','ImageName','BaseImageVersion','SetupLangpacksFileCount',
    'SetupLangpacksBytes','SourcesSxsRemainingFiles','SourcesSxsRemainingBytes'
)){
    if($null -eq $manifest.$requiredProperty){
        throw "The staged build manifest is missing required property: $requiredProperty"
    }
}

$mountPath=Join-Path $BuildWorkspace 'Mount'
$mountedImages=@(Get-WindowsImage -Mounted -ErrorAction SilentlyContinue | Where-Object {
    [string]::Equals([IO.Path]::GetFullPath($_.MountPath),[IO.Path]::GetFullPath($mountPath),[StringComparison]::OrdinalIgnoreCase)
})
if($mountedImages.Count -gt 0){
    throw "The staged build still has a mounted DISM image at $mountPath. Do not finalize it until that image is safely dismounted."
}

$metadataScript=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $metadataScript -PathType Leaf)){throw "REA image metadata helper is missing: $metadataScript"}
. $metadataScript
$esd=Join-Path $stage 'sources\install.esd'
$bootWimPath=Join-Path $stage 'sources\boot.wim'
$esdImages=@(Get-WindowsImage -ImagePath $esd -ErrorAction Stop)
if($esdImages.Count -ne 1 -or [int]$esdImages[0].ImageIndex -ne 1){
    throw "The staged install.esd must contain exactly one image at index 1. Found $($esdImages.Count) image(s)."
}
$finalMetadata=Get-REAImageMetadata -ImagePath $esd -Index 1
if($finalMetadata.Architecture -notmatch 'x64' -or $finalMetadata.ImageName -ne $manifest.ImageName){
    throw 'The staged install.esd metadata does not match the selected x64 image in the build manifest.'
}

$stageTrimmed=[IO.Path]::GetFullPath($stage).TrimEnd([char[]]@('\','/'))
if($OutputIso.StartsWith($stageTrimmed+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)){
    throw 'The output ISO must not be written inside the staged media directory.'
}

$stageFiles=@(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
$stagedMediaBytes=[int64]0
if($stageFiles.Count -gt 0){$stagedMediaBytes=[int64](($stageFiles | Measure-Object -Property Length -Sum).Sum)}
$installEsdBytes=[int64](Get-Item -LiteralPath $esd).Length
$bootWimBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
$otherSetupFilesBytes=[int64]($stagedMediaBytes-$installEsdBytes-$bootWimBytes)
$largestSetupFiles=@($stageFiles | Sort-Object Length -Descending | Select-Object -First 100 | ForEach-Object {
    [pscustomobject]@{Path=$_.FullName.Substring($stage.Length).TrimStart('\');Bytes=[int64]$_.Length}
})
$topLevelDirectories=@(Get-ChildItem -LiteralPath $stage -Directory -Force | ForEach-Object {
    $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force)
    $directoryBytes=[int64]0
    if($directoryFiles.Count -gt 0){$directoryBytes=[int64](($directoryFiles | Measure-Object Length -Sum).Sum)}
    [pscustomobject]@{Directory=$_.Name;Bytes=$directoryBytes;Files=$directoryFiles.Count}
} | Sort-Object Bytes -Descending)

$targetISOSizeGB=[double]$manifest.TargetISOSizeGB
$targetISOSizeMinGB=if($null -ne $manifest.PSObject.Properties['TargetISOSizeMinGB']){[double]$manifest.TargetISOSizeMinGB}else{$targetISOSizeGB}
$targetISOSizeMaxGB=if($null -ne $manifest.PSObject.Properties['TargetISOSizeMaxGB']){[double]$manifest.TargetISOSizeMaxGB}else{$targetISOSizeGB}
$targetISOSizeBytes=[int64]([math]::Round($targetISOSizeGB*$reaDecimalGigabyteBytes))
$sourceSxsFiles=[int]$manifest.SourceSxsFiles
$sxsRemainingFileCount=[int]$manifest.SourcesSxsRemainingFiles
$netFx3OtherFilesPreserved=[int]$manifest.NetFx3OtherSxsFilesPreserved
if($null -ne $manifest.PSObject.Properties['NetFx3SetupPayloadFilesOmitted']){
    $netFx3PayloadFiles=[int]$manifest.NetFx3SetupPayloadFilesOmitted
}else{
    # Backward compatibility for workspaces created before the count was
    # persisted. REA removes only recognized NetFx3 CABs from sources\sxs.
    $netFx3PayloadFiles=[int][math]::Max([int64]0,[int64]($sourceSxsFiles-$sxsRemainingFileCount))
}
$sourceInstallImageBytes=[int64]$manifest.SourceInstallImageBytes
$sourceBootWimBytes=[int64]$manifest.SourceBootWimBytes
$bootWimSavedBytes=[int64][math]::Max([int64]0,[int64]($sourceBootWimBytes-$bootWimBytes))
$bootWimShrunk=[bool]($bootWimBytes -lt $sourceBootWimBytes)
$bootWimShrinkReason=if($bootWimShrunk){
    'Reused staged boot.wim is smaller than the original source boot.wim.'
}else{
    'No boot.wim size reduction is inferred from the source/staged byte comparison.'
}
$enablementPackageApplied=[bool]($manifest.EnablementPackage -eq 'KB5121794')
$enablementPackageState=if($enablementPackageApplied){
    'Verified during original build; exact CBS state was not persisted in the staging manifest.'
}else{
    'Native 26H2 image'
}

if(-not $UseExistingIso){
$outDir=Split-Path -Parent $OutputIso
if(-not (Test-Path -LiteralPath $outDir -PathType Container)){New-Item -ItemType Directory -Force -Path $outDir | Out-Null}
$outDrive=[IO.Path]::GetPathRoot($outDir)
$outDriveInfo=[System.IO.DriveInfo]::new($outDrive)
if(-not $outDriveInfo.IsReady){throw "Output volume is not ready: $outDrive"}
$requiredOutputBytes=[int64]($stagedMediaBytes+1GB)
if($outDriveInfo.AvailableFreeSpace -lt $requiredOutputBytes){
    throw ("The output volume needs at least {0:N1} GB free to finalize this staged ISO. Available: {1:N1} GB." -f ($requiredOutputBytes/1GB),($outDriveInfo.AvailableFreeSpace/1GB))
}

$oscdimg=(Get-Command oscdimg.exe -ErrorAction SilentlyContinue).Source
if(-not $oscdimg){
    $adkKey='HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots'
    $adk=Get-ItemProperty $adkKey -ErrorAction SilentlyContinue
    $kitsRoot=if($adk.KitsRoot10){$adk.KitsRoot10}else{'C:\Program Files (x86)\Windows Kits\10\'}
    $candidate=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe'
    if(Test-Path -LiteralPath $candidate -PathType Leaf){$oscdimg=$candidate}
}
if(-not $oscdimg){throw 'oscdimg.exe not found. Install Microsoft ADK Deployment Tools before finalizing the staged ISO.'}

}

$boot=Join-Path $stage 'boot\etfsboot.com'
$efi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
$bootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $boot,$efi)
$isoBuildTempPath=$OutputIso+'.'+[guid]::NewGuid().ToString('N')+'.partial.iso'
$reportTempPath=$reportPath+'.'+[guid]::NewGuid().ToString('N')+'.partial'
$markerTempPath=$buildMarkerPath+'.'+[guid]::NewGuid().ToString('N')+'.partial'
try {
    if($UseExistingIso){
        # The builder may already have published a valid ISO before a later report-only failure.
        # Reuse that exact file and recover the missing report without rebuilding or remastering.
        Write-Host 'Recovering the build report for the existing completed ISO; DISM and oscdimg will not be rerun.' -ForegroundColor Cyan
        $outTemp=Get-Item -LiteralPath $OutputIso
        if([int64]$outTemp.Length -gt $reaAbsoluteMaximumIsoBytes){
            throw ("Existing ISO exceeds REA's hard 3 GB maximum by {0:N0} bytes; report recovery is refused." -f ([int64]$outTemp.Length-$reaAbsoluteMaximumIsoBytes))
        }
        $outHash=(Get-FileHash -LiteralPath $OutputIso -Algorithm SHA256).Hash
    }else{
        # -o performs duplicate-file optimization. -oi is incompatible with -u2
        # on the ADK Oscdimg tool, so the UDF-only image deliberately omits -oi.
        $oscdimgArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$bootArg,$stage,$isoBuildTempPath)
        Write-Host 'Finalizing the existing staged REA media; DISM servicing will not be repeated.' -ForegroundColor Cyan
        Write-Host "Staging workspace: $BuildWorkspace" -ForegroundColor DarkGray
        & $oscdimg @oscdimgArgs
        $oscdimgExitCode=$LASTEXITCODE
        if($oscdimgExitCode -ne 0){throw "oscdimg failed: $oscdimgExitCode"}
        if(-not (Test-Path -LiteralPath $isoBuildTempPath -PathType Leaf)){
            throw 'oscdimg returned success but did not create its temporary ISO output.'
        }
    
        $outTemp=Get-Item -LiteralPath $isoBuildTempPath
        $targetMaxBytes=[int64][math]::Min($reaAbsoluteMaximumIsoBytes,[math]::Floor($targetISOSizeMaxGB*$reaDecimalGigabyteBytes))
        if([int64]$outTemp.Length -gt $targetMaxBytes){
            $gapBytes=[int64]($outTemp.Length-$targetMaxBytes)
            $failedSizeReport=[ordered]@{
                Project='REA';Version=[string]$manifest.Version;BuildDate=(Get-Date).ToString('o')
                Status='FailedISOSizeLimit';OutputCandidateBytes=[int64]$outTemp.Length
                MaximumAllowedBytes=$targetMaxBytes;GapBytes=$gapBytes;GapGiB=[math]::Round($gapBytes/1GB,3)
                RemovalGroupMeasurements=@($manifest.RemovalGroupMeasurements)
                MandatoryRequirementValidation=$manifest.MandatoryRequirementValidation
                MandatoryComponentsChanged=$false;PublishBlocked=$true
            }
            if(-not (Test-Path -LiteralPath $reportPath)){$failedSizeReport | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $reportPath -Encoding UTF8}
            throw ("REA finalization blocked: candidate exceeds 3 GB by {0:N0} bytes; temporary ISO will not be published." -f $gapBytes)
        }
        $outHash=(Get-FileHash -LiteralPath $isoBuildTempPath -Algorithm SHA256).Hash
    }
    $buildReport=[ordered]@{
        Project='REA';Version=[string]$manifest.Version;BuildDate=(Get-Date).ToString('o')
        BuildCompletionMode=$(if($UseExistingIso){'ReportRecoveredFromExistingISO'}else{'FinalizedFromExistingStagedMedia'})
        ConfigSHA256=$configHash
        ReleaseReadiness=[ordered]@{Status='CandidatePendingNativeValidation';OfflineImageIntegrity='Checked';NativeInstallation='NotRun';WindowsUpdate='NotRun';AntiCheatCompatibility='NotRun';HardwareLatencyAndFrametime='NotRun'}
        ReportUnavailableFields=@('EnablementPackageStateExactCBSState','SkippedOptionalFeatures','InstalledCapabilitiesBeforeCleanup')
        RemovalGroupMeasurements=@($manifest.RemovalGroupMeasurements)
        MandatoryRequirementValidation=$manifest.MandatoryRequirementValidation
        ComponentStorePreserved=[bool]$manifest.ComponentStorePreserved
        KeepDefenderPayload=[bool]$(if($null -ne $manifest.PSObject.Properties['KeepDefenderPayload']){$manifest.KeepDefenderPayload}else{$true})
        EnableDefenderByDefault=[bool]$(if($null -ne $manifest.PSObject.Properties['EnableDefenderByDefault']){$manifest.EnableDefenderByDefault}else{$true})
        DefenderUserCanOptOut=[bool]$(if($null -ne $manifest.PSObject.Properties['DefenderUserCanOptOut']){$manifest.DefenderUserCanOptOut}else{$false})
        SourceISO=(Split-Path $sourceIsoFullPath -Leaf);SourceSHA256=$sourceHash;SourceISOBytes=$sourceIsoBytes
        SourceMediaBytes=[int64]$manifest.SourceMediaBytes;SourceMediaFileCount=[int]$manifest.SourceMediaFileCount
        SourceInstallImage=[string]$manifest.ImageName;SourceInstallImageBytes=$sourceInstallImageBytes
        SourceBootWimBytes=$sourceBootWimBytes;SourceOtherSetupFilesBytes=[int64]$manifest.SourceOtherSetupFilesBytes
        SourceSxsFiles=$sourceSxsFiles;SourceSxsBytes=[int64]$manifest.SourceSxsBytes
        SourceLangpacksFiles=[int]$manifest.SourceLangpacksFiles;SourceLangpacksBytes=[int64]$manifest.SourceLangpacksBytes
        SourceLargestMediaFiles=$manifest.SourceLargestMediaFiles;SourceTopLevelDirectorySizes=$manifest.SourceTopLevelDirectorySizes
        TargetISOSizeGB=$targetISOSizeGB;TargetISOSizeBytes=$targetISOSizeBytes
        TargetISOSizeMinGB=$targetISOSizeMinGB;TargetISOSizeMaxGB=$targetISOSizeMaxGB
        TargetISOSizeInAcceptedRange=[bool]($outTemp.Length -ge ($targetISOSizeMinGB*$reaDecimalGigabyteBytes) -and $outTemp.Length -le [math]::Min($reaAbsoluteMaximumIsoBytes,($targetISOSizeMaxGB*$reaDecimalGigabyteBytes)))
        SetupEastAsianBootFontsRemovedFiles=[int]$(if($null -ne $manifest.PSObject.Properties['SetupEastAsianBootFontsRemovedFiles']){$manifest.SetupEastAsianBootFontsRemovedFiles}else{0})
        SetupEastAsianBootFontsRemovedBytes=[int64]$(if($null -ne $manifest.PSObject.Properties['SetupEastAsianBootFontsRemovedBytes']){$manifest.SetupEastAsianBootFontsRemovedBytes}else{0})
        SetupEastAsianBootFontsRemovedFilesList=@($manifest.SetupEastAsianBootFontsRemovedFilesList)
        RemoveEastAsianFontCapabilities=[bool]$manifest.RemoveEastAsianFontCapabilities
        RemoveEastAsianBootFonts=[bool]$manifest.RemoveEastAsianBootFonts
        RemoveLegacyDeviceDrivers=[bool]$manifest.RemoveLegacyDeviceDrivers
        RemoveWindowsHelloFaceCapability=[bool]$manifest.RemoveWindowsHelloFaceCapability
        Edition=[string]$manifest.ImageName;BaseImageVersion=[string]$manifest.BaseImageVersion;FinalServicedImageVersion=[string]$finalMetadata.Version
        ImageLanguages=$manifest.ImageLanguages;PrimaryImageLanguage=$manifest.PrimaryImageLanguage
        SetupLangpacksRemovedFiles=[int]$manifest.SetupLangpacksRemovedFiles
        SetupLangpacksRemovedBytes=[int64]$manifest.SetupLangpacksRemovedBytes
        SetupLangpacksRemovedFilesList=@($manifest.SetupLangpacksRemovedFilesList)
        SetupLangpacksUnclassifiedFiles=[int]$manifest.SetupLangpacksUnclassifiedFiles
        SetupLangpacksPruningStatus=[string]$manifest.SetupLangpacksPruningStatus
        SetupLangIniRegenerated=[bool]$manifest.SetupLangIniRegenerated
        SetupLangpacksFileCount=[int]$manifest.SetupLangpacksFileCount
        SetupLangpacksBytes=[int64]$manifest.SetupLangpacksBytes
        TargetRelease=[string]$manifest.TargetRelease;EnablementPackage=[string]$manifest.EnablementPackage
        EnablementPackageApplied=$enablementPackageApplied;EnablementPackageState=$enablementPackageState
        EnablementPackageSHA256=$manifest.EnablementPackageSha256
        ResetBaseApplied=[bool]$(if($null -ne $manifest.PSObject.Properties['ResetBaseApplied']){$manifest.ResetBaseApplied}else{$manifest.ResetBase})
        ComponentCleanupSucceeded=[bool]$(if($null -ne $manifest.PSObject.Properties['ComponentCleanupSucceeded']){$manifest.ComponentCleanupSucceeded}else{$false})
        ComponentCleanupExitCode=[int]$(if($null -ne $manifest.PSObject.Properties['ComponentCleanupExitCode']){$manifest.ComponentCleanupExitCode}else{-1})
        ComponentCleanupWarnings=$(if($null -ne $manifest.PSObject.Properties['ComponentCleanupWarnings']){@($manifest.ComponentCleanupWarnings)}else{@()})
        RemovedProvisionedApps=@($manifest.RemovedProvisionedApps)
        SkippedProvisionedApps=$(if($null -ne $manifest.PSObject.Properties['SkippedProvisionedApps']){@($manifest.SkippedProvisionedApps)}else{@()})
        SkippedInventoryOperations=$(if($null -ne $manifest.PSObject.Properties['SkippedInventoryOperations']){@($manifest.SkippedInventoryOperations)}else{@()})
        BeforeInventoryStatus=$(if($null -ne $manifest.PSObject.Properties['BeforeInventoryStatus']){[string]$manifest.BeforeInventoryStatus}else{'LegacyOrUnavailable'})
        AfterInventoryStatus=$(if($null -ne $manifest.PSObject.Properties['AfterInventoryStatus']){[string]$manifest.AfterInventoryStatus}else{'LegacyOrUnavailable'})
        OneDriveSetupBefore=$(if($null -ne $manifest.PSObject.Properties['OneDriveSetupBefore']){@($manifest.OneDriveSetupBefore)}else{@()})
        RemovedOneDriveSetup=$(if($null -ne $manifest.PSObject.Properties['RemovedOneDriveSetup']){@($manifest.RemovedOneDriveSetup)}else{@()})
        SkippedOneDriveSetup=$(if($null -ne $manifest.PSObject.Properties['SkippedOneDriveSetup']){@($manifest.SkippedOneDriveSetup)}else{@()})
        OneDriveSetupBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties['OneDriveSetupBytesRemoved']){$manifest.OneDriveSetupBytesRemoved}else{0})
        EdgePayloadRemovalStatus=$(if($null -ne $manifest.PSObject.Properties['EdgePayloadRemovalStatus']){[string]$manifest.EdgePayloadRemovalStatus}else{'NotRecordedByLegacyBuild'})
        EdgePayloadRemovalReason=$(if($null -ne $manifest.PSObject.Properties['EdgePayloadRemovalReason']){[string]$manifest.EdgePayloadRemovalReason}else{'Legacy staging manifest does not contain offline Edge removal assessment.'})
        EdgeBrowserPayloadBefore=$(if($null -ne $manifest.PSObject.Properties['EdgeBrowserPayloadBefore']){@($manifest.EdgeBrowserPayloadBefore)}else{@()})
        RemovedEdgeBrowserPayloads=$(if($null -ne $manifest.PSObject.Properties['RemovedEdgeBrowserPayloads']){@($manifest.RemovedEdgeBrowserPayloads)}else{@()})
        EdgeReparsePointsRemoved=$(if($null -ne $manifest.PSObject.Properties['EdgeReparsePointsRemoved']){@($manifest.EdgeReparsePointsRemoved)}else{@()})
        EdgeVolatilePathsSkipped=$(if($null -ne $manifest.PSObject.Properties['EdgeVolatilePathsSkipped']){@($manifest.EdgeVolatilePathsSkipped)}else{@()})
        EdgeBrowserPayloadBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties['EdgeBrowserPayloadBytesRemoved']){$manifest.EdgeBrowserPayloadBytesRemoved}else{0})
        WebView2RetainedAfterOfflineCleanup=[bool]$(if($null -ne $manifest.PSObject.Properties['WebView2RetainedAfterOfflineCleanup']){$manifest.WebView2RetainedAfterOfflineCleanup}else{$false})
        EdgePostCleanupWarnings=$(if($null -ne $manifest.PSObject.Properties['EdgePostCleanupWarnings']){@($manifest.EdgePostCleanupWarnings)}else{@()})
        RemovedCapabilities=@($manifest.RemovedCapabilities)
        SkippedCapabilities=$(if($null -ne $manifest.PSObject.Properties['SkippedCapabilities']){@($manifest.SkippedCapabilities)}else{@()})
        RemovedOptionalFeatures=@($manifest.RemovedOptionalFeatures)
        RemovedDeviceDrivers=@($manifest.RemovedDeviceDrivers)
        SkippedDeviceDrivers=$(if($null -ne $manifest.PSObject.Properties['SkippedDeviceDrivers']){@($manifest.SkippedDeviceDrivers)}else{@()})
        ComponentInventoryBefore=$manifest.ComponentInventoryBefore
        ComponentInventoryAfter=$manifest.ComponentInventoryAfter
        PreservedInboxDeviceDrivers=@($manifest.PreservedInboxDeviceDrivers)
        SkippedBootCriticalDeviceDrivers=@($manifest.SkippedBootCriticalDeviceDrivers)
        SkippedOfflineServices=$(if($null -ne $manifest.PSObject.Properties['SkippedOfflineServices']){@($manifest.SkippedOfflineServices)}else{@()})
        SkippedOptionalFeatures=$(if($null -ne $manifest.PSObject.Properties['SkippedOptionalFeatures']){@($manifest.SkippedOptionalFeatures)}else{@()})
        InstalledCapabilitiesBeforeCleanup=$(if($null -ne $manifest.PSObject.Properties['InstalledCapabilitiesBeforeCleanup']){@($manifest.InstalledCapabilitiesBeforeCleanup)}else{@()})
        RemovedLanguageCompanionCapabilities=[bool]$manifest.RemoveLanguageCompanionCapabilities
        NetFx3SetupPayloadOmitted=[bool]$manifest.NetFx3SetupPayloadOmitted
        NetFx3SetupPayloadFilesOmitted=$netFx3PayloadFiles
        NetFx3SetupPayloadBytesOmitted=[int64]$manifest.NetFx3SetupPayloadBytesOmitted
        SourcesSxsRemainingFiles=$sxsRemainingFileCount;SourcesSxsRemainingBytes=[int64]$manifest.SourcesSxsRemainingBytes
        NetFx3OtherSxsFilesPreserved=$netFx3OtherFilesPreserved
        WinREBytesRemoved=[int64]$manifest.WinREBytesRemoved
        AppxPackageOptimizationAttempted=[bool]$manifest.AppxPackageOptimizationAttempted
        AppxPackageOptimizationSucceeded=[bool]$manifest.AppxPackageOptimizationSucceeded
        AppxPackageOptimizationExitCode=[int]$manifest.AppxPackageOptimizationExitCode
        InstallESDBytes=$installEsdBytes;BootWimBytes=$bootWimBytes
        BootWimBeforeBytes=$sourceBootWimBytes;BootWimAfterBytes=$bootWimBytes
        BootWimSavedBytes=$bootWimSavedBytes;BootWimShrunk=$bootWimShrunk
        BootWimOptimizationEnabled=[bool]$manifest.ShrinkBootImage;BootWimShrinkReason=$bootWimShrinkReason
        OtherSetupFilesBytes=$otherSetupFilesBytes;StagedMediaBytes=$stagedMediaBytes
        SourceToStagedMediaReductionBytes=[int64]([int64]$manifest.SourceMediaBytes-$stagedMediaBytes)
        ISOContainerDeltaBytes=[int64]($outTemp.Length-$stagedMediaBytes)
        LargestSetupFiles=$largestSetupFiles;TopLevelDirectorySizes=$topLevelDirectories
        SourceInstallImageReductionBytes=[int64]($sourceInstallImageBytes-$installEsdBytes)
        ISOSizeReductionBytes=[int64]($sourceIsoBytes-$outTemp.Length)
        TargetISOSizeGapBytes=[int64][math]::Max([int64]0,[int64]($outTemp.Length-$targetISOSizeBytes))
        TargetISOSizeReached=[bool]($outTemp.Length -le $targetISOSizeBytes)
        ISOSizeReductionPercent=$(if($sourceIsoBytes -gt 0){[math]::Round((($sourceIsoBytes-$outTemp.Length)/$sourceIsoBytes)*100,2)}else{0})
        OutputISO=$OutputIso;OutputBytes=$outTemp.Length;OutputGB=[math]::Round($outTemp.Length/$reaDecimalGigabyteBytes,3);OutputGiB=[math]::Round($outTemp.Length/1GB,3);OutputSHA256=$outHash
        RecoveryImageRemovalRequested=[bool]$manifest.RemoveWinRERequested
        RecoveryImageRemoved=[bool]$manifest.WinRERemoved
    }
    $buildReport | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $reportTempPath -Encoding UTF8

    if(-not $UseExistingIso){
        if(Test-Path -LiteralPath $OutputIso){throw "Refusing to overwrite an ISO created during finalization: $OutputIso"}
        [IO.File]::Move($isoBuildTempPath,$OutputIso)

        $buildMarker=[ordered]@{
            Project='REA'
            ManagedBy='REA-ISO-Publisher'
            SchemaVersion=1
            SourceSHA256=$sourceHash
            ConfigSHA256=$configHash
            OutputISO=$OutputIso
            OutputSHA256=$outHash
            BuildWorkspace=$BuildWorkspace
            BuildManifestSHA256=(Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash
            CreatedAt=(Get-Date).ToString('o')
        }
        $buildMarker | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $markerTempPath -Encoding UTF8
        if(Test-Path -LiteralPath $buildMarkerPath){throw "Refusing to overwrite a build marker created during finalization: $buildMarkerPath"}
        [IO.File]::Move($markerTempPath,$buildMarkerPath)
    }
    if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite a report created during finalization: $reportPath"}
    [IO.File]::Move($reportTempPath,$reportPath)
}
finally {
    if(Test-Path -LiteralPath $isoBuildTempPath){Remove-Item -LiteralPath $isoBuildTempPath -Force -ErrorAction SilentlyContinue}
    if(Test-Path -LiteralPath $reportTempPath){Remove-Item -LiteralPath $reportTempPath -Force -ErrorAction SilentlyContinue}
    if(Test-Path -LiteralPath $markerTempPath){Remove-Item -LiteralPath $markerTempPath -Force -ErrorAction SilentlyContinue}
}
Write-Host $(if($UseExistingIso){"REA build report recovered for the existing ISO: $OutputIso"}else{"REA ISO finalized from existing staged media: $OutputIso"}) -ForegroundColor Green
Write-Host "SHA256: $outHash" -ForegroundColor Green
Write-Host "Build report: $reportPath" -ForegroundColor Green
Write-Host 'The existing DISM-optimized staged workspace was retained; no DISM servicing was repeated.' -ForegroundColor Green
