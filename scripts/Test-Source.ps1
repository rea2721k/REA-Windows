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
if([double]$config.TargetISOSizeGB -ne 1.17){throw 'REA MAX LEAN target ISO size must remain 1.17 GB.'}
$wizard=Get-Content (Join-Path $scriptsDir 'Start-Build-REA.ps1') -Raw
if($wizard -notmatch '\$cvPath\s*=\s*''HKLM:\\SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion''' -or -not $wizard.Contains('EditionID')){throw 'Build wizard must detect Windows edition from the registry before using DISM.'}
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
)){
  if(-not $optimizer.Contains($optionalCapabilityPattern)){throw "Optional capability cleanup pattern is missing: $optionalCapabilityPattern"}
}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
,'^Microsoft\.WindowsCalculatorif(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
,'^Microsoft\.WindowsNotepadif(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
,'^Microsoft\.ScreenSketchif(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
,'^Microsoft\.Paintif(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
)){
  if(-not $optimizer.Contains($utilityPattern)){throw "Optional consumer utility cleanup pattern is missing: $utilityPattern"}
}
foreach($optionalCapabilityPattern in @('^Microsoft\.Windows\.PowerShell\.ISE~','^OneCoreUAP\.OneSync~')){
  if(-not $optimizer.Contains($optionalCapabilityPattern)){throw "Optional capability cleanup pattern is missing: $optionalCapabilityPattern"}
}
if(-not $optimizer.Contains('$winreBytesRemoved=[int64]0') -or -not $optimizer.Contains('WinREBytesRemoved=[int64]$winreBytesRemoved')){throw 'Image optimizer must report measured WinRE bytes removed.'}
foreach($requiredToken in @('Remove-AppxProvisionedPackage','Remove-WindowsCapability','Disable-WindowsOptionalFeature','/StartComponentCleanup','/ResetBase')){
  if(-not $optimizer.Contains($requiredToken)){throw "Offline image optimizer is missing required operation: $requiredToken"}
}
if(-not $config.ResetBaseDefault){throw 'MAX LEAN must enable ResetBase by default.'}
if(-not $optimizer.Contains('Language\.(Handwriting|OCR|Speech|TextToSpeech)')){throw 'Offline optimizer must inventory optional language companion capabilities.'}
if(-not $config.RemoveLanguageCompanionCapabilities){throw 'Optional language capability cleanup must be explicitly configured.'}
$builder=Get-Content (Join-Path $scriptsDir 'Build-REA.ps1') -Raw
if(-not $builder.Contains('$targetISOSizeGB=[double]$reaConfig.TargetISOSizeGB') -or -not $builder.Contains('TargetISOSizeGapBytes') -or -not $builder.Contains('TargetISOSizeReached')){throw 'Build report must measure the configured ISO target and size gap.'}
if(-not $builder.Contains('$netFx3Candidates=') -or -not $builder.Contains('$netFx3OtherFiles=') -or -not $builder.Contains('$netFx3OtherFilesPreserved')){throw 'Builder must remove only recognized NetFx3 CABs and retain unrelated SxS files.'}
if(-not $builder.Contains('$remainingSxsFiles.Count -eq 0') -or -not $builder.Contains('SourcesSxsRemainingBytes')){throw 'Builder must preserve non-NetFx3 SxS payloads and report their remaining size.'}
if(-not $builder.Contains('WinREBytesRemoved=[int64]$optimizationResult.WinREBytesRemoved')){throw 'Build report must include actual WinRE bytes reclaimed.'}
if(-not $builder.Contains('Select-Object -First 100')){throw 'Build report must inventory the largest 100 setup payload files.'}
if(-not $builder.Contains("'-o','-oi'" ) -or -not $builder.Contains('ISOContainerDeltaBytes')){throw 'ISO creation must use duplicate-aware oscdimg optimization and report its container delta.'}
if(([regex]::Matches($builder,'(?m)^\s*\$optimizationResult\s*=\s*&\s*\$optimizerScript\b')).Count -ne 1){throw 'Builder must call the offline image optimizer exactly once.'}
if(([regex]::Matches($builder,'(?m)^\s*\$bootOptimization\s*=\s*@\(&\s*\$bootOptimizer\b')).Count -ne 1){throw 'Builder must call the boot.wim optimizer exactly once.'}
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
if($ParseOnly){Write-Host 'Parse-only requested; configuration checks passed.';return}
$requiredPaths=@(
  'scripts\Build-REA.ps1','scripts\Optimize-REA-Image.ps1','scripts\Optimize-REA-BootImage.ps1','scripts\Get-REAImageMetadata.ps1','scripts\Install-REA-26H2Enablement.ps1','scripts\Start-Build-REA.ps1','scripts\Start-Build-REA.cmd','scripts\Install-REA-BuildHost.ps1','scripts\Setup-REA-BuildHost.cmd','scripts\Prepare-REA-SourceMedia.ps1','scripts\Prepare-BuildHost.ps1',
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
