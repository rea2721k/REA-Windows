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
if($config.UAC.EnableLUA -ne 1 -or $config.UAC.ConsentPromptBehaviorAdmin -ne 5 -or $config.UAC.ConsentPromptBehaviorUser -ne 3){throw 'REA must keep UAC enabled with the standard administrator and standard-user elevation prompts.'}
if($config.RemoveWinRE -or $config.DisableSystemRestore -or $config.ResetBaseDefault -or $config.RemoveNetFx3SetupPayloadDefault){throw 'REA 0.5.0 must preserve WinRE, System Restore, update rollback and the .NET 3.5 source payload.'}
if($config.CompactOS -ne 'Default'){throw 'REA must not force CompactOS on the gaming profile.'}
foreach($requiredRemovalPolicy in @('RemoveEastAsianFontCapabilitiesDefault','RemoveEastAsianBootFontsDefault','RemoveLegacyDeviceDriversDefault','RemoveWindowsHelloFaceCapabilityDefault','DisableNotificationCenter','DisableBiometrics','HideOptionalFeaturesUI','DisableWIAService','DisableInfraredService','DisableFloppyService')){ if(-not $config.$requiredRemovalPolicy){throw "Requested REA removal policy is not enabled: $requiredRemovalPolicy"} }
if([double]$config.TargetISOSizeGB -ne 2.75 -or [double]$config.TargetISOSizeMinGB -ne 2.5 -or [double]$config.TargetISOSizeMaxGB -ne 3.0){throw 'REA target profile must use a 2.75 GB aim inside the accepted 2.5-3.0 GB range.'}
$wizard=Get-Content (Join-Path $scriptsDir 'Start-Build-REA.ps1') -Raw
if($wizard -notmatch '\$cvPath\s*=\s*''HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion''' -or -not $wizard.Contains('EditionID')){throw 'Build wizard must detect Windows edition from the registry before using DISM.'}
if(-not $wizard.Contains('$sourceMediaPath=Join-Path $workRoot (''SourceMedia-''+$sourceHash.Substring(0,12))')){throw 'Build wizard must isolate source extraction folders by source ISO SHA-256.'}
if(-not $wizard.Contains('-Wait -PassThru') -or -not $wizard.Contains('exit ([int]$elevatedProcess.ExitCode)')){
  throw 'One-click launcher must wait for the elevated builder and propagate its real exit code.'
}
if(-not $wizard.Contains('REA-MAX-LEAN-26H2-FINAL.Build.log') -or
   -not $wizard.Contains('Start-Transcript') -or
   -not $wizard.Contains('Stop-Transcript')){
  throw 'One-click builder must append a single desktop transcript and close it on success or failure.'
}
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
$sourceExtractPosition=$wizard.IndexOf('& $sourcePrepScript -SourceIso')
$outputCollisionPosition=$wizard.IndexOf('$existingIso=Test-Path -LiteralPath $outputIso -PathType Leaf')
if($sourceExtractPosition -lt 0 -or $outputCollisionPosition -lt 0 -or $outputCollisionPosition -gt $sourceExtractPosition){
  throw 'Unattended builder must reject colliding output names before extracting source media.'
}
if(-not $wizard.Contains("REA-MAX-LEAN-26H2-FINAL.iso") -or -not $wizard.Contains('78EF171D3BA25C783C9B4372860339EE65BF21729037EE0FE8AD2D8133F02B6B')){
  throw 'Unattended builder must use the dedicated release output and pin the verified source ISO SHA-256.'
}
if(-not $wizard.Contains('.BuildMarker.json') -or -not $wizard.Contains('ManagedBy -ne ''REA-ISO-Publisher''') -or -not $wizard.Contains('OutputSHA256') -or -not $wizard.Contains('-UseExistingIso')){
  throw 'One-click builder must validate and recover an existing ISO only through its matching ownership marker and SHA-256.'
}
if($wizard.Contains('SaveFileDialog') -or $wizard.Contains('OpenFileDialog')){
  throw 'One-click unattended builder must not request source/output file-picker interaction.'
}
if($wizard.Contains('System.Windows.Forms') -or $wizard.Contains('MessageBox')){
  throw 'One-click unattended builder must finish in the console without modal dialogs.'
}
$resumePosition=$wizard.IndexOf('Resuming verified staged REA media without repeating DISM servicing')
$sourcePreparationPosition=$wizard.IndexOf('& $sourcePrepScript -SourceIso')
if($resumePosition -lt 0 -or $sourcePreparationPosition -lt 0 -or $resumePosition -gt $sourcePreparationPosition){
  throw 'One-click builder must detect and finalize a hash-owned staged workspace before extracting and servicing the source again.'
}
foreach($resumeToken in @('REA-Build-*','.rea-build-work.json','build-manifest.json','TargetRelease -eq ''Windows 11 26H2''','-BuildWorkspace $selectedWorkspace.Path')){
  if(-not $wizard.Contains($resumeToken)){throw "Safe staged-media resume contract is missing: $resumeToken"}
}
$launcher=Join-Path $root 'REA-MAX-LEAN-BUILD.cmd'
if(-not (Test-Path -LiteralPath $launcher -PathType Leaf)){
  throw 'Root one-click REA-MAX-LEAN-BUILD.cmd launcher is missing.'
}
if($wizard.Contains('$_.Architecture -eq ''x64''')){throw 'Build wizard must not filter using blank Get-WindowsImage architecture properties.'}
$inventoryPath=Join-Path $scriptsDir 'Get-REAComponentInventory.ps1'
$inventory=Get-Content -LiteralPath $inventoryPath -Raw
if(-not $inventory.Contains('WinSxSEnumerationErrors=@($winSxsInventory.EnumerationErrors)') -or
   -not $inventory.Contains('ExceptionType=[string]$record.Exception.GetType().FullName') -or
   -not $inventory.Contains('FullyQualifiedErrorId')){
  throw 'WinSxS inventory must persist actionable path, error ID, exception type and message details.'
}
if(-not $inventory.Contains('WebView2RuntimeInventory=$webView2RuntimeInventory') -or
   -not $inventory.Contains('RuntimeExecutableConfirmed') -or
   -not $inventory.Contains('Edge\.Webview2\.Platform') -or
   -not $inventory.Contains('WebView2RelatedInstalledPackages')){
  throw 'Component inventory must report WebView2 executable discovery, runtime capability and package linkage.'
}
$optimizerText=Get-Content (Join-Path $scriptsDir 'Optimize-REA-Image.ps1') -Raw
$listInitPosition=$optimizerText.IndexOf('$skippedInventoryOperations=New-Object System.Collections.Generic.List[string]')
$driverAuditPosition=$optimizerText.IndexOf('$skippedInventoryOperations.Add(''Legacy driver cleanup:')
if($listInitPosition -lt 0 -or $driverAuditPosition -lt 0 -or $listInitPosition -gt $driverAuditPosition){
  throw 'Optional legacy-driver audit must initialize its result list before recording a best-effort skip.'
}
$builderPath=Join-Path $scriptsDir 'Build-REA.ps1'
$builder=Get-Content -LiteralPath $builderPath -Raw
if(-not $builder.Contains("Version='0.5.0'") -or -not $builder.Contains('ConfigSHA256=$reaConfigHash')){throw 'REA builder must version the 0.5.0 profile and bind manifests to its exact config hash.'}
if(-not $wizard.Contains('$configHash=(Get-FileHash -LiteralPath $configPath -Algorithm SHA256).Hash') -or -not $wizard.Contains('$marker.ConfigSHA256 -eq $configHash') -or -not $wizard.Contains('$manifest.ConfigSHA256 -eq $configHash')){throw 'Staged workspace reuse must require an exact configuration fingerprint, not only the source ISO hash.'}
$finalizer=Get-Content -LiteralPath (Join-Path $scriptsDir 'Finalize-REA-ISO.ps1') -Raw
if(-not $finalizer.Contains('$buildMarker.ConfigSHA256 -ne $configHash') -or -not $finalizer.Contains('ReleaseReadiness=')){throw 'Finalization must bind reports to the profile hash and state native release gates explicitly.'}
$optimizerPath=Join-Path $scriptsDir 'Optimize-REA-Image.ps1'
if(-not (Test-Path -LiteralPath $optimizerPath)){throw 'MAX LEAN offline image optimizer is missing.'}
$optimizer=Get-Content -LiteralPath $optimizerPath -Raw
if(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
if(-not $optimizer.Contains('/Optimize-ProvisionedAppxPackages') -or -not $optimizer.Contains('AppxPackageOptimizationSucceeded')){throw 'Image optimizer must run and report offline provisioned AppX package deduplication.'}
if(-not $optimizer.Contains('^Microsoft\.OneDrive(Sync)?$')){throw 'OneDrive removal pattern must remain enabled.'}
foreach($protectedPattern in @(
  "        '^Microsoft\.WindowsCamera$',",
  "        '^Microsoft\.WindowsSoundRecorder$',",
  "        '^Microsoft\.GamingApp$',",
  "        '^Microsoft\.Xbox(App|GamingOverlay|GameOverlay|\.TCUI|SpeechToTextOverlay|GameCallableUI)$',",
  "        '^Microsoft\.Windows\.Photos$',",
  "        '^Microsoft\.WindowsCalculator$',",
  "        '^Microsoft\.WindowsNotepad$',",
  "        '^Microsoft\.ScreenSketch$',",
  "        '^Microsoft\.Paint$'"
)){
  if($optimizer.Contains($protectedPattern)){throw "Core Windows or Xbox gaming package must not be removed: $protectedPattern"}
}
foreach($optionalCapabilityPattern in @(
  '^Microsoft\.Windows\.PowerShell\.ISE~',
  '^OneCoreUAP\.OneSync~',
  '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~',
  '^Hello\.Face'
)){
  if(-not $optimizer.Contains($optionalCapabilityPattern)){throw "Optional capability cleanup pattern is missing: $optionalCapabilityPattern"}
}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if($config.ResetBaseDefault){throw 'REA must not enable ResetBase by default; update rollback data must be preserved.'}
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
if(-not $builder.Contains('.BuildMarker.json') -or -not $builder.Contains('ManagedBy=''REA-ISO-Publisher''') -or -not $builder.Contains('BuildManifestSHA256=(Get-FileHash -LiteralPath $buildManifestPath -Algorithm SHA256).Hash')){
  throw 'ISO builder must create an atomic hash-bound marker before writing the final BuildReport.'
}
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('TargetISOSizeMinGB=$targetISOSizeMinGB') -or -not $builder.Contains('TargetISOSizeMaxGB=$targetISOSizeMaxGB') -or -not $builder.Contains('TargetISOSizeInAcceptedRange')){throw 'Build manifest/report must report the accepted 2.5-3.0 GB size range.'}
if(-not $optimizer.Contains('Get-WindowsDriver -Path $MountPath -All') -or -not $optimizer.Contains('Remove-WindowsDriver -Path $MountPath') -or -not $optimizer.Contains('$driver.Inbox') -or -not $optimizer.Contains('$driver.BootCritical') -or -not $optimizer.Contains("(?i)^oem[0-9]+\.inf$")){throw 'Legacy driver removal must exclude inbox and boot-critical drivers and require OEM INF names.'}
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
if(-not $builder.Contains('ConvertTo-Json -Depth 12') -or -not $finalizer.Contains('ConvertTo-Json -Depth 12')){
  throw 'Build manifest and final report must preserve nested component-inventory diagnostics at full JSON depth.'
}
if(-not $finalizer.Contains('.BuildMarker.json') -or
   -not $finalizer.Contains('Existing ISO ownership marker, source hash, output path or SHA-256 validation failed') -or
   -not $finalizer.Contains('BuildManifestSHA256 -ne $manifestHash')){
  throw 'Finalizer must verify both the published ISO marker and staged manifest before recovering its report.'
}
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
if(-not $builder.Contains('[int64][math]::Max([int64]0,[int64]($out.Length-$targetISOSizeBytes))')){
    throw 'Build target-size gap must use Int64 overloads; ISO sizes above 2 GB must not be coerced to Int32.'
}
$largeISOSizeGapTest=[int64][math]::Max([int64]0,[int64](5675622400-2728320000))
if($largeISOSizeGapTest -ne [int64]2947302400){
    throw 'Build target-size gap arithmetic must preserve byte differences above Int32.MaxValue.'
}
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
foreach($policyToken in @('DisableNotificationCenter','Biometrics','WbioSrvc','NoWindowsFeatures','stisvc','irmon','flpydisk')){if(-not $postInstall.Contains($policyToken)){throw "Post-install profile is missing the requested feature restriction: $policyToken"}}

