[CmdletBinding()]
param([switch]$ParseOnly)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$configDir=Join-Path $root 'config'
$scriptsDir=Join-Path $root 'scripts'
Write-Host 'REA source validation' -ForegroundColor Cyan
foreach($file in (Get-ChildItem $configDir -Filter *.json -File)){
  Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json | Out-Null
  Write-Host "JSON OK: $($file.Name)" -ForegroundColor Green
}
$config=Get-Content (Join-Path $configDir 'rea.json') -Raw | ConvertFrom-Json
foreach($name in @('KeepMicrosoftStore','KeepAppInstaller','KeepDefender','KeepFirewall','KeepSmartScreen','KeepWindowsUpdate','KeepWebView2','KeepPagefile')){
  if(-not $config.$name){throw "Required component is not retained: $name"}
}
if($config.UAC.EnableLUA -ne 1){throw 'UAC EnableLUA must remain enabled.'}
foreach($requiredRemovalPolicy in @('RemoveEastAsianFontCapabilitiesDefault','RemoveEastAsianBootFontsDefault','RemoveLegacyDeviceDriversDefault','RemoveWindowsHelloFaceCapabilityDefault','DisableNotificationCenter','DisableBiometrics','HideOptionalFeaturesUI','DisableWIAService','DisableInfraredService','DisableFloppyService')){ if(-not $config.$requiredRemovalPolicy){throw "Requested REA removal policy is not enabled: $requiredRemovalPolicy"} }
if([double]$config.TargetISOSizeGB -ne 2.75 -or [double]$config.TargetISOSizeMinGB -ne 2.5 -or [double]$config.TargetISOSizeMaxGB -ne 3.0){throw 'REA target profile must use a 2.75 GB aim inside the accepted 2.5-3.0 GB range.'}
$wizard=Get-Content (Join-Path $scriptsDir 'Start-Build-REA.ps1') -Raw
if($wizard -notmatch '\$cvPath\s*=\s*''HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion''' -or -not $wizard.Contains('EditionID')){throw 'Build wizard must detect Windows edition from the registry before using DISM.'}
if(-not $wizard.Contains('$sourceMediaPath=Join-Path $workRoot (''SourceMedia-''+$sourceHash.Substring(0,12))')){throw 'Build wizard must isolate source extraction folders by source ISO SHA-256.'}
$metadataHelperPath=Join-Path $scriptsDir 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $metadataHelperPath)){throw 'Direct DISM image metadata helper is missing.'}
$metadataHelper=Get-Content -LiteralPath $metadataHelperPath -Raw
if(-not $metadataHelper.Contains('/Get-WimInfo') -or -not $metadataHelper.Contains('Architecture') -or -not $metadataHelper.Contains('Version')){throw 'DISM metadata helper must read architecture and version using /Get-WimInfo.'}
if(-not $metadataHelper.Contains('function Get-REA26H2BaseState')){throw 'Build metadata helper must recognize 24H2/26H2 source states.'}
$ekbHelperPath=Join-Path $scriptsDir 'Install-REA-26H2Enablement.ps1'
if(-not (Test-Path -LiteralPath $ekbHelperPath)){throw 'KB5121794 enablement helper is missing.'}
$ekbHelper=Get-Content -LiteralPath $ekbHelperPath -Raw
if(-not $ekbHelper.Contains('KB5121794') -or -not $ekbHelper.Contains('/Add-Package') -or -not $ekbHelper.Contains('catalog.sf.dl.delivery.mp.microsoft.com') -or -not $ekbHelper.Contains('Get-WindowsPackage')){throw 'KB5121794 helper must download, apply and verify the package in the offline image.'}
foreach($scriptName in @('Start-Build-REA.ps1','Prepare-BuildHost.ps1','Build-REA.ps1')){
  $scriptText=Get-Content (Join-Path $scriptsDir $scriptName) -Raw
  if(-not $scriptText.Contains('Get-REAImageMetadata')){throw "$scriptName must use the direct DISM image metadata helper."}
}
$sourceHelper=Get-Content (Join-Path $scriptsDir 'Prepare-REA-SourceMedia.ps1') -Raw
if(-not $sourceHelper.Contains('9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC')){throw 'ISO helper must pin and verify the official 7-Zip x64 SHA-256.'}
if(-not $sourceHelper.Contains('Start-Process -FilePath $sevenZip -ArgumentList $extractArgumentLine')){throw 'ISO helper must launch 7-Zip with an explicit executable path and argument string.'}
if(-not $sourceHelper.Contains('$candidates=@($candidateItems | Where-Object')){throw '7-Zip path resolver must preserve a single candidate as an array.'}
if(-not $sourceHelper.Contains('$installed=@($installedItems | Where-Object')){throw '7-Zip installation path resolver must preserve a single candidate as an array.'}
if($sourceHelper.Contains('return $candidates[0]') -or $sourceHelper.Contains('return $installed[0]')){throw '7-Zip path resolver must not index an unwrapped scalar string.'}
if($sourceHelper -match '(?m)^\s*&\s*\$sevenZip\b'){throw 'ISO helper must not invoke 7-Zip through the PowerShell call operator.'}
if($wizard -match '(?m)^\s*\$mountedImage\s*=\s*Mount-DiskImage'){throw 'Build wizard must not depend on Mount-DiskImage.'}
if(-not $wizard.Contains('$matchingImages=@($windowsImages')){throw 'Build wizard must apply the edition matcher to the verified DISM image list.'}
$outputChooserPosition=$wizard.IndexOf('$outputDialog = New-Object System.Windows.Forms.SaveFileDialog')
$sourceExtractPosition=$wizard.IndexOf('& $sourcePrepScript -SourceIso')
$outputCollisionPosition=$wizard.IndexOf('if(Test-Path -LiteralPath $outputIso)')
if($outputChooserPosition -lt 0 -or $sourceExtractPosition -lt 0 -or $outputChooserPosition -gt $sourceExtractPosition -or $outputCollisionPosition -lt 0 -or $outputCollisionPosition -gt $sourceExtractPosition){
  throw 'Build wizard must choose and reject colliding output names before extracting source media.'
}
if($wizard.Contains('$_.Architecture -eq ''x64''')){throw 'Build wizard must not filter using blank Get-WindowsImage architecture properties.'}
$optimizerPath=Join-Path $scriptsDir 'Optimize-REA-Image.ps1'
if(-not (Test-Path -LiteralPath $optimizerPath)){throw 'MAX LEAN offline image optimizer is missing.'}
$optimizer=Get-Content -LiteralPath $optimizerPath -Raw
if(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
if(-not $optimizer.Contains('/Optimize-ProvisionedAppxPackages') -or -not $optimizer.Contains('AppxPackageOptimizationSucceeded')){throw 'Image optimizer must run and report offline provisioned AppX package deduplication.'}
foreach($utilityPattern in @(
  '^Microsoft\.Windows\.Photos$',
  '^Microsoft\.WindowsCalculator$',
  '^Microsoft\.WindowsNotepad$',
  '^Microsoft\.ScreenSketch$',
  '^Microsoft\.Paint$'
)){
  if(-not $optimizer.Contains($utilityPattern)){throw "Optional consumer utility cleanup pattern is missing: $utilityPattern"}
}
foreach($optionalCapabilityPattern in @(
  '^Microsoft\.Windows\.PowerShell\.ISE~',
  '^OneCoreUAP\.OneSync~'
  '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~',
  '^Hello\.Face~'
)){
  if(-not $optimizer.Contains($optionalCapabilityPattern)){throw "Optional capability cleanup pattern is missing: $optionalCapabilityPattern"}
}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $optimizer.Contains('^Language\.Basic~~~') -or -not $optimizer.Contains('$PrimaryLanguage')){throw 'Offline optimizer must remove only non-primary Language.Basic FODs.'}
if(-not $optimizer.Contains('$capabilitiesToRemove | Sort-Object Priority,Name') -or -not $optimizer.Contains('^Language\.Speech~') -or -not $optimizer.Contains('^Language\.TextToSpeech~')){throw 'Language FODs must be removed in dependent-before-Basic order.'}
$basicFodPattern='(?i)^Language\.Basic~~~(?<Language>[A-Za-z0-9-]+)~'
$primaryBasicMatch=[regex]::Match('Language.Basic~~~en-US~0.0.1.0',$basicFodPattern)
$secondaryBasicMatch=[regex]::Match('Language.Basic~~~de-DE~0.0.1.0',$basicFodPattern)
if(-not $primaryBasicMatch.Success -or -not $secondaryBasicMatch.Success -or -not [string]::Equals($primaryBasicMatch.Groups['Language'].Value,'en-US',[StringComparison]::OrdinalIgnoreCase) -or [string]::Equals($secondaryBasicMatch.Groups['Language'].Value,'en-US',[StringComparison]::OrdinalIgnoreCase)){
  throw 'Language.Basic locale matcher must distinguish the primary locale from a secondary locale.'
}
$baseLanguagePattern='(?i)(?<![A-Za-z0-9])(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)'
$singleLanguageMatches=[regex]::Matches('en-US (Default)',$baseLanguagePattern)
$multiLanguageMatches=[regex]::Matches('en-US, de-DE',$baseLanguagePattern)
if($singleLanguageMatches.Count -ne 1 -or $multiLanguageMatches.Count -ne 2){throw 'Selected image locale detection must distinguish single-language and multi-language metadata.'}
$langpackCabPattern='(?i)(?:^|[_~])(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)~?\.cab$'

