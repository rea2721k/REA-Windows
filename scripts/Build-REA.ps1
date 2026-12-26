[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path $_ -PathType Leaf})][string]$SourceIso,
    [Parameter(Mandatory=$true)][ValidateRange(1,50)][int]$ImageIndex,
    [Parameter(Mandatory=$true)][string]$OutputIso,
    [string]$SourceMediaPath,
    [string]$WorkRoot = (Join-Path $PSScriptRoot '..\work')
)
$ErrorActionPreference = 'Stop'

# Resolve and protect every build output before extracting media or servicing the image.
$sourceIsoFullPath=[IO.Path]::GetFullPath($SourceIso)
$outputIsoFullPath=[IO.Path]::GetFullPath($OutputIso)
if([string]::Equals($sourceIsoFullPath,$outputIsoFullPath,[StringComparison]::OrdinalIgnoreCase)){
    throw 'The output ISO path cannot be the same as the source ISO path.'
}
$OutputIso=$outputIsoFullPath
$reportDirectory=Split-Path -Parent $OutputIso
$reportBaseName=[IO.Path]::GetFileNameWithoutExtension($OutputIso)
if([string]::IsNullOrWhiteSpace($reportBaseName)){throw 'The output ISO must have a valid filename.'}
$reportPath=Join-Path $reportDirectory ($reportBaseName+'.BuildReport.json')
$buildMarkerPath=Join-Path $reportDirectory ($reportBaseName+'.BuildMarker.json')
if(Test-Path -LiteralPath $OutputIso){
    throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
}
if(Test-Path -LiteralPath $reportPath){
    throw "Refusing to overwrite an existing build report. Choose a new output filename: $reportPath"
}
if(Test-Path -LiteralPath $buildMarkerPath){
    throw "Refusing to overwrite an existing build marker. Choose a new output filename: $buildMarkerPath"
}
$reaConfigPath=Join-Path $PSScriptRoot '..\config\rea.json'
if(-not (Test-Path -LiteralPath $reaConfigPath)){throw "REA build configuration is missing: $reaConfigPath"}
try{$reaConfig=Get-Content -LiteralPath $reaConfigPath -Raw | ConvertFrom-Json -ErrorAction Stop}catch{throw "REA build configuration is invalid: $($_.Exception.Message)"}
$reaConfigHash=(Get-FileHash -LiteralPath $reaConfigPath -Algorithm SHA256).Hash
$requiredMandatoryComponents=@(
    'WindowsUpdate','CumulativeUpdateServicing','MicrosoftStore','AppX','AppInstaller',
    'VBS','HVCI','SecureBootSupport','TPMSupport','WMI','CodeIntegrity','WebView2',
    'Network','WiFi','Audio','Bluetooth'
)
foreach($componentName in $requiredMandatoryComponents){
    if($null -eq $reaConfig.MandatoryComponents.$componentName -or -not [bool]$reaConfig.MandatoryComponents.$componentName){
        throw "Mandatory component preservation must remain enabled in config/rea.json: $componentName"
    }
}
if(-not [bool]$reaConfig.KeepDefender){throw 'Defender payload must remain installed; use EnableDefender to control the default state.'}
if(-not [bool]$reaConfig.DefenderOption.DefaultEnabled -or [bool]$reaConfig.DefenderOption.RemoveDefenderPayload){
    throw 'Defender must default to enabled and its payload must not be removed.'
}