foreach($helloPolicyToken in @(
    'SOFTWARE\Policies\Microsoft\PassportForWork',
    'SOFTWARE\Policies\Microsoft\Biometrics',
    'DefaultProfileWindowsHelloForBusinessPolicy',
    'CurrentUserWindowsHelloForBusinessPolicy',
    'MachineWindowsHelloForBusinessPolicy',
    'DefaultProfileBiometricPolicy',
    'CurrentUserBiometricPolicy',
    'MachineBiometricPolicy'
)){
    if(-not $postInstall.Contains($helloPolicyToken)){throw "Windows Hello / biometric policy is missing: $helloPolicyToken"}
}
if(-not $postInstall.Contains('Name Enabled -PropertyType DWord -Value 0')){
    throw 'Windows Hello provisioning and biometric policy must be explicitly disabled, not merely left unconfigured.'
}
foreach($policyToken in @(
    'SettingsPageVisibility',
    'hide:optionalfeatures',
    'DenyDeviceClasses',
    'DenyDeviceClassesRetroactive',
    'DisableModemClass',
    'legacy-device-policy-status.json',
    'onedrive-uninstall-status.json'
)){
    if(-not $postInstall.Contains($policyToken)){throw "Post-install profile is missing required device/UI audit policy: $policyToken"}
}
if($postInstall.Contains("blockedDeviceClasses.Add('{6BDD1FC6-810F-11D0-BEC7-08002BE2092F}')")){
    throw 'WIA must be disabled through its service; denying the entire Image device class may block cameras.'
}
foreach($edgeAuditToken in @(
    'edge-uninstall-status.json',
    'Start-Process -FilePath $edge.FullName',
    '-PassThru',
    'ExitCode',
    'BrowserPresentBefore',
    'BrowserPresentAfter',
    'WebView2PresentBefore',
    'WebView2PresentAfter',
    'WebView2PreservationFailed',
    'UninstallNotConfirmed'
)){
    if(-not $postInstall.Contains($edgeAuditToken)){throw "Edge cleanup must record and verify its real uninstall outcome: $edgeAuditToken"}
}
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