$langpackCabMatch=[regex]::Match('Microsoft-Windows-Client-LanguagePack-Package~31bf3856ad364e35~amd64~fr-FR~.cab',$langpackCabPattern)
$langpackFolderPattern='(?i)^(?<Language>[a-z]{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*)(?:\\|$)'
$langpackFolderMatch=[regex]::Match('fr-FR\lp.cab',$langpackFolderPattern)
if(-not $langpackCabMatch.Success -or $langpackCabMatch.Groups['Language'].Value -ne 'fr-FR' -or -not $langpackFolderMatch.Success -or $langpackFolderMatch.Groups['Language'].Value -ne 'fr-FR'){
  throw 'Language-pack CAB filename and folder locale matchers must identify the package culture.'
}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('TargetISOSizeMinGB=$targetISOSizeMinGB') -or -not $builder.Contains('TargetISOSizeMaxGB=$targetISOSizeMaxGB') -or -not $builder.Contains('TargetISOSizeInAcceptedRange')){throw 'Build manifest/report must report the accepted 2.5-3.0 GB size range.'}
if(-not $optimizer.Contains('Get-WindowsDriver -Path $MountPath -All') -or -not $optimizer.Contains('Remove-WindowsDriver -Path $MountPath') -or -not $optimizer.Contains('$driver.Inbox') -or -not $optimizer.Contains('$driver.BootCritical') -or -not $optimizer.Contains('^oem[0-9]+\\.inf
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('ImageLanguages=$image.Languages') -or -not $builder.Contains('SetupLangpacksBytes') -or -not $builder.Contains('SetupLangpacksFileCount')){throw 'Build report must inventory image languages and remaining Setup language-pack payload.'}
if(-not $builder.Contains('$languageCodes.Count -eq 1') -or -not $builder.Contains('$primaryImageLanguage')){throw 'Language CAB pruning must require one unambiguous base image language.'}
if(-not $builder.Contains('-PrimaryLanguage $primaryImageLanguage')){throw 'Builder must pass the selected image language to the offline capability cleanup.'}
if(-not $builder.Contains('$langpackLanguageMatch.Success') -or -not $builder.Contains('Remove-Item -LiteralPath $langpackFile.FullName -Force')){throw 'Language CAB pruning must remove only CABs whose language can be identified.'}
if(-not $builder.Contains('/Gen-LangINI') -or -not $builder.Contains('Join-Path $stage ''sources\lang.ini''')){throw 'Build must regenerate and verify Setup lang.ini after removing language CABs.'}
if(-not $builder.Contains('SetupLangpacksRemovedBytes') -or -not $builder.Contains('SetupLangIniRegenerated')){throw 'Build manifest/report must expose removed language CAB bytes and lang.ini regeneration state.'}
if(-not $builder.Contains('SetupLangpacksPruningStatus') -or -not $builder.Contains('SetupLangpacksRemovedFilesList') -or -not $builder.Contains('SetupLangpacksUnclassifiedFiles')){throw 'Build manifest/report must disclose language pruning mode, removed CAB paths and preserved unknown CAB count.'}
if(-not $builder.Contains('$langpacksRemovedNames.Add($relativeLangpackPath)') -or -not $builder.Contains('SetupLangpacksRemovedFilesList')){throw 'Build report must list each removed language CAB path.'}
if(-not $builder.Contains('MultipleImageLanguagesPreserved') -or -not $builder.Contains('UnknownImageLanguagePreserved') -or -not $builder.Contains('$langpacksUnclassifiedFiles++')){throw 'Unclear/multi-language sources and unclassified CABs must be preserved and counted.'}
if(-not $builder.Contains('$langpacksFiles=@(Get-ChildItem -LiteralPath $langpacksPath -File -Recurse -Force)')){throw 'Build must remeasure remaining langpacks after cleanup.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-u2'") -or $builder.Contains("'-oi'") -or -not $builder.Contains('[IO.File]::Move($isoBuildTempPath,$OutputIso)') -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use UDF-compatible duplicate optimization, publish only a successful temporary ISO and report its container delta.'}
if(-not $builder.Contains("'.partial.iso'") -or -not $builder.Contains('Remove-Item -LiteralPath $isoBuildTempPath')){throw 'ISO mastering must clean up its temporary output after success or failure.'}
$finalizerPath=Join-Path $scriptsDir 'Finalize-REA-ISO.ps1'
if(-not (Test-Path -LiteralPath $finalizerPath)){throw 'Existing staged media finalizer is missing.'}
$finalizer=Get-Content -LiteralPath $finalizerPath -Raw
foreach($requiredFinalizerToken in @(
    'ManagedBy -eq ''REA-Build''',
    'SourceSHA256 -eq $sourceHash',
    'SourceSha256 -eq $sourceHash',
    'sources\$OEM$\$1\rea-installer\build-manifest.json',
    'FinalizedFromExistingStagedMedia',
    'ReportUnavailableFields',
    'Finalizing the existing staged REA media; DISM servicing will not be repeated.',
    "'-o','-u2'",
    '[IO.File]::Move($isoBuildTempPath,$OutputIso)'
)){
    if(-not $finalizer.Contains($requiredFinalizerToken)){throw "Staged-media finalizer is missing required safety/continuation behavior: $requiredFinalizerToken"}
}
if($finalizer.Contains("'-oi'") -or $finalizer.Contains('Remove-Item -LiteralPath $stage -Recurse') -or $finalizer.Contains('Remove-Item -LiteralPath $BuildWorkspace -Recurse')){
    throw 'Staged-media finalizer must avoid incompatible -oi and must not delete the staged workspace.'
}
if(-not $finalizer.Contains('Remove-Item -LiteralPath $isoBuildTempPath') -or -not $finalizer.Contains('Remove-Item -LiteralPath $reportTempPath')){
    throw 'Staged-media finalizer must clean up temporary ISO/report outputs.'
}
if(-not $finalizer.Contains('$netFx3PayloadFiles=[int][math]::Max([int64]0,[int64]($sourceSxsFiles-$sxsRemainingFileCount))')){ throw 'NetFx3 CAB count must equal source SxS file count minus remaining SxS file count.' }
if(-not $finalizer.Contains('[math]::Max([int64]0,[int64]($outTemp.Length-$targetISOSizeBytes))')){
    throw 'Target ISO size gap must use 64-bit arithmetic for byte counts above Int32 range.'
}
if(-not $builder.Contains('NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles')){
    throw 'Build manifest must persist the exact number of removed NetFx3 CAB files.'
}
if(-not $finalizer.Contains("NetFx3SetupPayloadFilesOmitted") -or -not $finalizer.Contains('$sourceSxsFiles-$sxsRemainingFileCount')){
    throw 'Staged-media finalizer must use the persisted NetFx3 CAB count or derive it for older manifests.'
}
if($finalizer -match '\[math\]::Max\(0,\(\$outTemp\.Length'){
    throw 'Finalizer must not pass an Int32 zero to Math.Max when the other byte-count argument is Int64.'
}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$buildReport\s*=\s*\[ordered\]@\{')).Count -ne 1){throw 'Builder must contain exactly one final build report block.'}
foreach($outputGuardToken in @('[IO.Path]::GetFullPath($OutputIso)','[StringComparison]::OrdinalIgnoreCase','Refusing to overwrite an existing build report','.BuildReport.json')){
  if(-not $builder.Contains($outputGuardToken)){throw "Builder output safety guard is missing: $outputGuardToken"}
}
if(-not $builder.Contains('Add-REA26H2EnablementPackage')){throw 'Image builder must add KB5121794 for eligible 24H2 base images.'}
if($builder -match '(?m)^\s*\$diskImage\s*=\s*Mount-DiskImage'){throw 'Image builder must not depend on Mount-DiskImage.'}
if(-not $builder.Contains('$workingMetadata=Get-REAImageMetadata')){throw 'Builder must verify the exported working WIM with direct DISM metadata.'}
if(-not $builder.Contains('$finalMetadata=Get-REAImageMetadata')){throw 'Builder must verify the final ESD with direct DISM metadata.'}
if(-not $builder.Contains('Optimize-REA-Image.ps1')){throw 'Builder must call the dedicated offline optimizer.'}
if(-not $builder.Contains('InstallESDBytes') -or -not $builder.Contains('BootWimBytes') -or -not $builder.Contains('OtherSetupFilesBytes')){throw 'Build report must include ESD, boot.wim and remaining Setup-file size breakdown.'}
if(-not $builder.Contains('SourceInstallImageReductionBytes') -or -not $builder.Contains('ISOSizeReductionPercent') -or -not $builder.Contains('FinalServicedImageVersion') -or -not $builder.Contains('EnablementPackageState')){throw 'Build report must compare source/final image and ISO sizes and record servicing metadata.'}
if(-not $builder.Contains('$ResetBase=[bool]$reaConfig.ResetBaseDefault')){throw 'Builder must read the ResetBase default from the central REA configuration.'}
foreach($requiredConfigBinding in @(
    '$removeLanguageCompanionCapabilities=[bool]$reaConfig.RemoveLanguageCompanionCapabilities',
    '$omitNetFx3SetupPayload=[bool]$reaConfig.RemoveNetFx3SetupPayloadDefault',
    '$shrinkBootImage=[bool]$reaConfig.ShrinkBootImageDefault'
)){
    if(-not $builder.Contains($requiredConfigBinding)){throw "Builder must read optimization defaults from config/rea.json: $requiredConfigBinding"}
}
foreach($obsoleteSwitch in @('$PreserveRollbackData','$KeepNetFx3SetupPayload','$SkipBootImageShrink')){
    if($builder.Contains($obsoleteSwitch)){throw "The one-click MAX LEAN builder must not expose obsolete tuning switch: $obsoleteSwitch"}
}
if(-not $builder.Contains('Optimize-REA-BootImage.ps1') -or -not $builder.Contains('BootWimSavedBytes')){throw 'Builder must compact boot.wim and report its before/after byte counts.'}
if(-not $builder.Contains('NetFx3SetupPayloadBytesOmitted') -or -not $builder.Contains('LargestSetupFiles') -or -not $builder.Contains('TopLevelDirectorySizes')){throw 'Build report must provide NetFx3 source savings and detailed ISO file/directory size accounting.'}
if(-not $builder.Contains('Refusing to overwrite an existing ISO')){throw 'ISO builder must refuse to overwrite an existing output image.'}
if(([regex]::Matches($builder,'(?m)^\s*InstalledCapabilitiesBeforeCleanup\s*=')).Count -ne 1){throw 'Build report must define InstalledCapabilitiesBeforeCleanup exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$buildReport\s*=\s*\[ordered\]@\{')).Count -ne 1){throw 'Build script must contain exactly one final build report block.'}
$bootOptimizerPath=Join-Path $scriptsDir 'Optimize-REA-BootImage.ps1'
if(-not (Test-Path -LiteralPath $bootOptimizerPath)){throw 'Single-index boot.wim optimizer is missing.'}
$bootOptimizer=Get-Content -LiteralPath $bootOptimizerPath -Raw
foreach($requiredBootToken in @('/Export-Image','/Compress:max','/Bootable','Get-REAImageMetadata','newImages.Count -ne 1','bootIndex -ne 1')){
    if(-not $bootOptimizer.Contains($requiredBootToken)){throw "Boot image optimizer is missing required verification: $requiredBootToken"}
}
if(-not $builder.Contains('sources\sxs') -or -not $builder.Contains('microsoft-windows-netfx3-ondemand-package')){throw 'Builder must identify only the known local NetFx3 CAB source before omitting it.'}

$postInstall=Get-Content (Join-Path $scriptsDir 'Apply-PostInstall.ps1') -Raw
foreach($policyToken in @('DisableNotificationCenter','Biometrics','WbioSrvc','NoWindowsFeatures','stisvc','irmon')){if(-not $postInstall.Contains($policyToken)){throw "Post-install profile is missing the requested feature restriction: $policyToken"}}
foreach($requiredTelemetryToken in @('LimitDiagnosticLogCollection','LimitDumpCollection','DisableCustomerExperienceImprovementProgramTasks','Disable-ScheduledTask','AllowTelemetry')){
    if(-not $postInstall.Contains($requiredTelemetryToken)){throw "Post-install privacy profile is missing: $requiredTelemetryToken"}
}
foreach($requiredTelemetrySetting in @('LimitDiagnosticLogCollection','LimitDumpCollection','DisableCustomerExperienceImprovementProgramTasks')){
    if(-not $config.Telemetry.$requiredTelemetrySetting){throw "Required optional-telemetry reduction is disabled in config: $requiredTelemetrySetting"}
}
if($config.UAC.EnableLUA -ne 1 -or $config.UAC.ConsentPromptBehaviorAdmin -ne 0){throw 'REA must retain UAC/LUA compatibility while suppressing administrator consent prompts.'}
$apps=Get-Content (Join-Path $configDir 'apps.json') -Raw | ConvertFrom-Json
$required=@('Google Chrome','Steam','Discord','OBS Studio','Stremio','EA app','Spotify','SteelSeries GG','FACEIT Client / Anti-Cheat','WhatsApp (Microsoft Store)','Instagram (Microsoft Store)','PresentMon (frame time / latency capture)','Windows Performance Toolkit (WPA)','Microsoft Visual C++ Runtime (x64)','Microsoft Visual C++ Runtime (x86)','Microsoft Edge WebView2 Runtime','DirectX End-User Runtime (Legacy)')
foreach($name in $required){
  if(-not ($apps.Applications | Where-Object Name -eq $name)){throw "Required app is missing from catalog: $name"}
}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$sourceOwnershipIndex=$sourceHelper.IndexOf('The existing marker does not identify a valid REA-managed extraction')
$sourceDeleteIndex=$sourceHelper.IndexOf('Remove-Item -LiteralPath $destination -Recurse -Force')
if($sourceOwnershipIndex -lt 0 -or $sourceDeleteIndex -lt $sourceOwnershipIndex -or -not $sourceHelper.Contains('has no valid REA ownership marker')){throw 'Source extraction may delete only a previously verified REA-managed folder; unowned data must be preserved.'}
if(-not $sourceHelper.Contains('source ISO is inside the extraction destination') -or -not $sourceHelper.Contains('filesystem root as the ISO extraction destination')){throw 'Source extraction must reject overlapping source/destination paths and filesystem roots.'}
if(-not $sourceHelper.Contains("ManagedBy='REA-SourceMedia'") -or -not $sourceHelper.Contains('$old.ManagedBy -ne')){throw 'Source extraction must write and validate an explicit REA ownership marker.'}
if(-not $builder.Contains('$buildRunName') -or -not $builder.Contains('REA-Build-') -or -not $builder.Contains('WorkRoot cannot be a filesystem root') -or -not $builder.Contains('SourceMediaPath overlaps a generated build path')){throw 'Builder must allocate a unique isolated workspace and reject unsafe path overlap.'}
if(-not $builder.Contains('/XF .rea-source.json')){throw 'Builder must not copy the REA extraction ownership marker into the final ISO.'}
foreach($inventoryToken in @('SourceMediaBytes','SourceMediaFileCount','SourceBootWimBytes','SourceSxsBytes','SourceLangpacksBytes','SourceLargestMediaFiles','SourceTopLevelDirectorySizes','SourceToStagedMediaReductionBytes')){
  if(-not $builder.Contains($inventoryToken)){throw "Build report is missing source-versus-final payload accounting: $inventoryToken"}
}
if(-not $builder.Contains('$workFreeGB -lt 30')){throw 'Builder must validate free space before DISM servicing.'}
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}