if([bool]$reaConfig.ResetBaseDefault -or [bool]$reaConfig.RemoveNetFx3SetupPayloadDefault -or [bool]$reaConfig.DisableSystemRestore -or [string]$reaConfig.CompactOS -ne 'Default'){
    throw 'REA must preserve component-store rollback, local .NET 3.5 sources and System Restore, and leave CompactOS at the Windows default.'
}
$prohibitedRemovalSettings=@(
    'RemoveLegacyDeviceDriversDefault','RemoveWindowsHelloFaceCapabilityDefault',
    'DisableBiometrics','DisableWIAService','DisableInfraredService','DisableFloppyService',
    'DisableModemClass','DisableNotificationCenter','HideOptionalFeaturesUI','DisableHibernation'
)
foreach($settingName in $prohibitedRemovalSettings){
    if([bool]$reaConfig.$settingName){throw "The REA removal allow-list does not permit this setting: $settingName"}
}
$allowedRemovalGroups=@('ConsumerApps','OneDrive','EdgeBrowser','EastAsianFonts','UnusedLanguages','WinRE')
$configuredRemovalGroups=@($reaConfig.RequiredRemovalGroups | ForEach-Object {[string]$_})
if($configuredRemovalGroups.Count -ne $allowedRemovalGroups.Count -or @($configuredRemovalGroups | Where-Object {$_ -notin $allowedRemovalGroups}).Count -gt 0 -or @($allowedRemovalGroups | Where-Object {$_ -notin $configuredRemovalGroups}).Count -gt 0){
    throw 'REA RequiredRemovalGroups must exactly match ConsumerApps, OneDrive, EdgeBrowser, EastAsianFonts, UnusedLanguages and WinRE.'
}
if(-not [bool]$reaConfig.MeasureRemovalGroups){throw 'REA must measure each permitted removal group using recovery-compressed ESD exports.'}
if($reaConfig.UAC.EnableLUA -ne 1 -or $reaConfig.UAC.ConsentPromptBehaviorAdmin -ne 5 -or $reaConfig.UAC.ConsentPromptBehaviorUser -ne 3){
    throw 'REA must preserve UAC/LUA and standard administrator/user elevation prompts.'
}
foreach($requiredConfigName in @('RemoveWinRE','RemoveConsumerProvisionedApps','RemoveOneDrive','RemoveEdgeBrowserOffline','KeepWebView2','KeepMicrosoftStore','KeepAppInstaller','KeepDefender','EnableDefender','KeepFirewall','KeepSmartScreen','KeepWindowsUpdate','KeepVBS','KeepHVCI','KeepSecureBootSupport','KeepTPMSupport','KeepWMI','KeepCodeIntegrity','KeepNetwork','KeepWiFi','KeepAudio','KeepBluetooth','MandatoryComponents','DefenderOption','MeasureRemovalGroups','DisableBiometrics','DisableWIAService','DisableInfraredService','DisableFloppyService','DisableModemClass','HideOptionalFeaturesUI','DisableNotificationCenter','ResetBaseDefault','RemoveLanguageCompanionCapabilities','RemoveEastAsianFontCapabilitiesDefault','RemoveEastAsianBootFontsDefault','RemoveLegacyDeviceDriversDefault','RemoveWindowsHelloFaceCapabilityDefault','RemoveNetFx3SetupPayloadDefault','ShrinkBootImageDefault','TargetISOSizeGB','TargetISOSizeMinGB','TargetISOSizeMaxGB')){
    if($null -eq $reaConfig.$requiredConfigName){throw "REA build configuration is missing required setting: $requiredConfigName"}
}
$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB
$targetISOSizeMinGB=[double]$reaConfig.TargetISOSizeMinGB
$targetISOSizeMaxGB=[double]$reaConfig.TargetISOSizeMaxGB
if($targetISOSizeMinGB -le 0 -or $targetISOSizeMaxGB -le $targetISOSizeMinGB -or $targetISOSizeMaxGB -gt 3){throw 'REA release ISO maximum must be positive, ordered, and no more than 3 decimal GB.'}
if($targetISOSizeGB -lt $targetISOSizeMinGB -or $targetISOSizeGB -gt $targetISOSizeMaxGB){throw 'TargetISOSizeGB must fall within the configured accepted range.'}
$reaDecimalGigabyteBytes=[int64]1000000000
$targetISOSizeBytes=[int64]([math]::Round($targetISOSizeGB * $reaDecimalGigabyteBytes))
$reaAbsoluteMaximumIsoBytes=[int64]3000000000
$keepWinRE=-not [bool]$reaConfig.RemoveWinRE
$enableDefender=[bool]$reaConfig.EnableDefender
$skipAppCleanup=-not [bool]$reaConfig.RemoveConsumerProvisionedApps
$removeOneDriveSetup=[bool]$reaConfig.RemoveOneDrive
$removeEdgeBrowserPayload=[bool]$reaConfig.RemoveEdgeBrowserOffline
$ResetBase=[bool]$reaConfig.ResetBaseDefault
$removeLanguageCompanionCapabilities=[bool]$reaConfig.RemoveLanguageCompanionCapabilities
$omitNetFx3SetupPayload=[bool]$reaConfig.RemoveNetFx3SetupPayloadDefault
$shrinkBootImage=[bool]$reaConfig.ShrinkBootImageDefault
$removeEastAsianFontCapabilities=[bool]$reaConfig.RemoveEastAsianFontCapabilitiesDefault
$removeEastAsianBootFonts=[bool]$reaConfig.RemoveEastAsianBootFontsDefault
$removeLegacyDeviceDrivers=[bool]$reaConfig.RemoveLegacyDeviceDriversDefault
$removeWindowsHelloFaceCapability=[bool]$reaConfig.RemoveWindowsHelloFaceCapabilityDefault
$disableBiometricsService=[bool]$reaConfig.DisableBiometrics
$disableWIAService=[bool]$reaConfig.DisableWIAService
$disableInfraredService=[bool]$reaConfig.DisableInfraredService
$disableFloppyService=[bool]$reaConfig.DisableFloppyService
function Assert-Admin {
    $p=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run from an elevated PowerShell session.'}
}
Assert-Admin
Import-Module Dism -ErrorAction Stop
$imageMetadataScript=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $imageMetadataScript)){throw "REA image metadata helper is missing: $imageMetadataScript"}
. $imageMetadataScript
$enablementScript=Join-Path $PSScriptRoot 'Install-REA-26H2Enablement.ps1'
if(-not (Test-Path -LiteralPath $enablementScript)){throw "REA 26H2 enablement helper missing: $enablementScript"}
. $enablementScript
$oscdimg=(Get-Command oscdimg.exe -ErrorAction SilentlyContinue).Source
if(-not $oscdimg){
    $adkKey='HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots'
    $adk=Get-ItemProperty $adkKey -ErrorAction SilentlyContinue
    $kitsRoot=if($adk.KitsRoot10){$adk.KitsRoot10}else{'C:\Program Files (x86)\Windows Kits\10\'}
    $candidate=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe'
    if(Test-Path $candidate){$oscdimg=$candidate;$env:Path=(Split-Path $candidate -Parent)+';'+$env:Path}
}
if(-not $oscdimg){throw 'oscdimg.exe not found. Run scripts\Install-REA-BuildHost.ps1 first.'}
$sourceHash=(Get-FileHash -LiteralPath $SourceIso -Algorithm SHA256).Hash
$sourceIsoBytes=[int64](Get-Item -LiteralPath $SourceIso).Length

# Never use WorkRoot itself as a destructive workspace. Allocate a new, uniquely
# named REA-owned child so existing user data and previous build folders are untouched.
$workRootFullPath=[IO.Path]::GetFullPath($WorkRoot)
$workRootDrive=[IO.Path]::GetPathRoot($workRootFullPath)
$workRootTrimmed=$workRootFullPath.TrimEnd([char[]]@('\','/'))
$workRootDriveTrimmed=$workRootDrive.TrimEnd([char[]]@('\','/'))
if([string]::IsNullOrWhiteSpace($workRootTrimmed) -or
   [string]::Equals($workRootTrimmed,$workRootDriveTrimmed,[StringComparison]::OrdinalIgnoreCase)){
    throw "WorkRoot cannot be a filesystem root: $workRootFullPath"
}
$null=New-Item -ItemType Directory -Force -Path $workRootFullPath
$workRootResolved=(Resolve-Path -LiteralPath $workRootFullPath).Path
$buildRunName='REA-Build-{0}-{1}-{2}' -f $sourceHash.Substring(0,12),(Get-Date -Format 'yyyyMMdd-HHmmss'),([guid]::NewGuid().ToString('N').Substring(0,8))
$work=Join-Path $workRootResolved $buildRunName
New-Item -ItemType Directory -Path $work -ErrorAction Stop | Out-Null
$workDrive=[IO.Path]::GetPathRoot($work)
$workDriveInfo=[System.IO.DriveInfo]::new($workDrive)
if(-not $workDriveInfo.IsReady){throw "Build workspace volume is not ready: $workDrive"}
$workFreeGB=[math]::Round($workDriveInfo.AvailableFreeSpace/1GB,1)
if($workFreeGB -lt 30){throw "At least 30 GB free space is required for the Windows image build. Current free space: $workFreeGB GB on $workDrive."}
$workMarker=[ordered]@{
    Project='REA';ManagedBy='REA-Build';SchemaVersion=1
    BuildId=$buildRunName;SourceSHA256=$sourceHash;ConfigSHA256=$reaConfigHash;CreatedAt=(Get-Date).ToString('o')
}
$workMarker | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath (Join-Path $work '.rea-build-work.json') -Encoding UTF8

if(-not $SourceMediaPath){
    $SourceMediaPath=Join-Path $work 'SourceMedia'
    $sourceHelper=Join-Path $PSScriptRoot 'Prepare-REA-SourceMedia.ps1'
    if(-not (Test-Path -LiteralPath $sourceHelper)){throw "ISO extraction helper missing: $sourceHelper"}
    & $sourceHelper -SourceIso $SourceIso -DestinationPath $SourceMediaPath | Out-Null
}
$SourceMediaPath=[IO.Path]::GetFullPath($SourceMediaPath)
if(-not (Test-Path -LiteralPath $SourceMediaPath -PathType Container)){throw "Extracted source media path not found: $SourceMediaPath"}
$sourceMediaTrimmed=$SourceMediaPath.TrimEnd([char[]]@('\','/'))
if([string]::Equals($work.TrimEnd([char[]]@('\','/')),$sourceMediaTrimmed,[StringComparison]::OrdinalIgnoreCase)){
    throw 'SourceMediaPath cannot be the same directory as the per-build working directory.'
}
$sourceMediaPrefix=$sourceMediaTrimmed+[IO.Path]::DirectorySeparatorChar
$workPathsToProtect=@((Join-Path $work 'ISO'),(Join-Path $work 'Mount'),(Join-Path $work 'install.wim'))
foreach($workPathToProtect in $workPathsToProtect){
    $protectedPath=[IO.Path]::GetFullPath($workPathToProtect)
    $protectedTrimmed=$protectedPath.TrimEnd([char[]]@('\','/'))
    $protectedPrefix=$protectedTrimmed+[IO.Path]::DirectorySeparatorChar
    if($protectedPath.StartsWith($sourceMediaPrefix,[StringComparison]::OrdinalIgnoreCase) -or
       $sourceMediaTrimmed.StartsWith($protectedPrefix,[StringComparison]::OrdinalIgnoreCase)){
        throw "SourceMediaPath overlaps a generated build path ($protectedPath). Choose separate folders."
    }
}
$sourceInstallMediaPath=Join-Path $SourceMediaPath 'sources\install.wim'
if(-not (Test-Path -LiteralPath $sourceInstallMediaPath -PathType Leaf)){
    $sourceInstallMediaPath=Join-Path $SourceMediaPath 'sources\install.esd'
}
if(-not (Test-Path -LiteralPath $sourceInstallMediaPath -PathType Leaf)){
    throw "Source media does not contain an install.wim or install.esd: $SourceMediaPath"
}
$sourceBootMediaPath=Join-Path $SourceMediaPath 'sources\boot.wim'
$sourceInstallImageBytes=[int64](Get-Item -LiteralPath $sourceInstallMediaPath).Length
$sourceBootWimBytes=[int64]0
if(Test-Path -LiteralPath $sourceBootMediaPath -PathType Leaf){
    $sourceBootWimBytes=[int64](Get-Item -LiteralPath $sourceBootMediaPath).Length
}
# Baseline inventory is captured before robocopy or any payload removal. The
# REA ownership marker is metadata, not part of the installation media.
$sourceMediaFiles=@(Get-ChildItem -LiteralPath $SourceMediaPath -File -Recurse -Force | Where-Object Name -ne '.rea-source.json')
$sourceMediaBytes=[int64]0
if($sourceMediaFiles.Count -gt 0){
    $sourceMediaBytes=[int64](($sourceMediaFiles | Measure-Object -Property Length -Sum).Sum)
}
$sourceMediaFileCount=$sourceMediaFiles.Count
$sourceSxsPath=Join-Path $SourceMediaPath 'sources\sxs'
$sourceSxsFiles=@()
$sourceSxsBytes=[int64]0
if(Test-Path -LiteralPath $sourceSxsPath -PathType Container){
    $sourceSxsFiles=@(Get-ChildItem -LiteralPath $sourceSxsPath -File -Recurse -Force)
    if($sourceSxsFiles.Count -gt 0){
        $sourceSxsBytes=[int64](($sourceSxsFiles | Measure-Object -Property Length -Sum).Sum)
    }
}
$sourceLangpacksPath=Join-Path $SourceMediaPath 'sources\langpacks'
$sourceLangpacksFiles=@()
$sourceLangpacksBytes=[int64]0
if(Test-Path -LiteralPath $sourceLangpacksPath -PathType Container){
    $sourceLangpacksFiles=@(Get-ChildItem -LiteralPath $sourceLangpacksPath -File -Recurse -Force)
    if($sourceLangpacksFiles.Count -gt 0){
        $sourceLangpacksBytes=[int64](($sourceLangpacksFiles | Measure-Object -Property Length -Sum).Sum)
    }
}
$sourceLargestMediaFiles=@($sourceMediaFiles | Sort-Object Length -Descending | Select-Object -First 100 | ForEach-Object {
    [pscustomobject]@{Path=$_.FullName.Substring($SourceMediaPath.Length).TrimStart('\');Bytes=[int64]$_.Length}
})
$sourceTopLevelDirectories=@(Get-ChildItem -LiteralPath $SourceMediaPath -Directory -Force | ForEach-Object {
    $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force | Where-Object Name -ne '.rea-source.json')
    $directoryBytes=[int64]0
    if($directoryFiles.Count -gt 0){$directoryBytes=[int64](($directoryFiles | Measure-Object -Property Length -Sum).Sum)}
    [pscustomobject]@{Directory=$_.Name;Bytes=$directoryBytes;Files=$directoryFiles.Count}
} | Sort-Object Bytes -Descending)
$sourceOtherSetupFilesBytes=[int64]($sourceMediaBytes-$sourceInstallImageBytes-$sourceBootWimBytes)

$mountDir=Join-Path $work 'Mount'; $stage=Join-Path $work 'ISO'
$wim=Join-Path $work 'install.wim'; $esd=Join-Path $stage 'sources\install.esd'


# Remove only generated staging outputs from a previous build; never touch the source ISO or output ISO.
if(Test-Path $mountDir){
    try {
        $mountedState=Get-WindowsImage -Mounted -ErrorAction SilentlyContinue | Where-Object MountPath -eq $mountDir
        if($mountedState){Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}
    } catch {}
    Remove-Item -LiteralPath $mountDir -Recurse -Force
}
if(Test-Path $stage){Remove-Item -LiteralPath $stage -Recurse -Force}
if(Test-Path $wim){Remove-Item -LiteralPath $wim -Force}
New-Item -ItemType Directory -Force -Path $mountDir,$stage | Out-Null
$mounted=$false
try {
    Write-Host "Copying extracted Windows media into build staging: $SourceMediaPath" -ForegroundColor Cyan
    robocopy $SourceMediaPath $stage /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /XF .rea-source.json | Out-Null
    if($LASTEXITCODE -ge 8){throw "Robocopy failed: $LASTEXITCODE"}
    $setupEastAsianFontsRemovedFiles=0
    $setupEastAsianFontsRemovedBytes=[int64]0
    $setupEastAsianFontsRemovedNames=New-Object System.Collections.Generic.List[string]
    if($removeEastAsianBootFonts){
        $eastAsianBootFontPaths=@(
            'boot\fonts\cht_boot.ttf','boot\fonts\chs_boot.ttf',
            'boot\fonts\jpn_boot.ttf','boot\fonts\kor_boot.ttf',
            'efi\microsoft\boot\fonts\cht_boot.ttf','efi\microsoft\boot\fonts\chs_boot.ttf',
            'efi\microsoft\boot\fonts\jpn_boot.ttf','efi\microsoft\boot\fonts\kor_boot.ttf'
        )
        foreach($relativeFontPath in $eastAsianBootFontPaths){
            $fontPath=Join-Path $stage $relativeFontPath
            if(Test-Path -LiteralPath $fontPath -PathType Leaf){
                $fontItem=Get-Item -LiteralPath $fontPath
                $setupEastAsianFontsRemovedBytes += [int64]$fontItem.Length
                Remove-Item -LiteralPath $fontPath -Force
                $setupEastAsianFontsRemovedFiles++
                $setupEastAsianFontsRemovedNames.Add($relativeFontPath)
            }
        }
    }
    # Remove only recognized .NET Framework 3.5 on-demand CABs.
    # Preserve unrelated SxS payloads; the optional NetFx3 feature remains online-installable.
    $netFx3PayloadPath=Join-Path $stage 'sources\sxs'
    $netFx3PayloadBytes=[int64]0
    $netFx3PayloadFiles=0
    $netFx3PayloadOmitted=$false
    $netFx3OtherFilesPreserved=0
    if($omitNetFx3SetupPayload -and (Test-Path -LiteralPath $netFx3PayloadPath -PathType Container)){
        $netFx3Files=@(Get-ChildItem -LiteralPath $netFx3PayloadPath -File -Recurse -Force)
        $netFx3Candidates=@($netFx3Files | Where-Object { $_.Name -match '^microsoft-windows-netfx3-ondemand-package.*\.cab$' })
        $netFx3OtherFiles=@($netFx3Files | Where-Object { $_.Name -notmatch '^microsoft-windows-netfx3-ondemand-package.*\.cab$' })
        $netFx3OtherFilesPreserved=$netFx3OtherFiles.Count
        if($netFx3Candidates.Count -gt 0){
            $netFx3PayloadBytes=[int64](($netFx3Candidates | Measure-Object -Property Length -Sum).Sum)
            $netFx3PayloadFiles=$netFx3Candidates.Count
            foreach($netFx3File in $netFx3Candidates){
                Remove-Item -LiteralPath $netFx3File.FullName -Force
            }
            $netFx3PayloadOmitted=$true
            $remainingSxsFiles=@(Get-ChildItem -LiteralPath $netFx3PayloadPath -File -Recurse -Force)
            if($remainingSxsFiles.Count -eq 0){
                Remove-Item -LiteralPath $netFx3PayloadPath -Recurse -Force
            }
            Write-Host ("Omitted local .NET 3.5 setup source: {0} files, {1:N0} bytes. Preserved {2} unrelated SxS files. The optional feature can be installed later through Windows Update." -f $netFx3PayloadFiles,$netFx3PayloadBytes,$netFx3OtherFilesPreserved) -ForegroundColor Yellow
        }elseif($netFx3Files.Count -gt 0){
            Write-Warning 'No recognized NetFx3 CAB files were found in sources\sxs; preserving all SxS payloads.'
        }
    }
    $sxsRemainingFiles=@()
    $sxsRemainingBytes=[int64]0
    if(Test-Path -LiteralPath $netFx3PayloadPath -PathType Container){
        $sxsRemainingFiles=@(Get-ChildItem -LiteralPath $netFx3PayloadPath -File -Recurse -Force)
        if($sxsRemainingFiles.Count -gt 0){
            $sxsRemainingBytes=[int64](($sxsRemainingFiles | Measure-Object -Property Length -Sum).Sum)
        }
    }
    $sxsRemainingFileCount=$sxsRemainingFiles.Count
    $langpacksPath=Join-Path $stage 'sources\langpacks'
    $langpacksFiles=@()
    $langpacksBytes=[int64]0
    $langpacksFileCount=0
    $langpacksRemovedFiles=0
    $langpacksRemovedBytes=[int64]0
    $langpacksRemovedNames=New-Object System.Collections.Generic.List[string]
    $langpacksUnclassifiedFiles=0
    $langpacksPruningStatus='NotRun'
    $primaryImageLanguage=''
    $langIniRegenerated=$false
    $installSource=Join-Path $stage 'sources\install.wim'
    if(-not (Test-Path $installSource)){$installSource=Join-Path $stage 'sources\install.esd'}
    if(-not (Test-Path $installSource)){throw 'Extracted source has no install.wim or install.esd.'}
    $sourceInstallImageBytes=[int64](Get-Item -LiteralPath $installSource).Length
    $sourceInstallImageName=Split-Path -Leaf $installSource
    $images=@(Get-WindowsImage -ImagePath $installSource -ErrorAction Stop)
    $imageEntry=$images | Where-Object ImageIndex -eq $ImageIndex | Select-Object -First 1
    if(-not $imageEntry){throw "Image index not found. Available: $($images.ImageIndex -join ', ')"}
    $imageMetadata=Get-REAImageMetadata -ImagePath $installSource -Index $ImageIndex
    if($imageMetadata.ImageName -notmatch '^Windows 11' -or $imageMetadata.Architecture -notmatch 'x64'){
        throw ("Expected a Windows 11 x64 client image; found {0}, architecture={1}." -f $imageMetadata.ImageName,$imageMetadata.Architecture)
    }
    $languageCodes=@()
    foreach($languageMatch in [regex]::Matches([string]$imageMetadata.Languages,'(?i)(?<![A-Za-z0-9])(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)')){
        $languageCodes+= $languageMatch.Groups['Language'].Value.ToLowerInvariant()
    }
    $languageCodes=@($languageCodes | Select-Object -Unique)
    if([string]$reaConfig.LanguagePolicy -like 'Single language*' -and $languageCodes.Count -eq 1){
        $primaryImageLanguage=[string]$languageCodes[0]
        $langpacksPruningStatus='SingleBaseLanguage'
        if(Test-Path -LiteralPath $langpacksPath -PathType Container){
            $candidateLangpackFiles=@(Get-ChildItem -LiteralPath $langpacksPath -File -Recurse -Force | Where-Object Extension -ieq '.cab')
            foreach($langpackFile in $candidateLangpackFiles){
                $relativeLangpackPath=$langpackFile.FullName.Substring($langpacksPath.Length).TrimStart('\')
                $langpackLanguageMatch=[regex]::Match($langpackFile.Name,'(?i)(?:^|[_~])(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)~?\.cab$')
                if(-not $langpackLanguageMatch.Success){
                    $langpackLanguageMatch=[regex]::Match($relativeLangpackPath,'(?i)^(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)(?:\\|$)')
                }
                if($langpackLanguageMatch.Success){
                    $langpackLanguage=$langpackLanguageMatch.Groups['Language'].Value.ToLowerInvariant()
                    if(-not [string]::Equals($langpackLanguage,$primaryImageLanguage,[StringComparison]::OrdinalIgnoreCase)){
                        $langpacksRemovedBytes += [int64]$langpackFile.Length
                        $langpacksRemovedFiles++
                        $langpacksRemovedNames.Add($relativeLangpackPath)
                        Remove-Item -LiteralPath $langpackFile.FullName -Force
                    }
                }else{
                    $langpacksUnclassifiedFiles++
                }
            }
        }
    }elseif($languageCodes.Count -gt 1){
        $langpacksPruningStatus='MultipleImageLanguagesPreserved'
        Write-Warning 'The selected image reports multiple installed languages; preserving all external sources\langpacks CABs.'
    }elseif([string]$reaConfig.LanguagePolicy -notlike 'Single language*'){
        $langpacksPruningStatus='PolicyPreserved'
        Write-Warning 'Language policy is not single-language; preserving all external sources\langpacks CABs.'
    }else{
        $langpacksPruningStatus='UnknownImageLanguagePreserved'
        Write-Warning 'A unique source image language could not be identified; preserving all external sources\langpacks CABs.'
    }
    $langpacksFiles=@()
    $langpacksBytes=[int64]0
    if(Test-Path -LiteralPath $langpacksPath -PathType Container){
        $langpacksFiles=@(Get-ChildItem -LiteralPath $langpacksPath -File -Recurse -Force)
        if($langpacksFiles.Count -gt 0){
            $langpacksBytes=[int64](($langpacksFiles | Measure-Object -Property Length -Sum).Sum)
        }
    }
    $langpacksFileCount=$langpacksFiles.Count

    $sourceBaseState=Get-REA26H2BaseState -Version $imageMetadata.Version
    Write-Host ("Selected image base state: {0}" -f $sourceBaseState) -ForegroundColor Cyan
    $image=[pscustomobject]@{
        ImageIndex=$imageMetadata.ImageIndex
        ImageName=$imageMetadata.ImageName
        Architecture=$imageMetadata.Architecture
        Version=$imageMetadata.Version
        Edition=$imageMetadata.Edition
        Languages=$imageMetadata.Languages
    }
    # Convert the selected source WIM/ESD image to a single-index working WIM.
    # Use DISM CLI because the PowerShell wrapper does not support Recovery/ESD export compression.
    $workingExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $installSource),
      ("/SourceIndex:{0}" -f $ImageIndex),
      ("/DestinationImageFile:{0}" -f $wim),
      '/Compress:max',
      '/CheckIntegrity'
    )
    & dism.exe @workingExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM working WIM export failed: $LASTEXITCODE"}
    $workingMetadata=Get-REAImageMetadata -ImagePath $wim -Index 1
    if($workingMetadata.ImageName -notmatch '^Windows 11' -or $workingMetadata.Architecture -notmatch 'x64'){
        throw ("Exported working WIM is not a Windows 11 x64 client image: {0}, {1}." -f $workingMetadata.ImageName,$workingMetadata.Architecture)
    }
    $workingBaseState=Get-REA26H2BaseState -Version $workingMetadata.Version
    if($workingBaseState -ne $sourceBaseState){
        throw ("Working WIM base state changed unexpectedly: source={0}, working={1}." -f $sourceBaseState,$workingBaseState)
    }
    $workingImage=[pscustomobject]@{
        ImageIndex=1;ImageName=$workingMetadata.ImageName
        Architecture=$workingMetadata.Architecture;Version=$workingMetadata.Version
        Edition=$workingMetadata.Edition
        Languages=$workingMetadata.Languages
    }
    Remove-Item $installSource -Force
    $image=$workingImage
    $optimizerScript=Join-Path $PSScriptRoot 'Optimize-REA-Image.ps1'
    if(-not (Test-Path -LiteralPath $optimizerScript)){throw "REA offline image optimizer is missing: $optimizerScript"}
    $mandatoryValidationScript=Join-Path $PSScriptRoot 'Test-REAOfflineRequirements.ps1'
    if(-not (Test-Path -LiteralPath $mandatoryValidationScript -PathType Leaf)){
        throw "Mandatory offline requirement validator is missing: $mandatoryValidationScript"
    }

    # Apply the 26H2 enablement package once and save it into the single-index working WIM.
    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
    $mounted=$true
    $ekbApplied=$false
    $ekbPackageInfo=$null
    if($sourceBaseState -eq '24H2-Requires-KB5121794'){
        Write-Host '24H2 source meets the KB5124010 prerequisite. Converting the selected image to 26H2 with KB5121794...' -ForegroundColor Cyan
        $ekbCache=Join-Path $work 'Packages'
        $ekbLog=Join-Path $work 'KB5121794-DISM.log'
        $ekbPackageInfo=Add-REA26H2EnablementPackage -MountPath $mountDir -CachePath $ekbCache -LogPath $ekbLog
        $ekbApplied=$true
        Write-Host 'KB5121794 was accepted by offline DISM servicing.' -ForegroundColor Green
    }
    Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
    $mounted=$false

    function Get-REARecoveryCompressedMeasurement {
        param([Parameter(Mandatory=$true)][string]$StageName)

        $runToken=[guid]::NewGuid().ToString('N')
        $measurePath=Join-Path $work ("Measure-{0}-{1}.esd" -f $StageName,$runToken)
        $measureIsoPath=Join-Path $work ("Measure-{0}-{1}.iso" -f $StageName,$runToken)
        $measureInstallPath=Join-Path $stage 'sources\install.esd'
        $measurementIsoBytes=[int64]0
        $measurementEsdBytes=[int64]0
        try {
            if(Test-Path -LiteralPath $measureInstallPath){
                throw "Staged install.esd already exists while measuring $StageName; refusing to overwrite it."
            }
            $measureArgs=@(
                '/Export-Image',
                ("/SourceImageFile:{0}" -f $wim),
                '/SourceIndex:1',
                ("/DestinationImageFile:{0}" -f $measurePath),
                '/Compress:recovery',
                '/CheckIntegrity'
            )
            # Native DISM stdout is a PowerShell success-stream value in Windows PowerShell 5.1.
            & dism.exe @measureArgs | Out-Host
            if($LASTEXITCODE -ne 0){throw "Recovery-compressed measurement export failed for $StageName (exit $LASTEXITCODE)."}
            $measureImages=@(Get-WindowsImage -ImagePath $measurePath -ErrorAction Stop)
            if($measureImages.Count -ne 1){throw "Measurement ESD for $StageName contains $($measureImages.Count) images; expected exactly one."}
            $measurementEsdBytes=[int64](Get-Item -LiteralPath $measurePath -ErrorAction Stop).Length

            # Master identical staged Setup/boot media with this group's ESD.
            # The difference between these actual oscdimg outputs is the group's
            # marginal ISO-container contribution, including UDF metadata.
            Copy-Item -LiteralPath $measurePath -Destination $measureInstallPath -ErrorAction Stop | Out-Null
            $measurementBoot=Join-Path $stage 'boot\etfsboot.com'
            $measurementEfi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
            if(-not (Test-Path -LiteralPath $measurementBoot -PathType Leaf) -or -not (Test-Path -LiteralPath $measurementEfi -PathType Leaf)){
                throw "Staged BIOS/UEFI boot files are missing during ISO contribution measurement for $StageName."
            }
            $measurementBootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $measurementBoot,$measurementEfi)
            $measurementOsArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$measurementBootArg,$stage,$measureIsoPath)
            & $oscdimg @measurementOsArgs | Out-Host
            if($LASTEXITCODE -ne 0){throw "oscdimg ISO contribution measurement failed for $StageName (exit $LASTEXITCODE)."}
            if(-not (Test-Path -LiteralPath $measureIsoPath -PathType Leaf)){
                throw "oscdimg returned success but produced no ISO for removal group $StageName."
            }
            $measurementIsoBytes=[int64](Get-Item -LiteralPath $measureIsoPath -ErrorAction Stop).Length
            [pscustomobject]@{
                StageName=$StageName
                ESDBytes=$measurementEsdBytes
                ISOBytes=$measurementIsoBytes
            }
        } finally {
            if(Test-Path -LiteralPath $measureInstallPath){Remove-Item -LiteralPath $measureInstallPath -Force -ErrorAction SilentlyContinue}
            if(Test-Path -LiteralPath $measurePath){Remove-Item -LiteralPath $measurePath -Force -ErrorAction SilentlyContinue}
            if(Test-Path -LiteralPath $measureIsoPath){Remove-Item -LiteralPath $measureIsoPath -Force -ErrorAction SilentlyContinue}
        }
    }

    $removalGroupMeasurements=New-Object System.Collections.Generic.List[object]
    $optimizationResults=New-Object System.Collections.Generic.List[object]
    $baselineMeasurementResults=@(Get-REARecoveryCompressedMeasurement -StageName 'Baseline-26H2')
    if($baselineMeasurementResults.Count -ne 1){throw "Baseline recovery-compressed measurement returned $($baselineMeasurementResults.Count) objects; expected exactly one measurement record."}
    $previousMeasurement=$baselineMeasurementResults[0]
    # Measure every policy-approved removal group, even when the current source
    # image contains none of its targets. Zero-delta entries are part of the audit.
    $removalGroups=New-Object System.Collections.Generic.List[string]
    foreach($requiredGroup in @($reaConfig.RequiredRemovalGroups)){
        $removalGroups.Add([string]$requiredGroup)
    }
    if($removalGroups.Count -ne 6){
        throw "Exactly six approved REA removal groups must be measured; configured count: $($removalGroups.Count)."
    }

    foreach($group in $removalGroups){
        Write-Host ("Applying REA removal group: {0}" -f $group) -ForegroundColor Cyan
        Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
        $mounted=$true
        $groupResult=& $optimizerScript -MountPath $mountDir -RemovalGroup $group -KeepWinRE:$keepWinRE -SkipAppCleanup:$skipAppCleanup -RemoveLanguageCompanionCapabilities:$removeLanguageCompanionCapabilities -RemoveEastAsianFontCapabilities:$removeEastAsianFontCapabilities -RemoveWindowsHelloFaceCapability:$removeWindowsHelloFaceCapability -RemoveLegacyDeviceDrivers:$removeLegacyDeviceDrivers -RemoveOneDriveSetup:$removeOneDriveSetup -RemoveEdgeBrowserPayload:$removeEdgeBrowserPayload -DisableBiometricsService:$disableBiometricsService -DisableWIAService:$disableWIAService -DisableInfraredService:$disableInfraredService -DisableFloppyService:$disableFloppyService -PrimaryLanguage $primaryImageLanguage -ResetBase:$ResetBase
        if(-not $groupResult){throw "REA optimizer returned no result for removal group $group."}
        $optimizationResults.Add($groupResult)
        Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
        $mounted=$false

        $currentMeasurementResults=@(Get-REARecoveryCompressedMeasurement -StageName $group)
        if($currentMeasurementResults.Count -ne 1){throw "Removal group $group recovery-compressed measurement returned $($currentMeasurementResults.Count) objects; expected exactly one measurement record."}
        $currentMeasurement=$currentMeasurementResults[0]
        $esdDeltaBytes=[int64]($previousMeasurement.ESDBytes-$currentMeasurement.ESDBytes)
        $isoDeltaBytes=[int64]($previousMeasurement.ISOBytes-$currentMeasurement.ISOBytes)
        $setupPayloadBytes=[int64]0
        if($group -eq 'EastAsianFonts'){$setupPayloadBytes=[int64]$setupEastAsianFontsRemovedBytes}
        elseif($group -eq 'UnusedLanguages'){$setupPayloadBytes=[int64]$langpacksRemovedBytes}
        $removalGroupMeasurements.Add([pscustomobject]@{
            Group=$group
            MeasurementMethod='Actual oscdimg UDF 1.02 output-size delta between consecutive recovery-compressed ESD checkpoints using identical staged Setup/boot media; external Setup payload bytes are accounted separately.'
            ESDBeforeBytes=[int64]$previousMeasurement.ESDBytes
            ESDAfterBytes=[int64]$currentMeasurement.ESDBytes
            CompressedESDContributionBytes=$esdDeltaBytes
            ISOBeforeBytes=[int64]$previousMeasurement.ISOBytes
            ISOAfterBytes=[int64]$currentMeasurement.ISOBytes
            ISOContributionBytes=$isoDeltaBytes
            SetupPayloadContributionBytes=$setupPayloadBytes
            TotalMeasuredContributionBytes=[int64]($isoDeltaBytes+$setupPayloadBytes)
            ISOContainerMeasurement='Actual oscdimg output; not inferred from logical directory sizes.'
        })
        Write-Host ("{0}: ESD delta {1:N0} bytes; actual ISO delta {2:N0} bytes; external Setup payload {3:N0} bytes." -f $group,$esdDeltaBytes,$isoDeltaBytes,$setupPayloadBytes) -ForegroundColor DarkGray
        $previousMeasurement=$currentMeasurement
    }
    if($optimizationResults.Count -eq 0){throw 'No configured REA removal group was executed.'}

    # Merge group reports while retaining before/after inventory from the first/last phase.
    $optimizationResult=$optimizationResults[$optimizationResults.Count-1]
    $optimizationResult | Add-Member -NotePropertyName ComponentInventoryBefore -NotePropertyValue $optimizationResults[0].ComponentInventoryBefore -Force
    $optimizationResult | Add-Member -NotePropertyName ComponentInventoryAfter -NotePropertyValue $optimizationResults[$optimizationResults.Count-1].ComponentInventoryAfter -Force
    $optimizationResult | Add-Member -NotePropertyName BeforeInventoryStatus -NotePropertyValue $optimizationResults[0].BeforeInventoryStatus -Force
    $optimizationResult | Add-Member -NotePropertyName AfterInventoryStatus -NotePropertyValue $optimizationResults[$optimizationResults.Count-1].AfterInventoryStatus -Force
    $arrayProperties=@(
        'RemovedProvisionedApps','SkippedProvisionedApps','RemovedCapabilities','SkippedCapabilities',
        'RemovedOptionalFeatures','SkippedOptionalFeatures','RemovedDeviceDrivers','SkippedDeviceDrivers',
        'SkippedOneDriveSetup','SkippedOfflineServices','SkippedInventoryOperations','ComponentCleanupWarnings',
        'EdgePostCleanupWarnings','PreservedInboxDeviceDrivers','SkippedBootCriticalDeviceDrivers',
        'OfflineServiceChanges','OneDriveSetupBefore','RemovedOneDriveSetup','EdgeBrowserPayloadBefore',
        'RemovedEdgeBrowserPayloads','EdgeReparsePointsRemoved','EdgeVolatilePathsSkipped',
        'InstalledCapabilitiesBeforeCleanup'
    )
    foreach($propertyName in $arrayProperties){
        $combined=New-Object System.Collections.Generic.List[object]
        foreach($resultItem in $optimizationResults){
            foreach($entry in @($resultItem.$propertyName)){
                if($null -ne $entry){$combined.Add($entry)}
            }
        }
        $optimizationResult | Add-Member -NotePropertyName $propertyName -NotePropertyValue @($combined.ToArray()) -Force
    }
    $winreResult=@($optimizationResults | Where-Object RemovalGroup -eq 'WinRE' | Select-Object -Last 1)
    $oneDriveResult=@($optimizationResults | Where-Object RemovalGroup -eq 'OneDrive' | Select-Object -Last 1)
    $edgeResult=@($optimizationResults | Where-Object RemovalGroup -eq 'EdgeBrowser' | Select-Object -Last 1)
    $consumerResult=@($optimizationResults | Where-Object RemovalGroup -eq 'ConsumerApps' | Select-Object -Last 1)
    $optimizationResult | Add-Member -NotePropertyName WinREBytesRemoved -NotePropertyValue ([int64]$(if($winreResult.Count){$winreResult[0].WinREBytesRemoved}else{0})) -Force
    $optimizationResult | Add-Member -NotePropertyName WinRERemoved -NotePropertyValue ([bool]($winreResult.Count -and $winreResult[0].WinRERemoved)) -Force
    $optimizationResult | Add-Member -NotePropertyName OneDriveSetupBytesRemoved -NotePropertyValue ([int64]$(if($oneDriveResult.Count){$oneDriveResult[0].OneDriveSetupBytesRemoved}else{0})) -Force
    $optimizationResult | Add-Member -NotePropertyName EdgeBrowserPayloadBytesRemoved -NotePropertyValue ([int64]$(if($edgeResult.Count){$edgeResult[0].EdgeBrowserPayloadBytesRemoved}else{0})) -Force
    $optimizationResult | Add-Member -NotePropertyName EdgePayloadRemovalStatus -NotePropertyValue ([string]$(if($edgeResult.Count){$edgeResult[0].EdgePayloadRemovalStatus}else{'NotRequested'})) -Force
    $optimizationResult | Add-Member -NotePropertyName EdgePayloadRemovalReason -NotePropertyValue ([string]$(if($edgeResult.Count){$edgeResult[0].EdgePayloadRemovalReason}else{'Edge browser removal group was not requested.'})) -Force
    $optimizationResult | Add-Member -NotePropertyName WebView2RetainedAfterOfflineCleanup -NotePropertyValue ([bool]$(if($edgeResult.Count){$edgeResult[0].WebView2RetainedAfterOfflineCleanup}else{$false})) -Force
    $optimizationResult | Add-Member -NotePropertyName AppxPackageOptimizationAttempted -NotePropertyValue ([bool]$(if($consumerResult.Count){$consumerResult[0].AppxPackageOptimizationAttempted}else{$false})) -Force
    $optimizationResult | Add-Member -NotePropertyName AppxPackageOptimizationSucceeded -NotePropertyValue ([bool]$(if($consumerResult.Count){$consumerResult[0].AppxPackageOptimizationSucceeded}else{$false})) -Force
    $optimizationResult | Add-Member -NotePropertyName AppxPackageOptimizationExitCode -NotePropertyValue ([int]$(if($consumerResult.Count){$consumerResult[0].AppxPackageOptimizationExitCode}else{0})) -Force
    # Component-store cleanup is intentionally not run. Its payload and rollback data are mandatory.
    $optimizationResult | Add-Member -NotePropertyName ComponentCleanupSucceeded -NotePropertyValue $false -Force
    $optimizationResult | Add-Member -NotePropertyName ComponentCleanupExitCode -NotePropertyValue 0 -Force
    $optimizationResult | Add-Member -NotePropertyName ResetBaseApplied -NotePropertyValue $false -Force
    $optimizationResult | Add-Member -NotePropertyName ComponentStorePreserved -NotePropertyValue $true -Force

    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
    $mounted=$true
    if($langpacksRemovedFiles -gt 0){
        Write-Host ("Regenerating Setup lang.ini for the retained base language {0}..." -f $primaryImageLanguage) -ForegroundColor Cyan
        $langIniArgs=@(
            ("/Image:{0}" -f $mountDir),
            '/Gen-LangINI',
            ("/Distribution:{0}" -f $stage)
        )
        & dism.exe @langIniArgs | Out-Host
        if($LASTEXITCODE -ne 0){throw "DISM /Gen-LangINI failed after external language CAB removal: $LASTEXITCODE"}
        $langIniPath=Join-Path $stage 'sources\lang.ini'
        if(-not (Test-Path -LiteralPath $langIniPath -PathType Leaf)){throw 'DISM reported success but did not create sources\lang.ini.'}
        $langIniRegenerated=$true
    }
    $mandatoryRequirementValidation=& $mandatoryValidationScript -MountPath $mountDir -MediaRoot $stage -ComponentInventory $optimizationResult.ComponentInventoryAfter -EnableDefender:$enableDefender
    if(-not $mandatoryRequirementValidation -or $mandatoryRequirementValidation.Status -ne 'Passed'){
        throw 'Mandatory Windows component validation did not return a Passed result.'
    }
    Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
    $mounted=$false

    $esdExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $wim),
      '/SourceIndex:1',
      ("/DestinationImageFile:{0}" -f $esd),
      '/Compress:recovery',
      '/CheckIntegrity'
    )
    & dism.exe @esdExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM Recovery-compressed ESD export failed: $LASTEXITCODE"}
    & dism.exe /Get-WimInfo ("/WimFile:{0}" -f $esd) /Index:1 | Out-Null
    if($LASTEXITCODE -ne 0){throw 'The generated ESD failed DISM image validation.'}
    $finalImages=@(Get-WindowsImage -ImagePath $esd -ErrorAction Stop)
    if($finalImages.Count -ne 1){throw "REA ISO must contain exactly one Windows image; found $($finalImages.Count)."}
    $finalMetadata=Get-REAImageMetadata -ImagePath $esd -Index 1
    if($finalMetadata.ImageName -ne $image.ImageName){throw "Final ESD image '$($finalMetadata.ImageName)' does not match the selected edition '$($image.ImageName)'."}
    if($finalMetadata.Architecture -notmatch 'x64'){
        throw ("Final ESD metadata is not x64: {0}, {1}." -f $finalMetadata.ImageName,$finalMetadata.Architecture)
    }
    $finalBaseState=Get-REA26H2BaseState -Version $finalMetadata.Version
    if($finalBaseState -eq '24H2-Requires-KB5121794' -and -not $ekbApplied){
        throw 'Final ESD still has a 24H2 base and no KB5121794 enablement package was applied. Refusing to label this image as 26H2.'
    }
    Remove-Item $wim -Force
    $oemRoot=Join-Path $stage 'sources\$OEM$'
    $target=Join-Path $oemRoot '$1\rea-installer'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach($name in @('Install-Apps.ps1','Install-Drivers.ps1','Apply-PostInstall.ps1','Test-REA.ps1','Compact-REA.ps1','Start-REA-Installer.ps1','Start-REA-Installer.cmd','Capture-Latency.ps1')){
      Copy-Item (Join-Path $PSScriptRoot $name) $target -Force
    }
    foreach($folder in @('Apps','Drivers\Incoming','Tools','Config','Logs','Backups')){
      New-Item -ItemType Directory -Force -Path (Join-Path $target $folder) | Out-Null
    }
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'Config\apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'Config\drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\rea.json') (Join-Path $target 'Config\rea.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'Tools\REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Tools\Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Capture-Latency.ps1') (Join-Path $target 'Tools\Capture-Latency.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Install-REA-PerformanceTools.ps1') (Join-Path $target 'Tools\Install-REA-PerformanceTools.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $stage 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $stage 'Prepare-REA-Disk.cmd') -Force
    $setupScripts=Join-Path $oemRoot '$$\Setup\Scripts'
    New-Item -ItemType Directory -Force -Path $setupScripts | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'SetupComplete.cmd') $setupScripts -Force
    # Ensure REA policies also run in specialize for OEM Home/Pro installs where SetupComplete may be skipped.
    $unattendPath=Join-Path $stage 'autounattend.xml'
    $unattend=@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Apply REA MAX LEAN policies</Description>
          <Path>powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\rea-installer\Apply-PostInstall.ps1 -FromSetup</Path>
          <WillReboot>Never</WillReboot>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@
    Set-Content -LiteralPath $unattendPath -Value $unattend -Encoding UTF8
    $manifest=[ordered]@{
      Project='REA';Version='0.6.0';BuildDate=(Get-Date).ToString('o')
      SourceIso=(Split-Path $SourceIso -Leaf);SourceSha256=$sourceHash;ConfigSHA256=$reaConfigHash
      SourceMediaBytes=[int64]$sourceMediaBytes;SourceMediaFileCount=[int]$sourceMediaFileCount
      SourceInstallImageBytes=[int64]$sourceInstallImageBytes;SourceBootWimBytes=[int64]$sourceBootWimBytes
      SourceOtherSetupFilesBytes=[int64]$sourceOtherSetupFilesBytes
      SourceSxsFiles=[int]$sourceSxsFiles.Count;SourceSxsBytes=[int64]$sourceSxsBytes
      SourceLangpacksFiles=[int]$sourceLangpacksFiles.Count;SourceLangpacksBytes=[int64]$sourceLangpacksBytes
      SourceLargestMediaFiles=$sourceLargestMediaFiles;SourceTopLevelDirectorySizes=$sourceTopLevelDirectories
      ImageIndex=$ImageIndex;ImageName=$image.ImageName;BaseImageVersion=$image.Version
      ImageLanguages=$image.Languages
      PrimaryImageLanguage=$primaryImageLanguage
      SetupLangpacksRemovedFiles=[int]$langpacksRemovedFiles
      SetupLangpacksRemovedBytes=[int64]$langpacksRemovedBytes
      SetupLangpacksRemovedFilesList=@($langpacksRemovedNames.ToArray())
      SetupLangpacksUnclassifiedFiles=[int]$langpacksUnclassifiedFiles
      SetupLangpacksPruningStatus=$langpacksPruningStatus
      SetupLangIniRegenerated=[bool]$langIniRegenerated
      SetupLangpacksFileCount=[int]$langpacksFileCount
      SetupLangpacksBytes=[int64]$langpacksBytes
      TargetRelease='Windows 11 26H2'
      TargetISOSizeGB=$targetISOSizeGB;TargetISOSizeMinGB=$targetISOSizeMinGB;TargetISOSizeMaxGB=$targetISOSizeMaxGB
      KeepDefenderPayload=[bool]$reaConfig.KeepDefender
      EnableDefenderByDefault=[bool]$enableDefender
      DefenderUserCanOptOut=[bool]$reaConfig.DefenderOption.UserCanOptOut
      RemoveEastAsianFontCapabilities=[bool]$removeEastAsianFontCapabilities
      RemoveEastAsianBootFonts=[bool]$removeEastAsianBootFonts
      RemovalGroupMeasurements=@($removalGroupMeasurements.ToArray())
      MandatoryRequirementValidation=$mandatoryRequirementValidation
      MandatoryRequirementValidationStatus=[string]$mandatoryRequirementValidation.Status
      ComponentStorePreserved=$true
      SetupEastAsianBootFontsRemovedFiles=[int]$setupEastAsianFontsRemovedFiles
      SetupEastAsianBootFontsRemovedBytes=[int64]$setupEastAsianFontsRemovedBytes
      SetupEastAsianBootFontsRemovedFilesList=@($setupEastAsianFontsRemovedNames.ToArray())
      RemoveLegacyDeviceDrivers=[bool]$removeLegacyDeviceDrivers
      RemoveWindowsHelloFaceCapability=[bool]$removeWindowsHelloFaceCapability
      EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageSha256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      RemoveWinRERequested=[bool]$reaConfig.RemoveWinRE
      WinRERemoved=[bool]$optimizationResult.WinRERemoved
      SkipAppCleanup=[bool]$skipAppCleanup
      ResetBase=[bool]$ResetBase
      ResetBaseApplied=[bool]$optimizationResult.ResetBaseApplied
      ComponentCleanupSucceeded=[bool]$optimizationResult.ComponentCleanupSucceeded
      ComponentCleanupExitCode=[int]$optimizationResult.ComponentCleanupExitCode
      ComponentCleanupWarnings=@($optimizationResult.ComponentCleanupWarnings)
      RemoveLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      ShrinkBootImage=[bool]$shrinkBootImage
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      SourcesSxsRemainingFiles=[int]$sxsRemainingFileCount
      SourcesSxsRemainingBytes=[int64]$sxsRemainingBytes
      NetFx3OtherSxsFilesPreserved=[int]$netFx3OtherFilesPreserved
      WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved
      AppxPackageOptimizationAttempted=[bool]$optimizationResult.AppxPackageOptimizationAttempted
      AppxPackageOptimizationSucceeded=[bool]$optimizationResult.AppxPackageOptimizationSucceeded
      AppxPackageOptimizationExitCode=[int]$optimizationResult.AppxPackageOptimizationExitCode
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      SkippedProvisionedApps=@($optimizationResult.SkippedProvisionedApps)
      SkippedInventoryOperations=@($optimizationResult.SkippedInventoryOperations)
      BeforeInventoryStatus=[string]$optimizationResult.BeforeInventoryStatus
      AfterInventoryStatus=[string]$optimizationResult.AfterInventoryStatus
      OneDriveSetupBefore=@($optimizationResult.OneDriveSetupBefore)
      RemovedOneDriveSetup=@($optimizationResult.RemovedOneDriveSetup)
      SkippedOneDriveSetup=@($optimizationResult.SkippedOneDriveSetup)
      OneDriveSetupBytesRemoved=[int64]$optimizationResult.OneDriveSetupBytesRemoved
      EdgePayloadRemovalStatus=[string]$optimizationResult.EdgePayloadRemovalStatus
      EdgePayloadRemovalReason=[string]$optimizationResult.EdgePayloadRemovalReason
      EdgeBrowserPayloadBefore=@($optimizationResult.EdgeBrowserPayloadBefore)
      RemovedEdgeBrowserPayloads=@($optimizationResult.RemovedEdgeBrowserPayloads)
      EdgeReparsePointsRemoved=@($optimizationResult.EdgeReparsePointsRemoved)
      EdgeVolatilePathsSkipped=@($optimizationResult.EdgeVolatilePathsSkipped)
      EdgeBrowserPayloadBytesRemoved=[int64]$optimizationResult.EdgeBrowserPayloadBytesRemoved
      WebView2RetainedAfterOfflineCleanup=[bool]$optimizationResult.WebView2RetainedAfterOfflineCleanup
      EdgePostCleanupWarnings=@($optimizationResult.EdgePostCleanupWarnings)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      SkippedCapabilities=@($optimizationResult.SkippedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
      SkippedOptionalFeatures=@($optimizationResult.SkippedOptionalFeatures)
      RemovedDeviceDrivers=@($optimizationResult.RemovedDeviceDrivers)
      SkippedDeviceDrivers=@($optimizationResult.SkippedDeviceDrivers)
      PreservedInboxDeviceDrivers=@($optimizationResult.PreservedInboxDeviceDrivers)
      SkippedBootCriticalDeviceDrivers=@($optimizationResult.SkippedBootCriticalDeviceDrivers)
      OfflineServiceChanges=@($optimizationResult.OfflineServiceChanges)
      SkippedOfflineServices=@($optimizationResult.SkippedOfflineServices)
      ComponentInventoryBefore=$optimizationResult.ComponentInventoryBefore
      ComponentInventoryAfter=$optimizationResult.ComponentInventoryAfter
    }
    $manifest | ConvertTo-Json -Depth 12 | Set-Content (Join-Path $target 'build-manifest.json') -Encoding UTF8
    $bootWimPath=Join-Path $stage 'sources\boot.wim'
    $bootOptimizer=Join-Path $PSScriptRoot 'Optimize-REA-BootImage.ps1'
    if($shrinkBootImage){
        if(-not (Test-Path -LiteralPath $bootOptimizer)){throw "REA boot-image optimizer is missing: $bootOptimizer"}
        $bootOptimization=@(& $bootOptimizer -BootWimPath $bootWimPath)
        if(-not $bootOptimization){throw 'Boot image optimization returned no result.'}
        $bootOptimization=$bootOptimization | Select-Object -Last 1
        if(-not $bootOptimization.PSObject.Properties['AfterBytes']){throw 'Boot image optimization result is incomplete.'}
    }else{
        $currentBootBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
        $currentBootHash=(Get-FileHash -LiteralPath $bootWimPath -Algorithm SHA256).Hash
        $bootOptimization=[pscustomobject]@{
            Shrunk=$false;Reason='Disabled by config/rea.json.'
            BeforeBytes=$currentBootBytes;AfterBytes=$currentBootBytes;SavedBytes=0
            SourceIndex=$null;OutputIndex=$null;ImageName=$null;SHA256=$currentBootHash
        }
    }
    Write-Host ("boot.wim: {0:N0} -> {1:N0} bytes; saved {2:N0} bytes." -f $bootOptimization.BeforeBytes,$bootOptimization.AfterBytes,$bootOptimization.SavedBytes) -ForegroundColor Cyan
    function Get-REAStagedIsoByteLength {
        param([Parameter(Mandatory=$true)][string]$StageName)
        $measureIsoPath=Join-Path $work ("SetupGroup-{0}-{1}.iso" -f $StageName,[guid]::NewGuid().ToString('N'))
        try {
            $measureBoot=Join-Path $stage 'boot\etfsboot.com'
            $measureEfi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
            if(-not (Test-Path -LiteralPath $measureBoot -PathType Leaf) -or -not (Test-Path -LiteralPath $measureEfi -PathType Leaf)){
                throw "Staged BIOS/UEFI boot files are missing during Setup payload ISO measurement for $StageName."
            }
            $measureBootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $measureBoot,$measureEfi)
            $measureOsArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$measureBootArg,$stage,$measureIsoPath)
            & $oscdimg @measureOsArgs | Out-Host
            if($LASTEXITCODE -ne 0){throw "oscdimg Setup payload measurement failed for $StageName (exit $LASTEXITCODE)."}
            if(-not (Test-Path -LiteralPath $measureIsoPath -PathType Leaf)){
                throw "oscdimg returned success but produced no Setup payload measurement ISO for $StageName."
            }
            [int64](Get-Item -LiteralPath $measureIsoPath -ErrorAction Stop).Length
        } finally {
            if(Test-Path -LiteralPath $measureIsoPath){Remove-Item -LiteralPath $measureIsoPath -Force -ErrorAction SilentlyContinue}
        }
    }

    # Isolate Setup-only payload contributions by restoring one removed group at
    # a time from the immutable, hash-verified extracted source media, mastering
    # an actual ISO, then removing only those restored files again.
    $setupBaselineIsoBytes=Get-REAStagedIsoByteLength -StageName 'SetupPayloadBaseline'
    foreach($setupGroup in @('EastAsianFonts','UnusedLanguages')){
        $restoredSetupPaths=New-Object System.Collections.Generic.List[string]
        try {
            if($setupGroup -eq 'EastAsianFonts'){
                foreach($relativeFontPath in @($setupEastAsianFontsRemovedNames.ToArray())){
                    $sourceFont=Join-Path $SourceMediaPath $relativeFontPath
                    $stageFont=Join-Path $stage $relativeFontPath
                    if(-not (Test-Path -LiteralPath $sourceFont -PathType Leaf)){
                        throw "Removed Setup font cannot be restored from source media for measurement: $relativeFontPath"
                    }
                    if(Test-Path -LiteralPath $stageFont){
                        throw "Setup font path unexpectedly exists before isolated measurement: $relativeFontPath"
                    }
                    $fontParent=Split-Path -Parent $stageFont
                    if(-not (Test-Path -LiteralPath $fontParent)){New-Item -ItemType Directory -Path $fontParent -Force | Out-Null}
                    Copy-Item -LiteralPath $sourceFont -Destination $stageFont -ErrorAction Stop
                    $restoredSetupPaths.Add($stageFont)
                }
            } elseif($setupGroup -eq 'UnusedLanguages'){
                $sourceLangpacksRoot=Join-Path $SourceMediaPath 'sources\langpacks'
                $stageLangpacksRoot=Join-Path $stage 'sources\langpacks'
                foreach($relativeLangpackPath in @($langpacksRemovedNames.ToArray())){
                    $sourceLangpack=Join-Path $sourceLangpacksRoot $relativeLangpackPath
                    $stageLangpack=Join-Path $stageLangpacksRoot $relativeLangpackPath
                    if(-not (Test-Path -LiteralPath $sourceLangpack -PathType Leaf)){
                        throw "Removed language CAB cannot be restored from source media for measurement: $relativeLangpackPath"
                    }
                    if(Test-Path -LiteralPath $stageLangpack){
                        throw "Language CAB path unexpectedly exists before isolated measurement: $relativeLangpackPath"
                    }
                    $langpackParent=Split-Path -Parent $stageLangpack
                    if(-not (Test-Path -LiteralPath $langpackParent)){New-Item -ItemType Directory -Path $langpackParent -Force | Out-Null}
                    Copy-Item -LiteralPath $sourceLangpack -Destination $stageLangpack -ErrorAction Stop
                    $restoredSetupPaths.Add($stageLangpack)
                }
            }
            if($restoredSetupPaths.Count -gt 0){
                $restoredIsoBytes=Get-REAStagedIsoByteLength -StageName ($setupGroup+'Restored')
                $setupContribution=[int64]($restoredIsoBytes-$setupBaselineIsoBytes)
                $matchingMeasurements=@($removalGroupMeasurements | Where-Object Group -eq $setupGroup)
                if($matchingMeasurements.Count -ne 1){
                    throw "Setup payload group '$setupGroup' has restored files but does not have exactly one removal-group measurement record."
                }
                $measurement=$matchingMeasurements[0]
                $measurement | Add-Member -NotePropertyName SetupPayloadISOBeforeBytes -NotePropertyValue $setupBaselineIsoBytes -Force
                $measurement | Add-Member -NotePropertyName SetupPayloadISOAfterBytes -NotePropertyValue $restoredIsoBytes -Force
                $measurement | Add-Member -NotePropertyName SetupPayloadISOContributionBytes -NotePropertyValue $setupContribution -Force
                $measurement | Add-Member -NotePropertyName ISOContributionBytes -NotePropertyValue ([int64]($measurement.ISOContributionBytes+$setupContribution)) -Force
                $measurement | Add-Member -NotePropertyName TotalMeasuredContributionBytes -NotePropertyValue ([int64]$measurement.ISOContributionBytes) -Force
                $measurement | Add-Member -NotePropertyName SetupPayloadISOMeasurement -NotePropertyValue 'Restored only this Setup payload group into the final staged image and measured the exact oscdimg UDF 1.02 size delta.' -Force
            }
        } finally {
            foreach($restoredPath in $restoredSetupPaths){
                if(Test-Path -LiteralPath $restoredPath){Remove-Item -LiteralPath $restoredPath -Force -ErrorAction SilentlyContinue}
            }
        }
    }
    $boot=Join-Path $stage 'boot\etfsboot.com'; $efi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
    if(-not (Test-Path $boot) -or -not (Test-Path $efi)){throw 'ISO boot files are missing.'}
    $outDir=Split-Path $OutputIso -Parent
    if($outDir){New-Item -ItemType Directory -Force -Path $outDir | Out-Null}
    if(Test-Path -LiteralPath $OutputIso){
        throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
    }
    $bootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $boot,$efi)
    # -o performs duplicate-file optimization. -oi is incompatible with -u2
    # on the ADK Oscdimg tool, so do not combine it with this UDF-only image.
    # Build to a unique temporary file and publish the final ISO only after success.
    $isoBuildTempPath=$OutputIso+'.'+[guid]::NewGuid().ToString('N')+'.partial.iso'
    try {
        $oscdimgArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$bootArg,$stage,$isoBuildTempPath)
        & $oscdimg @oscdimgArgs
        $oscdimgExitCode=$LASTEXITCODE
        if($oscdimgExitCode -ne 0){throw "oscdimg failed: $oscdimgExitCode"}
        if(-not (Test-Path -LiteralPath $isoBuildTempPath -PathType Leaf)){
            throw 'oscdimg returned success but did not create its temporary ISO output.'
        }
        $candidateIso=Get-Item -LiteralPath $isoBuildTempPath -ErrorAction Stop
        $maximumIsoBytes=[int64][math]::Min($reaAbsoluteMaximumIsoBytes,[math]::Floor($targetISOSizeMaxGB*$reaDecimalGigabyteBytes))
        if([int64]$candidateIso.Length -gt $maximumIsoBytes){
            $sizeGapBytes=[int64]($candidateIso.Length-$maximumIsoBytes)
            $failedSizeReport=[ordered]@{
                Project='REA';Version='0.6.0';BuildDate=(Get-Date).ToString('o')
                Status='FailedISOSizeLimit'
                SourceISO=(Split-Path $SourceIso -Leaf);SourceSHA256=$sourceHash
                ConfigSHA256=$reaConfigHash
                OutputCandidateBytes=[int64]$candidateIso.Length
                MaximumAllowedBytes=$maximumIsoBytes
                GapBytes=$sizeGapBytes
                GapGiB=[math]::Round($sizeGapBytes/1GB,3)
                TargetISOSizeGB=$targetISOSizeGB
                TargetISOSizeMaxGB=$targetISOSizeMaxGB
                RemovalGroupMeasurements=@($removalGroupMeasurements.ToArray())
                RequiredComponentValidation=$mandatoryRequirementValidation
                KeepDefenderPayload=[bool]$reaConfig.KeepDefender
                EnableDefenderByDefault=[bool]$enableDefender
                MandatoryComponentsChanged=$false
                PublishBlocked=$true
            }
            if(-not (Test-Path -LiteralPath $reportPath)){
                $failedSizeReport | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $reportPath -Encoding UTF8
            }
            throw ("REA publish blocked: ISO is {0:N0} bytes; maximum is {1:N0} bytes; over by {2:N0} bytes ({3:N3} GiB). The ISO was not published." -f $candidateIso.Length,$maximumIsoBytes,$sizeGapBytes,($sizeGapBytes/1GB))
        }
        if(Test-Path -LiteralPath $OutputIso){
            throw "Refusing to overwrite an ISO created during this build: $OutputIso"
        }
        [IO.File]::Move($isoBuildTempPath,$OutputIso)
    }
    finally {
        if(Test-Path -LiteralPath $isoBuildTempPath){
            Remove-Item -LiteralPath $isoBuildTempPath -Force -ErrorAction SilentlyContinue
        }
    }
    $out=Get-Item -LiteralPath $OutputIso
    $outHash=(Get-FileHash -LiteralPath $out.FullName -Algorithm SHA256).Hash
    $buildManifestPath=Join-Path $stage 'sources\$OEM$\$1\rea-installer\build-manifest.json'
    if(-not (Test-Path -LiteralPath $buildManifestPath -PathType Leaf)){
        throw 'The completed staging workspace has no REA build manifest; a recoverable output marker cannot be written.'
    }
    $markerTempPath=$buildMarkerPath+'.'+[guid]::NewGuid().ToString('N')+'.partial'
    try {
        $buildMarker=[ordered]@{
            Project='REA'
            ManagedBy='REA-ISO-Publisher'
            SchemaVersion=1
            SourceSHA256=$sourceHash
            ConfigSHA256=$reaConfigHash
            OutputISO=$out.FullName
            OutputSHA256=$outHash
            BuildWorkspace=$work
            BuildManifestSHA256=(Get-FileHash -LiteralPath $buildManifestPath -Algorithm SHA256).Hash
            CreatedAt=(Get-Date).ToString('o')
        }
        if(Test-Path -LiteralPath $buildMarkerPath){
            throw "Refusing to overwrite an existing build marker: $buildMarkerPath"
        }
        $buildMarker | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $markerTempPath -Encoding UTF8
        [IO.File]::Move($markerTempPath,$buildMarkerPath)
    } finally {
        if(Test-Path -LiteralPath $markerTempPath){Remove-Item -LiteralPath $markerTempPath -Force -ErrorAction SilentlyContinue}
    }
    $stageFiles=@(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
    $stagedMediaBytes=[int64](($stageFiles | Measure-Object -Property Length -Sum).Sum)
    $installEsdBytes=[int64](Get-Item -LiteralPath $esd).Length
    $bootWimBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
    $otherSetupFilesBytes=[int64]($stagedMediaBytes-$installEsdBytes-$bootWimBytes)
    $largestSetupFiles=@($stageFiles | Sort-Object Length -Descending | Select-Object -First 100 | ForEach-Object {
        [pscustomobject]@{Path=$_.FullName.Substring($stage.Length).TrimStart('\');Bytes=[int64]$_.Length}
    })
    $topLevelDirectories=@(Get-ChildItem -LiteralPath $stage -Directory -Force | ForEach-Object {
        $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force)
        [pscustomobject]@{Directory=$_.Name;Bytes=[int64](($directoryFiles | Measure-Object Length -Sum).Sum);Files=$directoryFiles.Count}
    } | Sort-Object Bytes -Descending)
    $buildReport=[ordered]@{
      Project='REA';Version='0.6.0';BuildDate=(Get-Date).ToString('o')
      ConfigSHA256=$reaConfigHash
      RemovalGroupMeasurements=@($removalGroupMeasurements.ToArray())
      MandatoryRequirementValidation=$mandatoryRequirementValidation
      MandatoryRequirementValidationStatus=[string]$mandatoryRequirementValidation.Status
      ComponentStorePreserved=$true
      KeepDefenderPayload=[bool]$reaConfig.KeepDefender
      EnableDefenderByDefault=[bool]$enableDefender
      DefenderUserCanOptOut=[bool]$reaConfig.DefenderOption.UserCanOptOut
      ReleaseReadiness=[ordered]@{Status='CandidatePendingNativeValidation';OfflineImageIntegrity='Checked';NativeInstallation='NotRun';WindowsUpdate='NotRun';AntiCheatCompatibility='NotRun';HardwareLatencyAndFrametime='NotRun'}
      SourceISO=(Split-Path $SourceIso -Leaf);SourceSHA256=$sourceHash;SourceISOBytes=$sourceIsoBytes
      SourceMediaBytes=[int64]$sourceMediaBytes;SourceMediaFileCount=[int]$sourceMediaFileCount
      SourceInstallImage=$sourceInstallImageName;SourceInstallImageBytes=$sourceInstallImageBytes
      SourceBootWimBytes=[int64]$sourceBootWimBytes;SourceOtherSetupFilesBytes=[int64]$sourceOtherSetupFilesBytes
      SourceSxsFiles=[int]$sourceSxsFiles.Count;SourceSxsBytes=[int64]$sourceSxsBytes
      SourceLangpacksFiles=[int]$sourceLangpacksFiles.Count;SourceLangpacksBytes=[int64]$sourceLangpacksBytes
      SourceLargestMediaFiles=$sourceLargestMediaFiles;SourceTopLevelDirectorySizes=$sourceTopLevelDirectories
      TargetISOSizeGB=$targetISOSizeGB;TargetISOSizeBytes=$targetISOSizeBytes
      TargetISOSizeMinGB=$targetISOSizeMinGB;TargetISOSizeMaxGB=$targetISOSizeMaxGB
      TargetISOSizeInAcceptedRange=[bool]($out.Length -ge ($targetISOSizeMinGB*$reaDecimalGigabyteBytes) -and $out.Length -le ($targetISOSizeMaxGB*$reaDecimalGigabyteBytes))
      SetupEastAsianBootFontsRemovedFiles=[int]$setupEastAsianFontsRemovedFiles
      SetupEastAsianBootFontsRemovedBytes=[int64]$setupEastAsianFontsRemovedBytes
      SetupEastAsianBootFontsRemovedFilesList=@($setupEastAsianFontsRemovedNames.ToArray())
      RemoveEastAsianFontCapabilities=[bool]$removeEastAsianFontCapabilities
      RemoveEastAsianBootFonts=[bool]$removeEastAsianBootFonts
      RemoveLegacyDeviceDrivers=[bool]$removeLegacyDeviceDrivers
      RemoveWindowsHelloFaceCapability=[bool]$removeWindowsHelloFaceCapability
      Edition=$image.ImageName;BaseImageVersion=$image.Version;FinalServicedImageVersion=$finalMetadata.Version
      ImageLanguages=$image.Languages
      PrimaryImageLanguage=$primaryImageLanguage
      SetupLangpacksRemovedFiles=[int]$langpacksRemovedFiles
      SetupLangpacksRemovedBytes=[int64]$langpacksRemovedBytes
      SetupLangpacksRemovedFilesList=@($langpacksRemovedNames.ToArray())
      SetupLangpacksUnclassifiedFiles=[int]$langpacksUnclassifiedFiles
      SetupLangpacksPruningStatus=$langpacksPruningStatus
      SetupLangIniRegenerated=[bool]$langIniRegenerated
      SetupLangpacksFileCount=[int]$langpacksFileCount
      SetupLangpacksBytes=[int64]$langpacksBytes
      TargetRelease='Windows 11 26H2';EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageApplied=[bool]$ekbApplied;EnablementPackageState=$(if($ekbPackageInfo){$ekbPackageInfo.PackageState}else{'Native 26H2 image'})
      EnablementPackageSHA256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      ResetBaseApplied=[bool]$optimizationResult.ResetBaseApplied
      ComponentCleanupSucceeded=[bool]$optimizationResult.ComponentCleanupSucceeded
      ComponentCleanupExitCode=[int]$optimizationResult.ComponentCleanupExitCode
      ComponentCleanupWarnings=@($optimizationResult.ComponentCleanupWarnings)
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
       SkippedProvisionedApps=@($optimizationResult.SkippedProvisionedApps)
       SkippedInventoryOperations=@($optimizationResult.SkippedInventoryOperations)
       BeforeInventoryStatus=[string]$optimizationResult.BeforeInventoryStatus
       AfterInventoryStatus=[string]$optimizationResult.AfterInventoryStatus
      OneDriveSetupBefore=@($optimizationResult.OneDriveSetupBefore)
      RemovedOneDriveSetup=@($optimizationResult.RemovedOneDriveSetup)
       SkippedOneDriveSetup=@($optimizationResult.SkippedOneDriveSetup)
      OneDriveSetupBytesRemoved=[int64]$optimizationResult.OneDriveSetupBytesRemoved
      EdgePayloadRemovalStatus=[string]$optimizationResult.EdgePayloadRemovalStatus
      EdgePayloadRemovalReason=[string]$optimizationResult.EdgePayloadRemovalReason
      EdgeBrowserPayloadBefore=@($optimizationResult.EdgeBrowserPayloadBefore)
      RemovedEdgeBrowserPayloads=@($optimizationResult.RemovedEdgeBrowserPayloads)
      EdgeReparsePointsRemoved=@($optimizationResult.EdgeReparsePointsRemoved)
      EdgeVolatilePathsSkipped=@($optimizationResult.EdgeVolatilePathsSkipped)
      EdgeBrowserPayloadBytesRemoved=[int64]$optimizationResult.EdgeBrowserPayloadBytesRemoved
      WebView2RetainedAfterOfflineCleanup=[bool]$optimizationResult.WebView2RetainedAfterOfflineCleanup
      EdgePostCleanupWarnings=@($optimizationResult.EdgePostCleanupWarnings)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      SkippedCapabilities=@($optimizationResult.SkippedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
      SkippedOptionalFeatures=@($optimizationResult.SkippedOptionalFeatures)
      RemovedDeviceDrivers=@($optimizationResult.RemovedDeviceDrivers)
      SkippedDeviceDrivers=@($optimizationResult.SkippedDeviceDrivers)
      PreservedInboxDeviceDrivers=@($optimizationResult.PreservedInboxDeviceDrivers)
      SkippedBootCriticalDeviceDrivers=@($optimizationResult.SkippedBootCriticalDeviceDrivers)
      OfflineServiceChanges=@($optimizationResult.OfflineServiceChanges)
      SkippedOfflineServices=@($optimizationResult.SkippedOfflineServices)
      InstalledCapabilitiesBeforeCleanup=@($optimizationResult.InstalledCapabilitiesBeforeCleanup)
      ComponentInventoryBefore=$optimizationResult.ComponentInventoryBefore
      ComponentInventoryAfter=$optimizationResult.ComponentInventoryAfter
      RemovedLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      SourcesSxsRemainingFiles=[int]$sxsRemainingFileCount
      SourcesSxsRemainingBytes=[int64]$sxsRemainingBytes
      NetFx3OtherSxsFilesPreserved=[int]$netFx3OtherFilesPreserved
      WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved
      AppxPackageOptimizationAttempted=[bool]$optimizationResult.AppxPackageOptimizationAttempted
      AppxPackageOptimizationSucceeded=[bool]$optimizationResult.AppxPackageOptimizationSucceeded
      AppxPackageOptimizationExitCode=[int]$optimizationResult.AppxPackageOptimizationExitCode
      InstallESDBytes=$installEsdBytes;BootWimBytes=$bootWimBytes
      BootWimBeforeBytes=[int64]$bootOptimization.BeforeBytes;BootWimAfterBytes=[int64]$bootOptimization.AfterBytes
      BootWimSavedBytes=[int64]$bootOptimization.SavedBytes;BootWimShrunk=[bool]$bootOptimization.Shrunk
      BootWimOptimizationEnabled=[bool]$shrinkBootImage;BootWimShrinkReason=[string]$bootOptimization.Reason
      OtherSetupFilesBytes=$otherSetupFilesBytes;StagedMediaBytes=$stagedMediaBytes
      SourceToStagedMediaReductionBytes=[int64]($sourceMediaBytes-$stagedMediaBytes)
      ISOContainerDeltaBytes=[int64]($out.Length-$stagedMediaBytes)
      LargestSetupFiles=$largestSetupFiles;TopLevelDirectorySizes=$topLevelDirectories
      SourceInstallImageReductionBytes=[int64]($sourceInstallImageBytes-$installEsdBytes)
      ISOSizeReductionBytes=[int64]($sourceIsoBytes-$out.Length)
      TargetISOSizeGapBytes=[int64][math]::Max([int64]0,[int64]($out.Length-$targetISOSizeBytes))
      TargetISOSizeReached=[bool]($out.Length -le $targetISOSizeBytes)
      ISOSizeReductionPercent=$(if($sourceIsoBytes -gt 0){[math]::Round((($sourceIsoBytes-$out.Length)/$sourceIsoBytes)*100,2)}else{0})
      OutputISO=$out.FullName;OutputBytes=$out.Length;OutputGB=[math]::Round($out.Length/$reaDecimalGigabyteBytes,3);OutputGiB=[math]::Round($out.Length/1GB,3);OutputSHA256=$outHash
      RecoveryImageRemovalRequested=[bool]$reaConfig.RemoveWinRE
      RecoveryImageRemoved=[bool]$optimizationResult.WinRERemoved
    }
    if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite an existing build report: $reportPath"}
    $buildReport | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host "REA ISO created: $($out.FullName) | $([math]::Round($out.Length/1000000000,2)) GB" -ForegroundColor Green
    Write-Host "SHA256: $outHash" -ForegroundColor Green
    Write-Host "Build report: $reportPath" -ForegroundColor Green
}
finally {
    if($mounted){try{Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}catch{}}
}