if(-not $builder.Contains('RemovedDeviceDrivers=@($optimizationResult.RemovedDeviceDrivers)') -or -not $builder.Contains('PreservedInboxDeviceDrivers=@($optimizationResult.PreservedInboxDeviceDrivers)') -or -not $builder.Contains('SkippedBootCriticalDeviceDrivers=@($optimizationResult.SkippedBootCriticalDeviceDrivers)')){throw 'Build manifest must report removed and preserved legacy device-driver packages.'}
if(-not $builder.Contains('SetupEastAsianBootFontsRemovedFilesList') -or -not $builder.Contains('SetupEastAsianBootFontsRemovedBytes')){throw 'Build manifest/report must account for removed East Asian Setup boot fonts.'}
if(-not $finalizer.Contains('[switch]$UseExistingIso') -or -not $finalizer.Contains("ReportRecoveredFromExistingISO") -or -not $finalizer.Contains('if($UseExistingIso){')){
    throw 'Finalizer must recover a report for an existing completed ISO without rerunning oscdimg or DISM.'
}
if(-not $finalizer.Contains('$outTemp=Get-Item -LiteralPath $OutputIso') -or -not $finalizer.Contains('if(-not $UseExistingIso){') -or -not $finalizer.Contains('ComponentInventoryBefore=$manifest.ComponentInventoryBefore')){
    throw 'Existing-ISO report recovery must hash and account for the selected ISO and retain component inventory fields.'
}
if(-not $finalizer.Contains('TargetISOSizeInAcceptedRange') -or -not $finalizer.Contains('TargetISOSizeMinGB') -or -not $finalizer.Contains('TargetISOSizeMaxGB')){throw 'Finalizer must report the accepted 2.5-3.0 GB target band.'}
if(-not $finalizer.Contains('RemovedDeviceDrivers=@($manifest.RemovedDeviceDrivers)') -or -not $finalizer.Contains('PreservedInboxDeviceDrivers=@($manifest.PreservedInboxDeviceDrivers)')){throw 'Finalized build report must retain driver-removal audit details.'}

$componentInventoryPath=Join-Path $scriptsDir 'Get-REAComponentInventory.ps1'
if(-not (Test-Path -LiteralPath $componentInventoryPath)){throw 'Offline component inventory helper is missing.'}
$componentInventory=Get-Content -LiteralPath $componentInventoryPath -Raw

$offlineServiceHelperPath=Join-Path $scriptsDir 'Set-REAOfflineServices.ps1'
if(-not (Test-Path -LiteralPath $offlineServiceHelperPath -PathType Leaf)){throw 'Offline SYSTEM hive service helper is missing.'}
$offlineServiceHelper=Get-Content -LiteralPath $offlineServiceHelperPath -Raw
foreach($offlineServiceToken in @(
    '& $regExe load',
    '& $regExe unload',
    'Select',
    'Default',
    'Current',
    'LastKnownGood',
    'ControlSet',
    'RegistryValueKind]::DWord',
    "'Start'",
    '[int]4',
    'HiveUnloaded=$true'
)){
    if(-not $offlineServiceHelper.Contains($offlineServiceToken)){throw "Offline SYSTEM service helper is missing required safety behavior: $offlineServiceToken"}
}
if(-not $optimizer.Contains('Set-REAOfflineServices.ps1') -or -not $optimizer.Contains('OfflineServiceChanges=@($offlineServiceChanges)')){
    throw 'Offline image optimizer must invoke and return the legacy service startup audit.'
}
foreach($serviceBinding in @(
    '-DisableBiometricsService:$disableBiometricsService',
    '-DisableWIAService:$disableWIAService',
    '-DisableInfraredService:$disableInfraredService',
    '-DisableFloppyService:$disableFloppyService',
    'OfflineServiceChanges=@($optimizationResult.OfflineServiceChanges)'
)){
    if(-not $builder.Contains($serviceBinding)){throw "Build manifest/report is missing offline legacy service configuration: $serviceBinding"}
}
if(([regex]::Matches($builder,'(?m)^\s*OfflineServiceChanges=')).Count -ne 2){
    throw 'Build manifest and final report must each include exactly one OfflineServiceChanges field.'
}
foreach($legacyCapability in @(
    '^Browser\.InternetExplorer~',
    '^Windows\.WinOcr~',
    '^Windows\.Telnet\.Client~',
    '^Windows\.TFTP\.Client~',
    '^Windows\.SimpleTCP\.Content~',
    '^Windows\.DirectoryServices\.ADAM\.Client\.Content~',
    '^Microsoft\.Wallpapers\.Extended~'
)){
    if(-not $optimizer.Contains($legacyCapability)){throw "Offline capability cleanup is missing a requested legacy capability: $legacyCapability"}
}
if(-not $config.RemoveEdgeBrowserOffline -or -not $config.KeepWebView2){
    throw 'The REA profile must remove Edge offline while retaining WebView2.'
}
if(-not $builder.Contains('$removeEdgeBrowserPayload=[bool]$reaConfig.RemoveEdgeBrowserOffline') -or -not $builder.Contains('-RemoveEdgeBrowserPayload:$removeEdgeBrowserPayload')){
    throw 'Build must pass the offline Edge removal setting to the optimizer.'
}
foreach($edgeOfflineToken in @(
'$edgeWebView2PayloadsBefore',
    'RemovedEdgeBrowserPayloads',
    'EdgeBrowserPayloadBytesRemoved',
    'WebView2RetainedAfterOfflineCleanup',
    'Remove-REAEdgeBrowserPayload.ps1',
    '$edgeBrowserPayloadsAfter'
)){
    if(-not $optimizer.Contains($edgeOfflineToken)){throw "Offline Edge cleanup is missing a required path guard or audit field: $edgeOfflineToken"}
}
$edgePayloadHelperPath=Join-Path $scriptsDir 'Remove-REAEdgeBrowserPayload.ps1'
if(-not (Test-Path -LiteralPath $edgePayloadHelperPath -PathType Leaf)){throw 'Offline Edge payload helper is missing.'}
$edgePayloadHelper=Get-Content -LiteralPath $edgePayloadHelperPath -Raw
foreach($edgeHelperToken in @(
    'msedgewebview2.exe',
    'Program Files (x86)\Microsoft\Edge\Application',
    'Program Files\Microsoft\Edge\Application',
    'Microsoft\EdgeWebView\Application',
    'FileAttributes]::ReparsePoint',
    'catch [System.IO.FileNotFoundException]',
    'catch [System.IO.DirectoryNotFoundException]',
    'Get-REAItemAttributesOrNull -Path $entry',
    '$script:reaEdgeSkippedVolatilePaths.Add($Path)',
    '[IO.Directory]::GetFileSystemEntries($current)',
    'DestinationFollowed=$false',
    '[IO.Directory]::Delete($Path,$false)',
    'takeown.exe',
    'icacls.exe',
    "/grant '*S-1-5-32-544:F' /C",
    'WebView2Retained=[bool]',
    'BrowserBytesRemoved=[int64]$bytesRemoved'
)){
    if(-not $edgePayloadHelper.Contains($edgeHelperToken)){throw "Edge removal helper is missing a required path guard, WebView2 check or audit field: $edgeHelperToken"}
}
if(-not $optimizer.Contains("Remove-REAEdgeBrowserPayload.ps1") -or -not $optimizer.Contains('$edgeRemovalResult=& $edgeRemovalHelper -MountPath $MountPath')){
    throw 'Offline image optimizer must call the tested Edge payload helper.'
}
if(-not $edgePayloadHelper.Contains("Status='SkippedWebView2NotConfirmed'") -or
   -not $optimizer.Contains('if([string]$edgeRemovalResult.Status -eq ''SkippedWebView2NotConfirmed'')') -or
   -not $optimizer.Contains('if($edgePayloadRemovalStatus -eq ''SkippedWebView2NotConfirmed'')')){
    throw 'Best-effort Edge removal must preserve Edge and continue the build when WebView2 cannot be confirmed.'
}