$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Finalize-REA-ISO.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
  'scripts\Start-REA-Installer.ps1','scripts\Install-Apps.ps1','scripts\Install-Drivers.ps1','scripts\Start-REA-Installer.cmd','scripts\Test-REA.ps1',
  'scripts\Compact-REA.ps1','scripts\SetupComplete.cmd','scripts\Capture-Latency.ps1','scripts\Install-REA-PerformanceTools.ps1','tools\Prepare-REA-Disk.cmd'
)
foreach($relative in $requiredPaths){
  $platformRelative=$relative.Replace('\',[string][IO.Path]::DirectorySeparatorChar)
  if(-not (Test-Path -LiteralPath (Join-Path $root $platformRelative))){throw "Required project file is missing: $relative"}
}
$files=Get-ChildItem $scriptsDir -Filter *.ps1 -File
foreach($file in $files){
  $tokens=$null
  $errors=$null
  [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors) | Out-Null
  if($errors.Count -gt 0){
    $errors | ForEach-Object {Write-Error ("{0}:{1}: {2}" -f $file.Name,$_.Extent.StartLineNumber,$_.Message)}
    throw "PowerShell parse errors found in $($file.Name)"
  }
  Write-Host "PowerShell syntax OK: $($file.Name)" -ForegroundColor Green
}
Write-Host 'REA source validation passed.' -ForegroundColor Green)){throw 'Legacy device driver cleanup must remove only non-inbox, non-boot-critical OEM INF packages.'}
if(-not $builder.Contains('$removeEastAsianBootFonts') -or -not $builder.Contains('cht_boot.ttf') -or -not $builder.Contains('kor_boot.ttf') -or -not $builder.Contains('SetupEastAsianBootFontsRemovedBytes')){throw 'Build must remove and report only the selected East Asian Setup/EFI boot fonts.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('ImageLanguages=$image.Languages') -or -not $builder.Contains('SetupLangpacksBytes') -or -not $builder.Contains('SetupLangpacksFileCount')){throw 'Build report must inventory image languages and remaining Setup language-pack payload.'}
if(-not $builder.Contains('$languageCodes.Count -eq 1') -or -not $builder.Contains('$primaryImageLanguage')){throw 'Language CAB pruning must require one unambiguous base image language.'}
if(-not $builder.Contains('-PrimaryLanguage $primaryImageLanguage')){throw 'Builder must pass the selected image language to the offline capability cleanup.'}
if(-not $builder.Contains('$langpackLanguageMatch.Success') -or -not $builder.Contains('Remove-Item -LiteralPath $langpackFile.FullName -Force')){throw 'Language CAB pruning must remove only CABs whose language can be identified.'}
if(-not $builder.Contains('/Gen-LangINI') -or -not $builder.Contains('Join-Path $stage ''sources\lang.ini''')){throw 'Build must regenerate and verify Setup lang.ini after removing language CABs.'}
if(-not $builder.Contains('SetupLangpacksRemovedBytes') -or -not $builder.Contains('SetupLangIniRegenerated')){throw 'Build manifest/report must expose removed language CAB bytes and lang.ini regeneration state.'}
if(-not $builder.Contains('SetupLangpacksPruningStatus') -or -not $builder.Contains('SetupLangpacksRemovedFilesList') -or -not $builder.Contains('SetupLangpacksUnclassifiedFiles')){throw 'Build manifest/report must disclose language pruning mode, removed CAB paths and preserved unknown CAB count.'}
if(-not $builder.Contains('$langpacksRemovedNames.Add($relativeLangpackPath)') -or -not $builder.Contains('SetupLangpacksRemovedFilesList')){throw 'Build report must list each removed language CAB path.'}
if(-not $builder.Contains('MultipleImageLanguagesPreserved') -or -not $builder.Contains('UnknownImageLanguagePreserved') -or -not $builder.Contains('$langpacksUnclassifiedFiles++')){throw 'Unclear/multi-language sources and unclassified CABs must be preserved and counted.'}
if(-not $builder.Contains('$langpacksFiles=@(Get-ChildItem -LiteralPath $langpacksPath -File -Recurse -Force)')){throw 'Build must remeasure remaining langpacks after cleanup.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-u2'") -or $builder.Contains("'-oi'") -or -not $builder.Contains('[IO.File]::Move($isoBuildTempPath,$OutputIso)') -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use UDF-compatible duplicate optimization, publish only a successful temporary ISO and report its container delta.'}
if(-not $builder.Contains("'.partial.iso'") -or -not $builder.Contains('Remove-Item -LiteralPath $isoBuildTempPath')){throw 'ISO mastering must clean up its temporary output after success or failure.'}
$finalizerPath=Join-Path $scriptsDir 'Finalize-REA-ISO.ps1'
if(-not (Test-Path -LiteralPath $finalizerPath)){throw 'Existing staged media finalizer is missing.'}
$finalizer=Get-Content -LiteralPath $finalizerPath -Raw
foreach($requiredFinalizerToken in @(
    'ManagedBy -eq ''REA-Build''',
    'SourceSHA256 -eq $sourceHash',
    'SourceSha256 -eq $sourceHash',
    'sources\$OEM$\$1\rea-installer\build-manifest.json',
    'FinalizedFromExistingStagedMedia',
    'ReportUnavailableFields',
    'Finalizing the existing staged REA media; DISM servicing will not be repeated.',
    "'-o','-u2'",
    '[IO.File]::Move($isoBuildTempPath,$OutputIso)'
)){
    if(-not $finalizer.Contains($requiredFinalizerToken)){throw "Staged-media finalizer is missing required safety/continuation behavior: $requiredFinalizerToken"}
}
if($finalizer.Contains("'-oi'") -or $finalizer.Contains('Remove-Item -LiteralPath $stage -Recurse') -or $finalizer.Contains('Remove-Item -LiteralPath $BuildWorkspace -Recurse')){
    throw 'Staged-media finalizer must avoid incompatible -oi and must not delete the staged workspace.'
}
if(-not $finalizer.Contains('Remove-Item -LiteralPath $isoBuildTempPath') -or -not $finalizer.Contains('Remove-Item -LiteralPath $reportTempPath')){
    throw 'Staged-media finalizer must clean up temporary ISO/report outputs.'
}
if(-not $finalizer.Contains('$netFx3PayloadFiles=[int][math]::Max([int64]0,[int64]($sourceSxsFiles-$sxsRemainingFileCount))')){ throw 'NetFx3 CAB count must equal source SxS file count minus remaining SxS file count.' }
if(-not $finalizer.Contains('[math]::Max([int64]0,[int64]($outTemp.Length-$targetISOSizeBytes))')){
    throw 'Target ISO size gap must use 64-bit arithmetic for byte counts above Int32 range.'
}
if(-not $builder.Contains('NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles')){
    throw 'Build manifest must persist the exact number of removed NetFx3 CAB files.'
}
if(-not $finalizer.Contains("NetFx3SetupPayloadFilesOmitted") -or -not $finalizer.Contains('$sourceSxsFiles-$sxsRemainingFileCount')){
    throw 'Staged-media finalizer must use the persisted NetFx3 CAB count or derive it for older manifests.'
}
if($finalizer -match '\[math\]::Max\(0,\(\$outTemp\.Length'){
    throw 'Finalizer must not pass an Int32 zero to Math.Max when the other byte-count argument is Int64.'
}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$buildReport\s*=\s*\[ordered\]@\{')).Count -ne 1){throw 'Builder must contain exactly one final build report block.'}
foreach($outputGuardToken in @('[IO.Path]::GetFullPath($OutputIso)','[StringComparison]::OrdinalIgnoreCase','Refusing to overwrite an existing build report','.BuildReport.json')){
  if(-not $builder.Contains($outputGuardToken)){throw "Builder output safety guard is missing: $outputGuardToken"}
}
if(-not $builder.Contains('Add-REA26H2EnablementPackage')){throw 'Image builder must add KB5121794 for eligible 24H2 base images.'}
if($builder -match '(?m)^\s*\$diskImage\s*=\s*Mount-DiskImage'){throw 'Image builder must not depend on Mount-DiskImage.'}
if(-not $builder.Contains('$workingMetadata=Get-REAImageMetadata')){throw 'Builder must verify the exported working WIM with direct DISM metadata.'}
if(-not $builder.Contains('$finalMetadata=Get-REAImageMetadata')){throw 'Builder must verify the final ESD with direct DISM metadata.'}
if(-not $builder.Contains('Optimize-REA-Image.ps1')){throw 'Builder must call the dedicated offline optimizer.'}
if(-not $builder.Contains('InstallESDBytes') -or -not $builder.Contains('BootWimBytes') -or -not $builder.Contains('OtherSetupFilesBytes')){throw 'Build report must include ESD, boot.wim and remaining Setup-file size breakdown.'}
if(-not $builder.Contains('SourceInstallImageReductionBytes') -or -not $builder.Contains('ISOSizeReductionPercent') -or -not $builder.Contains('FinalServicedImageVersion') -or -not $builder.Contains('EnablementPackageState')){throw 'Build report must compare source/final image and ISO sizes and record servicing metadata.'}
if(-not $builder.Contains('$ResetBase=[bool]$reaConfig.ResetBaseDefault')){throw 'Builder must read the ResetBase default from the central REA configuration.'}
foreach($requiredConfigBinding in @(
    '$removeLanguageCompanionCapabilities=[bool]$reaConfig.RemoveLanguageCompanionCapabilities',
    '$omitNetFx3SetupPayload=[bool]$reaConfig.RemoveNetFx3SetupPayloadDefault',
    '$shrinkBootImage=[bool]$reaConfig.ShrinkBootImageDefault'
)){
    if(-not $builder.Contains($requiredConfigBinding)){throw "Builder must read optimization defaults from config/rea.json: $requiredConfigBinding"}
}
foreach($obsoleteSwitch in @('$PreserveRollbackData','$KeepNetFx3SetupPayload','$SkipBootImageShrink')){
    if($builder.Contains($obsoleteSwitch)){throw "The one-click MAX LEAN builder must not expose obsolete tuning switch: $obsoleteSwitch"}
}
if(-not $builder.Contains('Optimize-REA-BootImage.ps1') -or -not $builder.Contains('BootWimSavedBytes')){throw 'Builder must compact boot.wim and report its before/after byte counts.'}
if(-not $builder.Contains('NetFx3SetupPayloadBytesOmitted') -or -not $builder.Contains('LargestSetupFiles') -or -not $builder.Contains('TopLevelDirectorySizes')){throw 'Build report must provide NetFx3 source savings and detailed ISO file/directory size accounting.'}
if(-not $builder.Contains('Refusing to overwrite an existing ISO')){throw 'ISO builder must refuse to overwrite an existing output image.'}
if(([regex]::Matches($builder,'(?m)^\s*InstalledCapabilitiesBeforeCleanup\s*=')).Count -ne 1){throw 'Build report must define InstalledCapabilitiesBeforeCleanup exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$buildReport\s*=\s*\[ordered\]@\{')).Count -ne 1){throw 'Build script must contain exactly one final build report block.'}
$bootOptimizerPath=Join-Path $scriptsDir 'Optimize-REA-BootImage.ps1'
if(-not (Test-Path -LiteralPath $bootOptimizerPath)){throw 'Single-index boot.wim optimizer is missing.'}
$bootOptimizer=Get-Content -LiteralPath $bootOptimizerPath -Raw
foreach($requiredBootToken in @('/Export-Image','/Compress:max','/Bootable','Get-REAImageMetadata','newImages.Count -ne 1','bootIndex -ne 1')){
    if(-not $bootOptimizer.Contains($requiredBootToken)){throw "Boot image optimizer is missing required verification: $requiredBootToken"}
}
if(-not $builder.Contains('sources\sxs') -or -not $builder.Contains('microsoft-windows-netfx3-ondemand-package')){throw 'Builder must identify only the known local NetFx3 CAB source before omitting it.'}

$postInstall=Get-Content (Join-Path $scriptsDir 'Apply-PostInstall.ps1') -Raw
foreach($requiredTelemetryToken in @('LimitDiagnosticLogCollection','LimitDumpCollection','DisableCustomerExperienceImprovementProgramTasks','Disable-ScheduledTask','AllowTelemetry')){
    if(-not $postInstall.Contains($requiredTelemetryToken)){throw "Post-install privacy profile is missing: $requiredTelemetryToken"}
}
foreach($requiredTelemetrySetting in @('LimitDiagnosticLogCollection','LimitDumpCollection','DisableCustomerExperienceImprovementProgramTasks')){
    if(-not $config.Telemetry.$requiredTelemetrySetting){throw "Required optional-telemetry reduction is disabled in config: $requiredTelemetrySetting"}
}
if($config.UAC.EnableLUA -ne 1 -or $config.UAC.ConsentPromptBehaviorAdmin -ne 0){throw 'REA must retain UAC/LUA compatibility while suppressing administrator consent prompts.'}
$apps=Get-Content (Join-Path $configDir 'apps.json') -Raw | ConvertFrom-Json
$required=@('Google Chrome','Steam','Discord','OBS Studio','Stremio','EA app','Spotify','SteelSeries GG','FACEIT Client / Anti-Cheat','WhatsApp (Microsoft Store)','Instagram (Microsoft Store)','PresentMon (frame time / latency capture)','Windows Performance Toolkit (WPA)','Microsoft Visual C++ Runtime (x64)','Microsoft Visual C++ Runtime (x86)','Microsoft Edge WebView2 Runtime','DirectX End-User Runtime (Legacy)')
foreach($name in $required){
  if(-not ($apps.Applications | Where-Object Name -eq $name)){throw "Required app is missing from catalog: $name"}
}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$sourceOwnershipIndex=$sourceHelper.IndexOf('The existing marker does not identify a valid REA-managed extraction')
$sourceDeleteIndex=$sourceHelper.IndexOf('Remove-Item -LiteralPath $destination -Recurse -Force')
if($sourceOwnershipIndex -lt 0 -or $sourceDeleteIndex -lt $sourceOwnershipIndex -or -not $sourceHelper.Contains('has no valid REA ownership marker')){throw 'Source extraction may delete only a previously verified REA-managed folder; unowned data must be preserved.'}
if(-not $sourceHelper.Contains('source ISO is inside the extraction destination') -or -not $sourceHelper.Contains('filesystem root as the ISO extraction destination')){throw 'Source extraction must reject overlapping source/destination paths and filesystem roots.'}
if(-not $sourceHelper.Contains("ManagedBy='REA-SourceMedia'") -or -not $sourceHelper.Contains('$old.ManagedBy -ne')){throw 'Source extraction must write and validate an explicit REA ownership marker.'}
if(-not $builder.Contains('$buildRunName') -or -not $builder.Contains('REA-Build-') -or -not $builder.Contains('WorkRoot cannot be a filesystem root') -or -not $builder.Contains('SourceMediaPath overlaps a generated build path')){throw 'Builder must allocate a unique isolated workspace and reject unsafe path overlap.'}
if(-not $builder.Contains('/XF .rea-source.json')){throw 'Builder must not copy the REA extraction ownership marker into the final ISO.'}
foreach($inventoryToken in @('SourceMediaBytes','SourceMediaFileCount','SourceBootWimBytes','SourceSxsBytes','SourceLangpacksBytes','SourceLargestMediaFiles','SourceTopLevelDirectorySizes','SourceToStagedMediaReductionBytes')){
  if(-not $builder.Contains($inventoryToken)){throw "Build report is missing source-versus-final payload accounting: $inventoryToken"}
}
if(-not $builder.Contains('$workFreeGB -lt 30')){throw 'Builder must validate free space before DISM servicing.'}
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}