$edgeSkipBranch=[regex]::Match($optimizer,'(?s)if\(\$edgePayloadRemovalStatus -eq ''SkippedWebView2NotConfirmed''\)\{(?<body>.*?)\}\s*elseif')
if(-not $edgeSkipBranch.Success){
    throw 'Optimizer is missing the explicit non-fatal WebView2-unconfirmed branch.'
}
if($edgeSkipBranch.Groups['body'].Value -match '(?i)\bthrow\b|\.Count\s*-lt'){
    throw 'WebView2-unconfirmed Edge skip must not fail based on before/after inventory counts.'
}
$edgeBeforeBlock=[regex]::Match($optimizer,'(?s)\$edgeBrowserPayloadsBefore=@\(\$componentInventoryBefore\.TargetPayloads\s*\|\s*Where-Object\s*\{(?<body>.*?)\}\)\s*\$edgeWebView2PayloadsBefore=')
if(-not $edgeBeforeBlock.Success -or $edgeBeforeBlock.Groups['body'].Value -notmatch '\.Exists'){
    throw 'Pre-cleanup Edge inventory must count only payload paths that actually exist.'
}
foreach($bestEffortToken in @(
    'SkippedProvisionedApps=@($skippedApps.ToArray())',
    'SkippedCapabilities=@($skippedCapabilities.ToArray())',
    'SkippedDeviceDrivers=@($skippedDeviceDrivers.ToArray())',
    'SkippedOneDriveSetup=@($skippedOneDriveSetup.ToArray())',
    'SkippedInventoryOperations=@($skippedInventoryOperations.ToArray())',
    'ResetBaseApplied=[bool]($ResetBase -and $componentCleanupSucceeded)',
    'retrying without ResetBase',
    'Could not remove optional provisioned app',
    'Could not remove optional capability',
    'Could not remove optional OEM driver',
    'Could not remove optional Windows feature'
)){
    if(-not $optimizer.Contains($bestEffortToken)){
        throw "Optional cleanup must continue and report individual failures: $bestEffortToken"
    }
}
if(-not (Test-Path -LiteralPath (Join-Path $root 'tests\Test-EdgeOfflineRemoval.ps1') -PathType Leaf)){
    throw 'Windows Edge payload removal regression test is missing.'
}
$edgeRemovalTest=Get-Content -LiteralPath (Join-Path $root 'tests\Test-EdgeOfflineRemoval.ps1') -Raw
if(-not $edgeRemovalTest.Contains("SkippedWebView2NotConfirmed") -or
   -not $edgeRemovalTest.Contains("missing-WebView2 best-effort skip passed")){
    throw 'Edge regression test must verify that missing WebView2 is a non-fatal skip.'
}
foreach($junctionTestToken in @('mklink /J','DestinationFollowed -ne $false','$outsideTargetFile')){
foreach($volatilePathTestToken in @('logo.png.DATA','Get-REAItemAttributesOrNull -Path $vanishedPath','$script:reaEdgeSkippedVolatilePaths.Contains($vanishedPath)')){
    if(-not $edgeRemovalTest.Contains($volatilePathTestToken)){
        throw "Edge volatile-path regression test is missing required behavior: $volatilePathTestToken"
    }
}
    if(-not $edgeRemovalTest.Contains($junctionTestToken)){
        throw "Edge reparse-point regression test is missing a required junction-safety assertion: $junctionTestToken"
    }
}
if($optimizer -match '(?i)Remove-Item[^\r\n]*EdgeWebView'){
    throw 'Offline Edge cleanup must never delete the separate WebView2 runtime path.'
}
foreach($edgeReportToken in @(
    'RemovedEdgeBrowserPayloads=@($optimizationResult.RemovedEdgeBrowserPayloads)',
    'EdgeReparsePointsRemoved=@($optimizationResult.EdgeReparsePointsRemoved)',
    'EdgeVolatilePathsSkipped=@($optimizationResult.EdgeVolatilePathsSkipped)',
    'EdgeBrowserPayloadBytesRemoved=[int64]$optimizationResult.EdgeBrowserPayloadBytesRemoved',
    'WebView2RetainedAfterOfflineCleanup=[bool]$optimizationResult.WebView2RetainedAfterOfflineCleanup'
)){
    if(([regex]::Matches($builder,[regex]::Escape($edgeReportToken))).Count -ne 2){
        throw "Build manifest and final report must each include offline Edge audit field: $edgeReportToken"
    }
}
foreach($edgeFinalizerToken in @(
    'RemovedEdgeBrowserPayloads=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeVolatilePathsSkipped=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeBrowserPayloadBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties',
    'WebView2RetainedAfterOfflineCleanup=[bool]$(if($null -ne $manifest.PSObject.Properties'
)){
    if(-not $finalizer.Contains($edgeFinalizerToken)){throw "Finalizer is missing backwards-compatible Edge audit field: $edgeFinalizerToken"}
}
foreach($bestEffortField in @(
    'SkippedProvisionedApps','SkippedCapabilities','SkippedDeviceDrivers','SkippedOneDriveSetup',
    'SkippedOfflineServices','SkippedInventoryOperations','ComponentCleanupSucceeded',
    'ComponentCleanupExitCode','ComponentCleanupWarnings','EdgePostCleanupWarnings',
    'BeforeInventoryStatus','AfterInventoryStatus','ResetBaseApplied','SkippedOptionalFeatures'
)){
    if(([regex]::Matches($builder,(("(?m)^\s*{0}=" -f [regex]::Escape($bestEffortField))))).Count -ne 2){
        throw "Build manifest and final report must both contain best-effort audit field: $bestEffortField"
    }
    if(-not $finalizer.Contains($bestEffortField)){
        throw "ISO finalizer must retain best-effort audit field: $bestEffortField"
    }
}
if(-not $config.DisableModemClass){throw 'The REA profile must block new modem-class device installs.'}
if(-not $builder.Contains("'DisableModemClass'")){throw 'Build configuration validation must require DisableModemClass.'}
if(-not (Test-Path -LiteralPath (Join-Path $root 'tests\Test-OfflineServiceDisable.ps1') -PathType Leaf)){
    throw 'Windows offline SYSTEM hive regression test is missing.'
}
foreach($inventoryRequiredToken in @('Get-AppxProvisionedPackage','Get-WindowsCapability','Get-WindowsOptionalFeature','Get-WindowsPackage','Get-WindowsDriver','EdgeBrowserX86','EdgeWebView2X86','EdgeRelatedInstalledPackages','EdgeRelatedProvisionedApps','Get-REATopLevelPayloadInventory','WinSxSTopFolders','SystemAppsTopFolders','WinSxSInventoryComplete','SystemAppsInventoryComplete','OneDriveClientX86','OneDriveSetupSystem32','OneDriveSetupSysWOW64','DriverStoreFileRepository','TargetPayloads','DirectorySizes')){
    if(-not $componentInventory.Contains($inventoryRequiredToken)){throw "Offline component inventory is missing required audit coverage: $inventoryRequiredToken"}
}
if(-not $optimizer.Contains('Get-REAComponentInventory.ps1') -or -not $optimizer.Contains('ComponentInventoryBefore=$componentInventoryBefore') -or -not $optimizer.Contains('ComponentInventoryAfter=$componentInventoryAfter')){
    throw 'Offline optimizer must capture component inventories both before and after cleanup.'
}
if(-not $builder.Contains('ComponentInventoryBefore=$optimizationResult.ComponentInventoryBefore') -or -not $builder.Contains('ComponentInventoryAfter=$optimizationResult.ComponentInventoryAfter')){
    throw 'Build manifest and report must retain before/after component inventories.'
}
if(-not $config.RemoveOneDrive -or -not $config.RemoveEdgeBrowserBestEffort){
    throw 'The REA profile must remove OneDrive and the Edge browser while retaining WebView2.'
}

if(-not $optimizer.Contains('[switch]$RemoveOneDriveSetup') -or -not $optimizer.Contains('if($RemoveOneDriveSetup -and $measure)')){
    throw 'OneDrive setup removal must be explicitly config-gated.'
}
$oneDriveRemovalHelperPath=Join-Path $scriptsDir 'Remove-REAOfflineBootstrapper.ps1'
if(-not (Test-Path -LiteralPath $oneDriveRemovalHelperPath -PathType Leaf)){
    throw 'Protected offline OneDrive bootstrapper removal helper is missing.'
}
$oneDriveRemovalHelper=Get-Content -LiteralPath $oneDriveRemovalHelperPath -Raw
foreach($oneDriveRemovalToken in @(
    'Windows\System32\OneDriveSetup.exe',
    'Windows\SysWOW64\OneDriveSetup.exe',
    'takeown.exe',
    'icacls.exe',
    '/reset /C',
    "/grant '*S-1-5-32-544:F' /C",
    'ACLRecoveryApplied'
)){
    if(-not $oneDriveRemovalHelper.Contains($oneDriveRemovalToken)){
        throw "Protected OneDrive removal helper is missing a required path guard or ACL recovery operation: $oneDriveRemovalToken"
    }
}
if(-not $optimizer.Contains('Remove-REAOfflineBootstrapper.ps1') -or -not $optimizer.Contains('$oneDriveRemovalResult=& $oneDriveRemovalHelper -MountPath $MountPath -Path $setupPath')){
    throw 'Offline optimizer must invoke the guarded OneDrive bootstrapper helper and verify its result.'
}
if(-not $builder.Contains('$removeOneDriveSetup=[bool]$reaConfig.RemoveOneDrive') -or -not $builder.Contains('-RemoveOneDriveSetup:$removeOneDriveSetup')){
    throw 'Build script must pass the OneDrive cleanup policy to the offline optimizer.'
}
foreach($auditField in @('OneDriveSetupBefore','RemovedOneDriveSetup','OneDriveSetupBytesRemoved','EdgePayloadRemovalStatus','EdgePayloadRemovalReason')){
    $auditFieldCount=[regex]::Matches($builder,("(?m)^\s*{0}=" -f [regex]::Escape($auditField))).Count
    if($auditFieldCount -ne 2){throw "Build manifest and final report must each contain exactly one $auditField field; found $auditFieldCount."}
}

foreach($payloadCleanupToken in @(
    "Windows\System32\OneDriveSetup.exe",
    "Windows\SysWOW64\OneDriveSetup.exe",
    'Get-FileHash -LiteralPath $Path -Algorithm SHA256',
    'RemovedOneDriveSetup',
    'OneDriveSetupBytesRemoved',
    'EdgePayloadRemovalStatus',
    'EdgePayloadRemovalReason'
)){
    if(-not $optimizer.Contains($payloadCleanupToken)){throw "Offline payload cleanup is missing required audit/safety behavior: $payloadCleanupToken"}
}
if($optimizer -match '(?i)Remove-Item[^\r\n]*WinSxS|Remove-Item[^\r\n]*SystemApps|Remove-Item[^\r\n]*EdgeWebView'){
    throw 'Offline payload cleanup must not directly delete WinSxS, SystemApps, or WebView2 payloads.'
}
foreach($reportToken in @(
    'OneDriveSetupBytesRemoved=[int64]$optimizationResult.OneDriveSetupBytesRemoved',
    'EdgePayloadRemovalStatus=[string]$optimizationResult.EdgePayloadRemovalStatus',
    'RemovedOneDriveSetup=@($optimizationResult.RemovedOneDriveSetup)'
)){
    if(-not $builder.Contains($reportToken)){throw "Build manifest/report is missing offline payload cleanup accounting: $reportToken"}
}
foreach($reportToken in @(
    'OneDriveSetupBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties',
    'EdgePayloadRemovalStatus=$(if($null -ne $manifest.PSObject.Properties',
    'RemovedOneDriveSetup=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeReparsePointsRemoved=$(if($null -ne $manifest.PSObject.Properties'
)){
    if(-not $finalizer.Contains($reportToken)){throw "Finalizer is missing backward-compatible payload audit recovery: $reportToken"}
}

if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}

$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Finalize-REA-ISO.ps1','scripts\Optimize-REA-Image.ps1','scripts\Remove-REAOfflineBootstrapper.ps1','scripts\Set-REAOfflineServices.ps1','scripts\Remove-REAEdgeBrowserPayload.ps1','scripts\Get-REAComponentInventory.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
  'scripts\Start-REA-Installer.ps1','scripts\Install-Apps.ps1','scripts\Install-Drivers.ps1','scripts\Start-REA-Installer.cmd','scripts\Test-REA.ps1',
  'tests\Test-OneDriveOfflineRemoval.ps1','tests\Test-ComponentInventory.ps1',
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
Write-Host 'REA source validation passed.' -ForegroundColor Green)){throw 'OneDrive removal pattern must remain enabled.'}
foreach($protectedPattern in @(
  "        '^Microsoft\.WindowsCamera$',",
  "        '^Microsoft\.WindowsSoundRecorder$',",
  "        '^Microsoft\.GamingApp$',",
  "        '^Microsoft\.Xbox(App|GamingOverlay|GameOverlay|\.TCUI|SpeechToTextOverlay|GameCallableUI)$',",
  "        '^Microsoft\.Windows\.Photos$',",
  "        '^Microsoft\.WindowsCalculator$',",
  "        '^Microsoft\.WindowsNotepad$',",
  "        '^Microsoft\.ScreenSketch$',",
  "        '^Microsoft\.Paint$'"
)){
  if($optimizer.Contains($protectedPattern)){throw "Core Windows or Xbox gaming package must not be removed: $protectedPattern"}
}
foreach($optionalCapabilityPattern in @(
  '^Microsoft\.Windows\.PowerShell\.ISE~',
  '^OneCoreUAP\.OneSync~',
  '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~',
  '^Hello\.Face'
)){
  if(-not $optimizer.Contains($optionalCapabilityPattern)){throw "Optional capability cleanup pattern is missing: $optionalCapabilityPattern"}
}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if($config.ResetBaseDefault){throw 'REA must not enable ResetBase by default; update rollback data must be preserved.'}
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
if(-not $builder.Contains('.BuildMarker.json') -or -not $builder.Contains('ManagedBy=''REA-ISO-Publisher''') -or -not $builder.Contains('BuildManifestSHA256=(Get-FileHash -LiteralPath $buildManifestPath -Algorithm SHA256).Hash')){
  throw 'ISO builder must create an atomic hash-bound marker before writing the final BuildReport.'
}
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('TargetISOSizeMinGB=$targetISOSizeMinGB') -or -not $builder.Contains('TargetISOSizeMaxGB=$targetISOSizeMaxGB') -or -not $builder.Contains('TargetISOSizeInAcceptedRange')){throw 'Build manifest/report must report the accepted 2.5-3.0 GB size range.'}
if(-not $optimizer.Contains('Get-WindowsDriver -Path $MountPath -All') -or -not $optimizer.Contains('Remove-WindowsDriver -Path $MountPath') -or -not $optimizer.Contains('$driver.Inbox') -or -not $optimizer.Contains('$driver.BootCritical') -or -not $optimizer.Contains("(?i)^oem[0-9]+\.inf$")){throw 'Legacy driver removal must exclude inbox and boot-critical drivers and require OEM INF names.'}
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
if(-not $builder.Contains('ConvertTo-Json -Depth 12') -or -not $finalizer.Contains('ConvertTo-Json -Depth 12')){
  throw 'Build manifest and final report must preserve nested component-inventory diagnostics at full JSON depth.'
}
if(-not $finalizer.Contains('.BuildMarker.json') -or
   -not $finalizer.Contains('Existing ISO ownership marker, source hash, output path or SHA-256 validation failed') -or
   -not $finalizer.Contains('BuildManifestSHA256 -ne $manifestHash')){
  throw 'Finalizer must verify both the published ISO marker and staged manifest before recovering its report.'
}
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
if(-not $builder.Contains('[int64][math]::Max([int64]0,[int64]($out.Length-$targetISOSizeBytes))')){
    throw 'Build target-size gap must use Int64 overloads; ISO sizes above 2 GB must not be coerced to Int32.'
}
$largeISOSizeGapTest=[int64][math]::Max([int64]0,[int64](5675622400-2728320000))
if($largeISOSizeGapTest -ne [int64]2947302400){
    throw 'Build target-size gap arithmetic must preserve byte differences above Int32.MaxValue.'
}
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
foreach($policyToken in @('DisableNotificationCenter','Biometrics','WbioSrvc','NoWindowsFeatures','stisvc','irmon','flpydisk')){if(-not $postInstall.Contains($policyToken)){throw "Post-install profile is missing the requested feature restriction: $policyToken"}}