$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Finalize-REA-ISO.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
  'scripts\Start-REA-Installer.ps1','scripts\Install-Apps.ps1','scripts\Install-Drivers.ps1','scripts\Start-REA-Installer.cmd','scripts\Test-REA.ps1',
  'scripts\Compact-REA.ps1','scripts\SetupComplete.cmd','scripts\Capture-Latency.ps1','scripts\Install-REA-PerformanceTools.ps1','tools\Prepare-REA-Disk.cmd'
)
foreach($relative in $requiredPaths){
  $platformRelative=$relative.Replace('\',[string][IO.Path]::DirectorySeparatorChar)
  if(-not (Test-Path -LiteralPath (Join-Path $root $platformRelative))){throw "Required project file is missing: $relative"}
}
$files=Get-ChildItem $scriptsDir -Filter *.ps1 -File
foreach($file in $files){
  $tokens=$null
  $errors=$null
  [System.Management.Automation.Language.Parser]::ParseFile($file.FullName,[ref]$tokens,[ref]$errors) | Out-Null
  if($errors.Count -gt 0){
    $errors | ForEach-Object {Write-Error ("{0}:{1}: {2}" -f $file.Name,$_.Extent.StartLineNumber,$_.Message)}
    throw "PowerShell parse errors found in $($file.Name)"
  }
  Write-Host "PowerShell syntax OK: $($file.Name)" -ForegroundColor Green
}
Write-Host 'REA source validation passed.' -ForegroundColor Green