foreach($helloPolicyToken in @(
    'SOFTWARE\Policies\Microsoft\PassportForWork',
    'SOFTWARE\Policies\Microsoft\Biometrics',
    'DefaultProfileWindowsHelloForBusinessPolicy',
    'CurrentUserWindowsHelloForBusinessPolicy',
    'MachineWindowsHelloForBusinessPolicy',
    'DefaultProfileBiometricPolicy',
    'CurrentUserBiometricPolicy',
    'MachineBiometricPolicy'
)){
    if(-not $postInstall.Contains($helloPolicyToken)){throw "Windows Hello / biometric policy is missing: $helloPolicyToken"}
}
if(-not $postInstall.Contains('Name Enabled -PropertyType DWord -Value 0')){
    throw 'Windows Hello provisioning and biometric policy must be explicitly disabled, not merely left unconfigured.'
}
foreach($policyToken in @(
    'SettingsPageVisibility',
    'hide:optionalfeatures',
    'DenyDeviceClasses',
    'DenyDeviceClassesRetroactive',
    'DisableModemClass',
    'legacy-device-policy-status.json',
    'onedrive-uninstall-status.json'
)){
    if(-not $postInstall.Contains($policyToken)){throw "Post-install profile is missing required device/UI audit policy: $policyToken"}
}
if($postInstall.Contains("blockedDeviceClasses.Add('{6BDD1FC6-810F-11D0-BEC7-08002BE2092F}')")){
    throw 'WIA must be disabled through its service; denying the entire Image device class may block cameras.'
}
foreach($edgeAuditToken in @(
    'edge-uninstall-status.json',
    'Start-Process -FilePath $edge.FullName',
    '-PassThru',
    'ExitCode',
    'BrowserPresentBefore',
    'BrowserPresentAfter',
    'WebView2PresentBefore',
    'WebView2PresentAfter',
    'WebView2PreservationFailed',
    'UninstallNotConfirmed'
)){
    if(-not $postInstall.Contains($edgeAuditToken)){throw "Edge cleanup must record and verify its real uninstall outcome: $edgeAuditToken"}
}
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

if(-not $builder.Contains('RemovedDeviceDrivers=@($optimizationResult.RemovedDeviceDrivers)') -or -not $builder.Contains('PreservedInboxDeviceDrivers=@($optimizationResult.PreservedInboxDeviceDrivers)') -or -not $builder.Contains('SkippedBootCriticalDeviceDrivers=@($optimizationResult.SkippedBootCriticalDeviceDrivers)')){throw 'Build manifest must report removed and preserved legacy device-driver packages.'}
if(-not $builder.Contains('SetupEastAsianBootFontsRemovedFilesList') -or -not $builder.Contains('SetupEastAsianBootFontsRemovedBytes')){throw 'Build manifest/report must account for removed East Asian Setup boot fonts.'}
if(-not $finalizer.Contains('[switch]$UseExistingIso') -or -not $finalizer.Contains("ReportRecoveredFromExistingISO") -or -not $finalizer.Contains('if($UseExistingIso){')){
    throw 'Finalizer must recover a report for an existing completed ISO without rerunning oscdimg or DISM.'
}
if(-not $finalizer.Contains('$outTemp=Get-Item -LiteralPath $OutputIso') -or -not $finalizer.Contains('if(-not $UseExistingIso){') -or -not $finalizer.Contains('ComponentInventoryBefore=$manifest.ComponentInventoryBefore')){
    throw 'Existing-ISO report recovery must hash and account for the selected ISO and retain component inventory fields.'
}
if(-not $finalizer.Contains('TargetISOSizeInAcceptedRange') -or -not $finalizer.Contains('TargetISOSizeMinGB') -or -not $finalizer.Contains('TargetISOSizeMaxGB')){throw 'Finalizer must report the accepted 2.5-3.0 GB target band.'}
if(-not $finalizer.Contains('RemovedDeviceDrivers=@($manifest.RemovedDeviceDrivers)') -or -not $finalizer.Contains('PreservedInboxDeviceDrivers=@($manifest.PreservedInboxDeviceDrivers)')){throw 'Finalized build report must retain driver-removal audit details.'}

$componentInventoryPath=Join-Path $scriptsDir 'Get-REAComponentInventory.ps1'
if(-not (Test-Path -LiteralPath $componentInventoryPath)){throw 'Offline component inventory helper is missing.'}
$componentInventory=Get-Content -LiteralPath $componentInventoryPath -Raw

$offlineServiceHelperPath=Join-Path $scriptsDir 'Set-REAOfflineServices.ps1'
if(-not (Test-Path -LiteralPath $offlineServiceHelperPath -PathType Leaf)){throw 'Offline SYSTEM hive service helper is missing.'}
$offlineServiceHelper=Get-Content -LiteralPath $offlineServiceHelperPath -Raw
foreach($offlineServiceToken in @(
    '& $regExe load',
    '& $regExe unload',
    'Select',
    'Default',
    'Current',
    'LastKnownGood',
    'ControlSet',
    'RegistryValueKind]::DWord',
    "'Start'",
    '[int]4',
    'HiveUnloaded=$true'
)){
    if(-not $offlineServiceHelper.Contains($offlineServiceToken)){throw "Offline SYSTEM service helper is missing required safety behavior: $offlineServiceToken"}
}
if(-not $optimizer.Contains('Set-REAOfflineServices.ps1') -or -not $optimizer.Contains('OfflineServiceChanges=@($offlineServiceChanges)')){
    throw 'Offline image optimizer must invoke and return the legacy service startup audit.'
}
foreach($serviceBinding in @(
    '-DisableBiometricsService:$disableBiometricsService',
    '-DisableWIAService:$disableWIAService',
    '-DisableInfraredService:$disableInfraredService',
    '-DisableFloppyService:$disableFloppyService',
    'OfflineServiceChanges=@($optimizationResult.OfflineServiceChanges)'
)){
    if(-not $builder.Contains($serviceBinding)){throw "Build manifest/report is missing offline legacy service configuration: $serviceBinding"}
}
if(([regex]::Matches($builder,'(?m)^\s*OfflineServiceChanges=')).Count -ne 2){
    throw 'Build manifest and final report must each include exactly one OfflineServiceChanges field.'
}
foreach($legacyCapability in @(
    '^Browser\.InternetExplorer~',
    '^Windows\.WinOcr~',
    '^Windows\.Telnet\.Client~',
    '^Windows\.TFTP\.Client~',
    '^Windows\.SimpleTCP\.Content~',
    '^Windows\.DirectoryServices\.ADAM\.Client\.Content~',
    '^Microsoft\.Wallpapers\.Extended~'
)){
    if(-not $optimizer.Contains($legacyCapability)){throw "Offline capability cleanup is missing a requested legacy capability: $legacyCapability"}
}
if(-not $config.RemoveEdgeBrowserOffline -or -not $config.KeepWebView2){
    throw 'The REA profile must remove Edge offline while retaining WebView2.'
}
if(-not $builder.Contains('$removeEdgeBrowserPayload=[bool]$reaConfig.RemoveEdgeBrowserOffline') -or -not $builder.Contains('-RemoveEdgeBrowserPayload:$removeEdgeBrowserPayload')){
    throw 'Build must pass the offline Edge removal setting to the optimizer.'
}
foreach($edgeOfflineToken in @(
'$edgeWebView2PayloadsBefore',
    'RemovedEdgeBrowserPayloads',
    'EdgeBrowserPayloadBytesRemoved',
    'WebView2RetainedAfterOfflineCleanup',
    'Remove-REAEdgeBrowserPayload.ps1',
    '$edgeBrowserPayloadsAfter'
)){
    if(-not $optimizer.Contains($edgeOfflineToken)){throw "Offline Edge cleanup is missing a required path guard or audit field: $edgeOfflineToken"}
}
$edgePayloadHelperPath=Join-Path $scriptsDir 'Remove-REAEdgeBrowserPayload.ps1'
if(-not (Test-Path -LiteralPath $edgePayloadHelperPath -PathType Leaf)){throw 'Offline Edge payload helper is missing.'}
$edgePayloadHelper=Get-Content -LiteralPath $edgePayloadHelperPath -Raw
foreach($edgeHelperToken in @(
    'msedgewebview2.exe',
    'Program Files (x86)\Microsoft\Edge\Application',
    'Program Files\Microsoft\Edge\Application',
    'Microsoft\EdgeWebView\Application',
    'FileAttributes]::ReparsePoint',
    'catch [System.IO.FileNotFoundException]',
    'catch [System.IO.DirectoryNotFoundException]',
    'Get-REAItemAttributesOrNull -Path $entry',
    '$script:reaEdgeSkippedVolatilePaths.Add($Path)',
    '[IO.Directory]::GetFileSystemEntries($current)',
    'DestinationFollowed=$false',
    '[IO.Directory]::Delete($Path,$false)',
    'takeown.exe',
    'icacls.exe',
    "/grant '*S-1-5-32-544:F' /C",
    'WebView2Retained=[bool]',
    'BrowserBytesRemoved=[int64]$bytesRemoved'
)){
    if(-not $edgePayloadHelper.Contains($edgeHelperToken)){throw "Edge removal helper is missing a required path guard, WebView2 check or audit field: $edgeHelperToken"}
}
if(-not $optimizer.Contains("Remove-REAEdgeBrowserPayload.ps1") -or -not $optimizer.Contains('$edgeRemovalResult=& $edgeRemovalHelper -MountPath $MountPath')){
    throw 'Offline image optimizer must call the tested Edge payload helper.'
}
if(-not $edgePayloadHelper.Contains("Status='SkippedWebView2NotConfirmed'") -or
   -not $optimizer.Contains('if([string]$edgeRemovalResult.Status -eq ''SkippedWebView2NotConfirmed'')') -or
   -not $optimizer.Contains('if($edgePayloadRemovalStatus -eq ''SkippedWebView2NotConfirmed'')')){
    throw 'Best-effort Edge removal must preserve Edge and continue the build when WebView2 cannot be confirmed.'
}

$edgeSkipBranch=[regex]::Match($optimizer,'(?s)if\(\$edgePayloadRemovalStatus -eq ''SkippedWebView2NotConfirmed''\)\{(?<body>.*?)\}\s*elseif')
if(-not $edgeSkipBranch.Success){
    throw 'Optimizer is missing the explicit non-fatal WebView2-unconfirmed branch.'
}
if($edgeSkipBranch.Groups['body'].Value -match '(?i)\bthrow\b|\.Count\s*-lt'){
    throw 'WebView2-unconfirmed Edge skip must not fail based on before/after inventory counts.'
}
$edgeBeforeBlock=[regex]::Match($optimizer,'(?s)\$edgeBrowserPayloadsBefore=@\(\$componentInventoryBefore\.TargetPayloads\s*\|\s*Where-Object\s*\{(?<body>.*?)\}\)\s*\$edgeWebView2PayloadsBefore=')
if(-not $edgeBeforeBlock.Success -or $edgeBeforeBlock.Groups['body'].Value -notmatch '\.Exists'){
    throw 'Pre-cleanup Edge inventory must count only payload paths that actually exist.'
}
foreach($bestEffortToken in @(
    'SkippedProvisionedApps=@($skippedApps.ToArray())',
    'SkippedCapabilities=@($skippedCapabilities.ToArray())',
    'SkippedDeviceDrivers=@($skippedDeviceDrivers.ToArray())',
    'SkippedOneDriveSetup=@($skippedOneDriveSetup.ToArray())',
    'SkippedInventoryOperations=@($skippedInventoryOperations.ToArray())',
    'ResetBaseApplied=[bool]($ResetBase -and $componentCleanupSucceeded)',
    'retrying without ResetBase',
    'Could not remove optional provisioned app',
    'Could not remove optional capability',
    'Could not remove optional OEM driver',
    'Could not remove optional Windows feature'
)){
    if(-not $optimizer.Contains($bestEffortToken)){
        throw "Optional cleanup must continue and report individual failures: $bestEffortToken"
    }
}
if(-not (Test-Path -LiteralPath (Join-Path $root 'tests\Test-EdgeOfflineRemoval.ps1') -PathType Leaf)){
    throw 'Windows Edge payload removal regression test is missing.'
}
$edgeRemovalTest=Get-Content -LiteralPath (Join-Path $root 'tests\Test-EdgeOfflineRemoval.ps1') -Raw
if(-not $edgeRemovalTest.Contains("SkippedWebView2NotConfirmed") -or
   -not $edgeRemovalTest.Contains("missing-WebView2 best-effort skip passed")){
    throw 'Edge regression test must verify that missing WebView2 is a non-fatal skip.'
}
foreach($junctionTestToken in @('mklink /J','DestinationFollowed -ne $false','$outsideTargetFile')){
foreach($volatilePathTestToken in @('logo.png.DATA','Get-REAItemAttributesOrNull -Path $vanishedPath','$script:reaEdgeSkippedVolatilePaths.Contains($vanishedPath)')){
    if(-not $edgeRemovalTest.Contains($volatilePathTestToken)){
        throw "Edge volatile-path regression test is missing required behavior: $volatilePathTestToken"
    }
}
    if(-not $edgeRemovalTest.Contains($junctionTestToken)){
        throw "Edge reparse-point regression test is missing a required junction-safety assertion: $junctionTestToken"
    }
}
if($optimizer -match '(?i)Remove-Item[^\r\n]*EdgeWebView'){
    throw 'Offline Edge cleanup must never delete the separate WebView2 runtime path.'
}
foreach($edgeReportToken in @(
    'RemovedEdgeBrowserPayloads=@($optimizationResult.RemovedEdgeBrowserPayloads)',
    'EdgeReparsePointsRemoved=@($optimizationResult.EdgeReparsePointsRemoved)',
    'EdgeVolatilePathsSkipped=@($optimizationResult.EdgeVolatilePathsSkipped)',
    'EdgeBrowserPayloadBytesRemoved=[int64]$optimizationResult.EdgeBrowserPayloadBytesRemoved',
    'WebView2RetainedAfterOfflineCleanup=[bool]$optimizationResult.WebView2RetainedAfterOfflineCleanup'
)){
    if(([regex]::Matches($builder,[regex]::Escape($edgeReportToken))).Count -ne 2){
        throw "Build manifest and final report must each include offline Edge audit field: $edgeReportToken"
    }
}
foreach($edgeFinalizerToken in @(
    'RemovedEdgeBrowserPayloads=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeVolatilePathsSkipped=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeBrowserPayloadBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties',
    'WebView2RetainedAfterOfflineCleanup=[bool]$(if($null -ne $manifest.PSObject.Properties'
)){
    if(-not $finalizer.Contains($edgeFinalizerToken)){throw "Finalizer is missing backwards-compatible Edge audit field: $edgeFinalizerToken"}
}
foreach($bestEffortField in @(
    'SkippedProvisionedApps','SkippedCapabilities','SkippedDeviceDrivers','SkippedOneDriveSetup',
    'SkippedOfflineServices','SkippedInventoryOperations','ComponentCleanupSucceeded',
    'ComponentCleanupExitCode','ComponentCleanupWarnings','EdgePostCleanupWarnings',
    'BeforeInventoryStatus','AfterInventoryStatus','ResetBaseApplied','SkippedOptionalFeatures'
)){
    if(([regex]::Matches($builder,(("(?m)^\s*{0}=" -f [regex]::Escape($bestEffortField))))).Count -ne 2){
        throw "Build manifest and final report must both contain best-effort audit field: $bestEffortField"
    }
    if(-not $finalizer.Contains($bestEffortField)){
        throw "ISO finalizer must retain best-effort audit field: $bestEffortField"
    }
}
if(-not $config.DisableModemClass){throw 'The REA profile must block new modem-class device installs.'}
if(-not $builder.Contains("'DisableModemClass'")){throw 'Build configuration validation must require DisableModemClass.'}
if(-not (Test-Path -LiteralPath (Join-Path $root 'tests\Test-OfflineServiceDisable.ps1') -PathType Leaf)){
    throw 'Windows offline SYSTEM hive regression test is missing.'
}
foreach($inventoryRequiredToken in @('Get-AppxProvisionedPackage','Get-WindowsCapability','Get-WindowsOptionalFeature','Get-WindowsPackage','Get-WindowsDriver','EdgeBrowserX86','EdgeWebView2X86','EdgeRelatedInstalledPackages','EdgeRelatedProvisionedApps','Get-REATopLevelPayloadInventory','WinSxSTopFolders','SystemAppsTopFolders','WinSxSInventoryComplete','SystemAppsInventoryComplete','OneDriveClientX86','OneDriveSetupSystem32','OneDriveSetupSysWOW64','DriverStoreFileRepository','TargetPayloads','DirectorySizes')){
    if(-not $componentInventory.Contains($inventoryRequiredToken)){throw "Offline component inventory is missing required audit coverage: $inventoryRequiredToken"}
}
if(-not $optimizer.Contains('Get-REAComponentInventory.ps1') -or -not $optimizer.Contains('ComponentInventoryBefore=$componentInventoryBefore') -or -not $optimizer.Contains('ComponentInventoryAfter=$componentInventoryAfter')){
    throw 'Offline optimizer must capture component inventories both before and after cleanup.'
}
if(-not $builder.Contains('ComponentInventoryBefore=$optimizationResult.ComponentInventoryBefore') -or -not $builder.Contains('ComponentInventoryAfter=$optimizationResult.ComponentInventoryAfter')){
    throw 'Build manifest and report must retain before/after component inventories.'
}
if(-not $config.RemoveOneDrive -or -not $config.RemoveEdgeBrowserBestEffort){
    throw 'The REA profile must remove OneDrive and the Edge browser while retaining WebView2.'
}

if(-not $optimizer.Contains('[switch]$RemoveOneDriveSetup') -or -not $optimizer.Contains('if($RemoveOneDriveSetup -and $measure)')){
    throw 'OneDrive setup removal must be explicitly config-gated.'
}
$oneDriveRemovalHelperPath=Join-Path $scriptsDir 'Remove-REAOfflineBootstrapper.ps1'
if(-not (Test-Path -LiteralPath $oneDriveRemovalHelperPath -PathType Leaf)){
    throw 'Protected offline OneDrive bootstrapper removal helper is missing.'
}
$oneDriveRemovalHelper=Get-Content -LiteralPath $oneDriveRemovalHelperPath -Raw
foreach($oneDriveRemovalToken in @(
    'Windows\System32\OneDriveSetup.exe',
    'Windows\SysWOW64\OneDriveSetup.exe',
    'takeown.exe',
    'icacls.exe',
    '/reset /C',
    "/grant '*S-1-5-32-544:F' /C",
    'ACLRecoveryApplied'
)){
    if(-not $oneDriveRemovalHelper.Contains($oneDriveRemovalToken)){
        throw "Protected OneDrive removal helper is missing a required path guard or ACL recovery operation: $oneDriveRemovalToken"
    }
}
if(-not $optimizer.Contains('Remove-REAOfflineBootstrapper.ps1') -or -not $optimizer.Contains('$oneDriveRemovalResult=& $oneDriveRemovalHelper -MountPath $MountPath -Path $setupPath')){
    throw 'Offline optimizer must invoke the guarded OneDrive bootstrapper helper and verify its result.'
}
if(-not $builder.Contains('$removeOneDriveSetup=[bool]$reaConfig.RemoveOneDrive') -or -not $builder.Contains('-RemoveOneDriveSetup:$removeOneDriveSetup')){
    throw 'Build script must pass the OneDrive cleanup policy to the offline optimizer.'
}
foreach($auditField in @('OneDriveSetupBefore','RemovedOneDriveSetup','OneDriveSetupBytesRemoved','EdgePayloadRemovalStatus','EdgePayloadRemovalReason')){
    $auditFieldCount=[regex]::Matches($builder,("(?m)^\s*{0}=" -f [regex]::Escape($auditField))).Count
    if($auditFieldCount -ne 2){throw "Build manifest and final report must each contain exactly one $auditField field; found $auditFieldCount."}
}

foreach($payloadCleanupToken in @(
    "Windows\System32\OneDriveSetup.exe",
    "Windows\SysWOW64\OneDriveSetup.exe",
    'Get-FileHash -LiteralPath $Path -Algorithm SHA256',
    'RemovedOneDriveSetup',
    'OneDriveSetupBytesRemoved',
    'EdgePayloadRemovalStatus',
    'EdgePayloadRemovalReason'
)){
    if(-not $optimizer.Contains($payloadCleanupToken)){throw "Offline payload cleanup is missing required audit/safety behavior: $payloadCleanupToken"}
}
if($optimizer -match '(?i)Remove-Item[^\r\n]*WinSxS|Remove-Item[^\r\n]*SystemApps|Remove-Item[^\r\n]*EdgeWebView'){
    throw 'Offline payload cleanup must not directly delete WinSxS, SystemApps, or WebView2 payloads.'
}
foreach($reportToken in @(
    'OneDriveSetupBytesRemoved=[int64]$optimizationResult.OneDriveSetupBytesRemoved',
    'EdgePayloadRemovalStatus=[string]$optimizationResult.EdgePayloadRemovalStatus',
    'RemovedOneDriveSetup=@($optimizationResult.RemovedOneDriveSetup)'
)){
    if(-not $builder.Contains($reportToken)){throw "Build manifest/report is missing offline payload cleanup accounting: $reportToken"}
}
foreach($reportToken in @(
    'OneDriveSetupBytesRemoved=[int64]$(if($null -ne $manifest.PSObject.Properties',
    'EdgePayloadRemovalStatus=$(if($null -ne $manifest.PSObject.Properties',
    'RemovedOneDriveSetup=$(if($null -ne $manifest.PSObject.Properties',
    'EdgeReparsePointsRemoved=$(if($null -ne $manifest.PSObject.Properties'
)){
    if(-not $finalizer.Contains($reportToken)){throw "Finalizer is missing backward-compatible payload audit recovery: $reportToken"}
}

if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}

$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Finalize-REA-ISO.ps1','scripts\Optimize-REA-Image.ps1','scripts\Remove-REAOfflineBootstrapper.ps1','scripts\Set-REAOfflineServices.ps1','scripts\Remove-REAEdgeBrowserPayload.ps1','scripts\Get-REAComponentInventory.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
  'scripts\Start-REA-Installer.ps1','scripts\Install-Apps.ps1','scripts\Install-Drivers.ps1','scripts\Start-REA-Installer.cmd','scripts\Test-REA.ps1',
  'tests\Test-OneDriveOfflineRemoval.ps1','tests\Test-ComponentInventory.ps1',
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