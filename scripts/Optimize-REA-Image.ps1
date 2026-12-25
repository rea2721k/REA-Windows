[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [switch]$KeepWinRE,
    [switch]$SkipAppCleanup,
    [switch]$RemoveLanguageCompanionCapabilities,
    [switch]$RemoveEastAsianFontCapabilities,
    [switch]$RemoveWindowsHelloFaceCapability,
    [switch]$RemoveLegacyDeviceDrivers,
    [switch]$RemoveOneDriveSetup,
    [switch]$RemoveEdgeBrowserPayload,
    [switch]$DisableBiometricsService,
    [switch]$DisableWIAService,
    [switch]$DisableInfraredService,
    [switch]$DisableFloppyService,
    [string]$PrimaryLanguage = '',
    [bool]$ResetBase = $true
)
$ErrorActionPreference='Stop'

foreach($commandName in @('Get-AppxProvisionedPackage','Remove-AppxProvisionedPackage','Get-WindowsCapability','Remove-WindowsCapability','Get-WindowsOptionalFeature','Disable-WindowsOptionalFeature')){
    if(-not (Get-Command $commandName -ErrorAction SilentlyContinue)){
        throw "Required DISM servicing cmdlet is unavailable: $commandName"
    }
}
if($RemoveLegacyDeviceDrivers -and
   ((-not (Get-Command Get-WindowsDriver -ErrorAction SilentlyContinue)) -or
    (-not (Get-Command Remove-WindowsDriver -ErrorAction SilentlyContinue)))){
    throw 'DISM driver inventory/removal cmdlets are required for legacy device-class cleanup.'
}

$removedApps=New-Object System.Collections.Generic.List[string]
$removedCapabilities=New-Object System.Collections.Generic.List[string]
$removedFeatures=New-Object System.Collections.Generic.List[string]
$skippedFeatures=New-Object System.Collections.Generic.List[string]
$removedDeviceDrivers=New-Object System.Collections.Generic.List[string]
$preservedInboxDeviceDrivers=New-Object System.Collections.Generic.List[string]
$skippedBootCriticalDeviceDrivers=New-Object System.Collections.Generic.List[string]
$winreBytesRemoved=[int64]0
$inventoryScript=Join-Path $PSScriptRoot 'Get-REAComponentInventory.ps1'
if(-not (Test-Path -LiteralPath $inventoryScript)){throw "REA offline component inventory helper is missing: $inventoryScript"}
Write-Host 'Capturing the pre-cleanup component and payload inventory...' -ForegroundColor Cyan
$componentInventoryBefore=& $inventoryScript -MountPath $MountPath -Phase 'BeforeCleanup'
if(-not $componentInventoryBefore){throw 'Pre-cleanup component inventory did not return a report.'}

Write-Host 'REA MAX LEAN offline image optimization' -ForegroundColor Cyan
Write-Host "Mounted Windows image: $MountPath" -ForegroundColor DarkGray

if(-not $SkipAppCleanup){
    # Keep Store, App Installer/WinGet and all shared application frameworks.
    # Consumer applications are reinstallable from Microsoft Store.
    $consumerPatterns=@(
        '^Clipchamp\.Clipchamp$',
        '^Microsoft\.3DViewer$',
        '^Microsoft\.BingNews$',
        '^Microsoft\.BingWeather$',
        '^Microsoft\.BingTranslator$',
        '^Microsoft\.GetHelp$',
        '^Microsoft\.Getstarted$',
        '^Microsoft\.MicrosoftOfficeHub$',
        '^Microsoft\.OfficePushNotificationUtility$',
        '^Microsoft\.MicrosoftSolitaireCollection$',
        '^Microsoft\.MicrosoftStickyNotes$',
        '^Microsoft\.Office\.OneNote$',
        '^Microsoft\.People$',
        '^Microsoft\.PowerAutomateDesktop$',
        '^Microsoft\.SkypeApp$',
        '^Microsoft\.Todos$',
        '^Microsoft\.WindowsAlarms$',
        '^Microsoft\.WindowsCamera$',
        '^Microsoft\.WindowsFeedbackHub$',
        '^Microsoft\.WindowsMaps$',
        '^Microsoft\.WindowsSoundRecorder$',
        '^Microsoft\.YourPhone$',
        '^Microsoft\.Windows\.CrossDevice$',
        '^Microsoft\.OutlookForWindows$',
        '^Microsoft\.ZuneMusic$',
        '^Microsoft\.ZuneVideo$',
        '^Microsoft\.Xbox(App|GamingOverlay|GameOverlay|\.TCUI|SpeechToTextOverlay|GameCallableUI)$',
        '^Microsoft\.GamingApp$',
        '^Microsoft\.OneDrive(Sync)?$',
        '^MicrosoftCorporationII\.QuickAssist$',
        '^MicrosoftWindows\.Client\.WebExperience$',
        '^Microsoft\.Copilot$',
        '^Microsoft\.MixedReality\.Portal$',
        '^Microsoft\.Print3D$',
        '^Microsoft\.Windows\.DevHome$',
        '^MSTeams$',
        '^MicrosoftTeams$',
        '^Microsoft\.Windows\.Photos$',
        '^Microsoft\.WindowsCalculator$',
        '^Microsoft\.WindowsNotepad$',
        '^Microsoft\.ScreenSketch$',
        '^Microsoft\.Paint$'
    )
    $provisioned=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
    foreach($package in $provisioned){
        $matched=$false
        foreach($pattern in $consumerPatterns){
            if($package.DisplayName -match $pattern){$matched=$true;break}
        }
        if($matched){
            Write-Host "Removing provisioned consumer app: $($package.DisplayName)" -ForegroundColor Yellow
            Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
            $removedApps.Add([string]$package.DisplayName)
        }
    }
}

# OneDriveSetup.exe is a standalone preinstall bootstrapper, not a CBS package.
# Remove only the known machine-level setup executables. Do not touch CloudFiles,
# user-profile content, migration metadata, WinSxS manifests or servicing components.
function Get-REAOneDriveSetupFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if(-not $item){return $null}
    if($item.PSIsContainer){throw "OneDrive setup target unexpectedly resolved to a directory: $Path"}
    $hash=(Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
    [pscustomobject]@{Path=$Path;Bytes=[int64]$item.Length;SHA256=$hash}
}
$oneDriveSetupBefore=New-Object System.Collections.Generic.List[object]
$removedOneDriveSetup=New-Object System.Collections.Generic.List[object]
foreach($relativePath in @('Windows\System32\OneDriveSetup.exe','Windows\SysWOW64\OneDriveSetup.exe')){
    $setupPath=Join-Path $MountPath $relativePath
    $measure=Get-REAOneDriveSetupFile -Path $setupPath
    $oneDriveSetupBefore.Add([pscustomobject]@{
        RelativePath=$relativePath;Exists=[bool]($null -ne $measure)
        Bytes=[int64]$(if($measure){$measure.Bytes}else{0})
        SHA256=$(if($measure){$measure.SHA256}else{$null})
    })
    if($RemoveOneDriveSetup -and $measure){
        Write-Host ("Removing standalone OneDrive setup bootstrapper: {0} ({1:N0} bytes)" -f $relativePath,$measure.Bytes) -ForegroundColor Yellow
        Remove-Item -LiteralPath $setupPath -Force -ErrorAction Stop
        $removedOneDriveSetup.Add([pscustomobject]@{
            RelativePath=$relativePath;Bytes=[int64]$measure.Bytes;SHA256=$measure.SHA256
        })
    }
}
$oneDriveSetupBytesRemoved=[int64]0
if($removedOneDriveSetup.Count -gt 0){
    $oneDriveSetupBytesRemoved=[int64](($removedOneDriveSetup | Measure-Object -Property Bytes -Sum).Sum)
}

# Remove only the versioned Edge browser Application payload. WebView2 is installed
# under a separate EdgeWebView directory and is mandatory for the REA profile.
# EdgeUpdate, EdgeCore, servicing metadata, SystemApps, and WebView2 are not deleted.
$edgeBrowserPayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeBrowser(X86|X64)
$appxOptimizationAttempted=$true
$appxOptimizationSucceeded=$false
$appxOptimizationExitCode=-1
$previousErrorActionPreference=$ErrorActionPreference
$appxOptimizationOutput=@()
try {
    $ErrorActionPreference='Continue'
    $appxOptimizationOutput=@(& dism.exe ("/Image:{0}" -f $MountPath) /Optimize-ProvisionedAppxPackages 2>&1)
    $appxOptimizationExitCode=$LASTEXITCODE
} finally {
    $ErrorActionPreference=$previousErrorActionPreference
}
if($appxOptimizationExitCode -eq 0){
    $appxOptimizationSucceeded=$true
    Write-Host 'DISM provisioned AppX package deduplication completed.' -ForegroundColor Green
} else {
    Write-Warning ("DISM AppX package deduplication was not applied (exit {0}); continuing with the validated image cleanup. {1}" -f $appxOptimizationExitCode,(($appxOptimizationOutput | Select-Object -First 3) -join ' '))
}

# Inventory installed capabilities for the exact source Windows release.
$optionalCapabilityPatterns=@(
    '^App\.Support\.QuickAssist~',
    '^App\.StepsRecorder~',
    '^MathRecognizer~',
    '^XPS\.Viewer~',
    '^WorkFolders-Client~',
    '^OpenSSH\.Client~',
    '^Microsoft\.Windows\.PowerShell\.ISE~',
    '^OneCoreUAP\.OneSync~',
    '^Browser\.InternetExplorer~',
    '^Windows\.WinOcr~',
    '^Windows\.Telnet\.Client~',
    '^Windows\.TFTP\.Client~',
    '^Windows\.SimpleTCP\.Content~',
    '^Windows\.DirectoryServices\.ADAM\.Client\.Content~',
    '^Microsoft\.Wallpapers\.Extended~'
)
if($RemoveLanguageCompanionCapabilities){
    $optionalCapabilityPatterns+= '^Language\.(Handwriting|OCR|Speech|TextToSpeech)~'
}
if($RemoveEastAsianFontCapabilities){
    # Remove only East Asian font FODs; retain Latin and Turkish fonts.
    $optionalCapabilityPatterns+= '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~'
}
if($RemoveWindowsHelloFaceCapability){
    $optionalCapabilityPatterns+= '^Hello\.Face'
}

$installedCapabilities=@(Get-WindowsCapability -Path $MountPath -ErrorAction Stop |
    Where-Object State -eq 'Installed')
$capabilitiesToRemove=@()
foreach($capability in $installedCapabilities){
    $capabilityName=[string]$capability.Name
    $matched=$false
    foreach($pattern in $optionalCapabilityPatterns){
        if($capabilityName -match $pattern){$matched=$true;break}
    }
    if($matched){
        $priority=3
        if($capabilityName -match '^Language\.Speech~'){$priority=0}
        elseif($capabilityName -match '^Language\.(Handwriting|OCR)~'){$priority=1}
        elseif($capabilityName -match '^Language\.TextToSpeech~'){$priority=2}
        $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=$priority}
    }
}

# Remove Language.Basic only when the locale is explicitly non-primary.
if(-not [string]::IsNullOrWhiteSpace($PrimaryLanguage)){
    foreach($capability in $installedCapabilities){
        $capabilityName=[string]$capability.Name
        $basicLanguageMatch=[regex]::Match($capabilityName,'(?i)^Language\.Basic~~~(?<Language>[A-Za-z0-9-]+)~')
        if($basicLanguageMatch.Success -and -not [string]::Equals($basicLanguageMatch.Groups['Language'].Value,$PrimaryLanguage,[StringComparison]::OrdinalIgnoreCase)){
            $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=4}
        }
    }
}
foreach($capabilityToRemove in ($capabilitiesToRemove | Sort-Object Priority,Name)){
    Write-Host ("Removing optional capability (priority {0}): {1}" -f $capabilityToRemove.Priority,$capabilityToRemove.Name) -ForegroundColor Yellow
    Remove-WindowsCapability -Path $MountPath -Name $capabilityToRemove.Name -ErrorAction Stop | Out-Null
    $removedCapabilities.Add([string]$capabilityToRemove.Name)
}

# Remove only explicitly unwanted third-party legacy device-class drivers.
# Inbox and boot-critical drivers are preserved, including all gaming hardware drivers.
if($RemoveLegacyDeviceDrivers){
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
    $imageDrivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)
    foreach($driver in $imageDrivers){
        $className=[string]$driver.ClassName
        if($className -notmatch $legacyDriverClassPattern){continue}
        $publishedName=[string]$driver.Driver
        if([bool]$driver.Inbox){
            $preservedInboxDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if([bool]$driver.BootCritical){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if($publishedName -notmatch '(?i)^oem[0-9]+\.inf$'){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2} | Unrecognized published name" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        Write-Host ("Removing non-inbox legacy device driver: {0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName) -ForegroundColor Yellow
        Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
        $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
    }
}

# Disable only the explicitly excluded legacy device services in the offline SYSTEM hive.
# Keep all service binaries and the core Plug and Play / network / storage stacks intact.
$offlineServicesToDisable=New-Object System.Collections.Generic.List[string]
if($DisableBiometricsService){$offlineServicesToDisable.Add('WbioSrvc')}
if($DisableWIAService){$offlineServicesToDisable.Add('stisvc')}
if($DisableInfraredService){$offlineServicesToDisable.Add('irmon')}
if($DisableFloppyService){$offlineServicesToDisable.Add('flpydisk')}
$offlineServiceChanges=@()
if($offlineServicesToDisable.Count -gt 0){
    $offlineServiceScript=Join-Path $PSScriptRoot 'Set-REAOfflineServices.ps1'
    if(-not (Test-Path -LiteralPath $offlineServiceScript -PathType Leaf)){
        throw "Offline service configuration helper is missing: $offlineServiceScript"
    }
    $offlineSystemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
    if(-not (Test-Path -LiteralPath $offlineSystemHive -PathType Leaf)){
        throw "Offline SYSTEM registry hive is missing: $offlineSystemHive"
    }
    $offlineServiceReport=& $offlineServiceScript -SystemHivePath $offlineSystemHive -ServiceNames $offlineServicesToDisable.ToArray()
    if(-not $offlineServiceReport -or -not $offlineServiceReport.HiveUnloaded){
        throw 'Offline service configuration did not return a verified/unloaded hive result.'
    }
    $offlineServiceChanges=@($offlineServiceReport.Results)
}

# Remove only known optional/legacy features; preserve printing core and media playback.
$optionalFeatures=@(
    'SMB1Protocol',
    'SMB1Protocol-Client',
    'SMB1Protocol-Server',
    'TelnetClient',
    'TFTP',
    'WorkFolders-Client',
    'MicrosoftWindowsPowerShellV2Root',
    'MicrosoftWindowsPowerShellV2',
    'Xps-Foundation-Xps-Viewer',
    'StepsRecorder',
    'Internet-Explorer-Optional-amd64',
    'Printing-XPSServices-Features'
)
foreach($featureName in $optionalFeatures){
    $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction SilentlyContinue
    if($feature -and $feature.State -eq 'Enabled'){
        Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
        try{
            Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
            $removedFeatures.Add($featureName)
        }catch{
            $skippedFeatures.Add(("{0}: {1}" -f $featureName,$_.Exception.Message))
            throw "Failed to remove optional Windows feature '$featureName': $($_.Exception.Message)"
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        $winreBytesRemoved=[int64](Get-Item -LiteralPath $winre).Length
        Remove-Item -LiteralPath $winre -Force
        Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytesRemoved) -ForegroundColor Yellow
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
if($ResetBase){
    Write-Warning 'ResetBase is enabled by default. Existing superseded update packages cannot be uninstalled afterwards; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
}else{
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
}
if($LASTEXITCODE -ne 0){
    throw "DISM component cleanup failed with exit code $LASTEXITCODE."
}

Write-Host 'Capturing the post-cleanup component and payload inventory...' -ForegroundColor Cyan
$componentInventoryAfter=& $inventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
if(-not $componentInventoryAfter){throw 'Post-cleanup component inventory did not return a report.'}

[pscustomobject]@{
    ComponentInventoryBefore=$componentInventoryBefore
    ComponentInventoryAfter=$componentInventoryAfter
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    PreservedInboxDeviceDrivers=@($preservedInboxDeviceDrivers.ToArray())
    SkippedBootCriticalDeviceDrivers=@($skippedBootCriticalDeviceDrivers.ToArray())
    OfflineServiceChanges=@($offlineServiceChanges)
    OneDriveSetupBefore=@($oneDriveSetupBefore.ToArray())
    RemovedOneDriveSetup=@($removedOneDriveSetup.ToArray())
    OneDriveSetupBytesRemoved=[int64]$oneDriveSetupBytesRemoved
    EdgeBrowserPayloadBefore=@($edgeBrowserPayloadsBefore | ForEach-Object {
        [pscustomobject]@{RelativePath=[string]$_.Path;Exists=[bool]$_.Exists;FileCount=[int64]$_.FileCount;Bytes=[int64]$_.Bytes}
    })
    RemovedEdgeBrowserPayloads=@($removedEdgeBrowserPayloads.ToArray())
    EdgeBrowserPayloadBytesRemoved=[int64]$edgeBrowserPayloadBytesRemoved
    EdgePayloadRemovalStatus=[string]$edgePayloadRemovalStatus
    EdgePayloadRemovalReason=[string]$edgePayloadRemovalReason
    WebView2RetainedAfterOfflineCleanup=[bool]$webView2RetainedAfterOfflineCleanup
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}

})
$edgeWebView2PayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeWebView2(X86|X64)
$appxOptimizationAttempted=$true
$appxOptimizationSucceeded=$false
$appxOptimizationExitCode=-1
$previousErrorActionPreference=$ErrorActionPreference
$appxOptimizationOutput=@()
try {
    $ErrorActionPreference='Continue'
    $appxOptimizationOutput=@(& dism.exe ("/Image:{0}" -f $MountPath) /Optimize-ProvisionedAppxPackages 2>&1)
    $appxOptimizationExitCode=$LASTEXITCODE
} finally {
    $ErrorActionPreference=$previousErrorActionPreference
}
if($appxOptimizationExitCode -eq 0){
    $appxOptimizationSucceeded=$true
    Write-Host 'DISM provisioned AppX package deduplication completed.' -ForegroundColor Green
} else {
    Write-Warning ("DISM AppX package deduplication was not applied (exit {0}); continuing with the validated image cleanup. {1}" -f $appxOptimizationExitCode,(($appxOptimizationOutput | Select-Object -First 3) -join ' '))
}

# Inventory installed capabilities for the exact source Windows release.
$optionalCapabilityPatterns=@(
    '^App\.Support\.QuickAssist~',
    '^App\.StepsRecorder~',
    '^MathRecognizer~',
    '^XPS\.Viewer~',
    '^WorkFolders-Client~',
    '^OpenSSH\.Client~',
    '^Microsoft\.Windows\.PowerShell\.ISE~',
    '^OneCoreUAP\.OneSync~',
    '^Browser\.InternetExplorer~',
    '^Windows\.WinOcr~',
    '^Windows\.Telnet\.Client~',
    '^Windows\.TFTP\.Client~',
    '^Windows\.SimpleTCP\.Content~',
    '^Windows\.DirectoryServices\.ADAM\.Client\.Content~',
    '^Microsoft\.Wallpapers\.Extended~'
)
if($RemoveLanguageCompanionCapabilities){
    $optionalCapabilityPatterns+= '^Language\.(Handwriting|OCR|Speech|TextToSpeech)~'
}
if($RemoveEastAsianFontCapabilities){
    # Remove only East Asian font FODs; retain Latin and Turkish fonts.
    $optionalCapabilityPatterns+= '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~'
}
if($RemoveWindowsHelloFaceCapability){
    $optionalCapabilityPatterns+= '^Hello\.Face'
}

$installedCapabilities=@(Get-WindowsCapability -Path $MountPath -ErrorAction Stop |
    Where-Object State -eq 'Installed')
$capabilitiesToRemove=@()
foreach($capability in $installedCapabilities){
    $capabilityName=[string]$capability.Name
    $matched=$false
    foreach($pattern in $optionalCapabilityPatterns){
        if($capabilityName -match $pattern){$matched=$true;break}
    }
    if($matched){
        $priority=3
        if($capabilityName -match '^Language\.Speech~'){$priority=0}
        elseif($capabilityName -match '^Language\.(Handwriting|OCR)~'){$priority=1}
        elseif($capabilityName -match '^Language\.TextToSpeech~'){$priority=2}
        $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=$priority}
    }
}

# Remove Language.Basic only when the locale is explicitly non-primary.
if(-not [string]::IsNullOrWhiteSpace($PrimaryLanguage)){
    foreach($capability in $installedCapabilities){
        $capabilityName=[string]$capability.Name
        $basicLanguageMatch=[regex]::Match($capabilityName,'(?i)^Language\.Basic~~~(?<Language>[A-Za-z0-9-]+)~')
        if($basicLanguageMatch.Success -and -not [string]::Equals($basicLanguageMatch.Groups['Language'].Value,$PrimaryLanguage,[StringComparison]::OrdinalIgnoreCase)){
            $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=4}
        }
    }
}
foreach($capabilityToRemove in ($capabilitiesToRemove | Sort-Object Priority,Name)){
    Write-Host ("Removing optional capability (priority {0}): {1}" -f $capabilityToRemove.Priority,$capabilityToRemove.Name) -ForegroundColor Yellow
    Remove-WindowsCapability -Path $MountPath -Name $capabilityToRemove.Name -ErrorAction Stop | Out-Null
    $removedCapabilities.Add([string]$capabilityToRemove.Name)
}

# Remove only explicitly unwanted third-party legacy device-class drivers.
# Inbox and boot-critical drivers are preserved, including all gaming hardware drivers.
if($RemoveLegacyDeviceDrivers){
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
    $imageDrivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)
    foreach($driver in $imageDrivers){
        $className=[string]$driver.ClassName
        if($className -notmatch $legacyDriverClassPattern){continue}
        $publishedName=[string]$driver.Driver
        if([bool]$driver.Inbox){
            $preservedInboxDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if([bool]$driver.BootCritical){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if($publishedName -notmatch '(?i)^oem[0-9]+\.inf$'){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2} | Unrecognized published name" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        Write-Host ("Removing non-inbox legacy device driver: {0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName) -ForegroundColor Yellow
        Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
        $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
    }
}

# Disable only the explicitly excluded legacy device services in the offline SYSTEM hive.
# Keep all service binaries and the core Plug and Play / network / storage stacks intact.
$offlineServicesToDisable=New-Object System.Collections.Generic.List[string]
if($DisableBiometricsService){$offlineServicesToDisable.Add('WbioSrvc')}
if($DisableWIAService){$offlineServicesToDisable.Add('stisvc')}
if($DisableInfraredService){$offlineServicesToDisable.Add('irmon')}
if($DisableFloppyService){$offlineServicesToDisable.Add('flpydisk')}
$offlineServiceChanges=@()
if($offlineServicesToDisable.Count -gt 0){
    $offlineServiceScript=Join-Path $PSScriptRoot 'Set-REAOfflineServices.ps1'
    if(-not (Test-Path -LiteralPath $offlineServiceScript -PathType Leaf)){
        throw "Offline service configuration helper is missing: $offlineServiceScript"
    }
    $offlineSystemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
    if(-not (Test-Path -LiteralPath $offlineSystemHive -PathType Leaf)){
        throw "Offline SYSTEM registry hive is missing: $offlineSystemHive"
    }
    $offlineServiceReport=& $offlineServiceScript -SystemHivePath $offlineSystemHive -ServiceNames $offlineServicesToDisable.ToArray()
    if(-not $offlineServiceReport -or -not $offlineServiceReport.HiveUnloaded){
        throw 'Offline service configuration did not return a verified/unloaded hive result.'
    }
    $offlineServiceChanges=@($offlineServiceReport.Results)
}

# Remove only known optional/legacy features; preserve printing core and media playback.
$optionalFeatures=@(
    'SMB1Protocol',
    'SMB1Protocol-Client',
    'SMB1Protocol-Server',
    'TelnetClient',
    'TFTP',
    'WorkFolders-Client',
    'MicrosoftWindowsPowerShellV2Root',
    'MicrosoftWindowsPowerShellV2',
    'Xps-Foundation-Xps-Viewer',
    'StepsRecorder',
    'Internet-Explorer-Optional-amd64',
    'Printing-XPSServices-Features'
)
foreach($featureName in $optionalFeatures){
    $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction SilentlyContinue
    if($feature -and $feature.State -eq 'Enabled'){
        Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
        try{
            Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
            $removedFeatures.Add($featureName)
        }catch{
            $skippedFeatures.Add(("{0}: {1}" -f $featureName,$_.Exception.Message))
            throw "Failed to remove optional Windows feature '$featureName': $($_.Exception.Message)"
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        $winreBytesRemoved=[int64](Get-Item -LiteralPath $winre).Length
        Remove-Item -LiteralPath $winre -Force
        Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytesRemoved) -ForegroundColor Yellow
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
if($ResetBase){
    Write-Warning 'ResetBase is enabled by default. Existing superseded update packages cannot be uninstalled afterwards; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
}else{
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
}
if($LASTEXITCODE -ne 0){
    throw "DISM component cleanup failed with exit code $LASTEXITCODE."
}

Write-Host 'Capturing the post-cleanup component and payload inventory...' -ForegroundColor Cyan
$componentInventoryAfter=& $inventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
if(-not $componentInventoryAfter){throw 'Post-cleanup component inventory did not return a report.'}

[pscustomobject]@{
    ComponentInventoryBefore=$componentInventoryBefore
    ComponentInventoryAfter=$componentInventoryAfter
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    PreservedInboxDeviceDrivers=@($preservedInboxDeviceDrivers.ToArray())
    SkippedBootCriticalDeviceDrivers=@($skippedBootCriticalDeviceDrivers.ToArray())
    OfflineServiceChanges=@($offlineServiceChanges)
    OneDriveSetupBefore=@($oneDriveSetupBefore.ToArray())
    RemovedOneDriveSetup=@($removedOneDriveSetup.ToArray())
    OneDriveSetupBytesRemoved=[int64]$oneDriveSetupBytesRemoved
    EdgePayloadRemovalStatus='DeferredToSpecialize'
    EdgePayloadRemovalReason='Edge browser remains owned by its installer; no validated offline DISM package identity is available. WebView2 is retained.'
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}
 -and [bool]$_.Exists
})
$removedEdgeBrowserPayloads=New-Object System.Collections.Generic.List[object]
$edgeBrowserPayloadBytesRemoved=[int64]0
$webView2RetainedAfterOfflineCleanup=$false
$edgePayloadRemovalStatus='NotRequested'
$edgePayloadRemovalReason='Offline Edge browser cleanup was not enabled.'
if($RemoveEdgeBrowserPayload){
    if($edgeWebView2PayloadsBefore.Count -eq 0){
        throw 'Refusing to remove Edge browser offline: no separate WebView2 runtime payload was found in the pre-cleanup image.'
    }
    $edgePayloadRemovalStatus='NotPresent'
    $edgePayloadRemovalReason='No standalone Edge browser Application payload was present in the offline image.'
    foreach($relativePath in @(
        'Program Files (x86)\Microsoft\Edge\Application',
        'Program Files\Microsoft\Edge\Application'
    )){
        $measure=@($edgeBrowserPayloadsBefore | Where-Object { [string]$_.Path -eq $relativePath } | Select-Object -First 1)
        if(-not $measure -or -not [bool]$measure[0].Exists){continue}
        $edgeBrowserPath=Join-Path $MountPath $relativePath
        $edgeItem=Get-Item -LiteralPath $edgeBrowserPath -Force -ErrorAction Stop
        if(($edgeItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            throw "Refusing to remove a reparse-point Edge browser payload: $relativePath"
        }
        $actualFullPath=[IO.Path]::GetFullPath($edgeBrowserPath).TrimEnd([char]92)
        $expectedFullPath=[IO.Path]::GetFullPath((Join-Path $MountPath $relativePath)).TrimEnd([char]92)
        if(-not [string]::Equals($actualFullPath,$expectedFullPath,[StringComparison]::OrdinalIgnoreCase)){
            throw "Edge browser path guard failed for target: $relativePath"
        }
        }
        Write-Host ("Removing isolated Edge browser payload: {0} ({1:N0} logical bytes across {2:N0} files)" -f $relativePath,[int64]$measure[0].Bytes,[int64]$measure[0].FileCount) -ForegroundColor Yellow
        Remove-Item -LiteralPath $edgeBrowserPath -Recurse -Force -ErrorAction Stop
        if(Test-Path -LiteralPath $edgeBrowserPath){
            throw "Edge browser payload removal could not be verified: $relativePath"
        }
        $edgeBrowserPayloadBytesRemoved=[int64]($edgeBrowserPayloadBytesRemoved+[int64]$measure[0].Bytes)
        $removedEdgeBrowserPayloads.Add([pscustomobject]@{
            RelativePath=$relativePath
            FileCount=[int64]$measure[0].FileCount
            Bytes=[int64]$measure[0].Bytes
        })
        $edgePayloadRemovalStatus='RemovedOffline'
        $edgePayloadRemovalReason='Only the standalone Edge Application directory was removed; EdgeUpdate, EdgeCore and separate WebView2 payload directories were not targeted.'
    }
    foreach($webViewPayload in $edgeWebView2PayloadsBefore){
        $webViewPath=Join-Path $MountPath ([string]$webViewPayload.Path)
        if(-not (Test-Path -LiteralPath $webViewPath -PathType Container)){
            throw "WebView2 preservation check failed after offline Edge cleanup: $($webViewPayload.Path)"
        }
    }
    $webView2RetainedAfterOfflineCleanup=$true
}

# Deduplicate identical payload files among retained provisioned AppX packages.
$appxOptimizationAttempted=$true
$appxOptimizationSucceeded=$false
$appxOptimizationExitCode=-1
$previousErrorActionPreference=$ErrorActionPreference
$appxOptimizationOutput=@()
try {
    $ErrorActionPreference='Continue'
    $appxOptimizationOutput=@(& dism.exe ("/Image:{0}" -f $MountPath) /Optimize-ProvisionedAppxPackages 2>&1)
    $appxOptimizationExitCode=$LASTEXITCODE
} finally {
    $ErrorActionPreference=$previousErrorActionPreference
}
if($appxOptimizationExitCode -eq 0){
    $appxOptimizationSucceeded=$true
    Write-Host 'DISM provisioned AppX package deduplication completed.' -ForegroundColor Green
} else {
    Write-Warning ("DISM AppX package deduplication was not applied (exit {0}); continuing with the validated image cleanup. {1}" -f $appxOptimizationExitCode,(($appxOptimizationOutput | Select-Object -First 3) -join ' '))
}

# Inventory installed capabilities for the exact source Windows release.
$optionalCapabilityPatterns=@(
    '^App\.Support\.QuickAssist~',
    '^App\.StepsRecorder~',
    '^MathRecognizer~',
    '^XPS\.Viewer~',
    '^WorkFolders-Client~',
    '^OpenSSH\.Client~',
    '^Microsoft\.Windows\.PowerShell\.ISE~',
    '^OneCoreUAP\.OneSync~',
    '^Browser\.InternetExplorer~',
    '^Windows\.WinOcr~',
    '^Windows\.Telnet\.Client~',
    '^Windows\.TFTP\.Client~',
    '^Windows\.SimpleTCP\.Content~',
    '^Windows\.DirectoryServices\.ADAM\.Client\.Content~',
    '^Microsoft\.Wallpapers\.Extended~'
)
if($RemoveLanguageCompanionCapabilities){
    $optionalCapabilityPatterns+= '^Language\.(Handwriting|OCR|Speech|TextToSpeech)~'
}
if($RemoveEastAsianFontCapabilities){
    # Remove only East Asian font FODs; retain Latin and Turkish fonts.
    $optionalCapabilityPatterns+= '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~'
}
if($RemoveWindowsHelloFaceCapability){
    $optionalCapabilityPatterns+= '^Hello\.Face'
}

$installedCapabilities=@(Get-WindowsCapability -Path $MountPath -ErrorAction Stop |
    Where-Object State -eq 'Installed')
$capabilitiesToRemove=@()
foreach($capability in $installedCapabilities){
    $capabilityName=[string]$capability.Name
    $matched=$false
    foreach($pattern in $optionalCapabilityPatterns){
        if($capabilityName -match $pattern){$matched=$true;break}
    }
    if($matched){
        $priority=3
        if($capabilityName -match '^Language\.Speech~'){$priority=0}
        elseif($capabilityName -match '^Language\.(Handwriting|OCR)~'){$priority=1}
        elseif($capabilityName -match '^Language\.TextToSpeech~'){$priority=2}
        $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=$priority}
    }
}

# Remove Language.Basic only when the locale is explicitly non-primary.
if(-not [string]::IsNullOrWhiteSpace($PrimaryLanguage)){
    foreach($capability in $installedCapabilities){
        $capabilityName=[string]$capability.Name
        $basicLanguageMatch=[regex]::Match($capabilityName,'(?i)^Language\.Basic~~~(?<Language>[A-Za-z0-9-]+)~')
        if($basicLanguageMatch.Success -and -not [string]::Equals($basicLanguageMatch.Groups['Language'].Value,$PrimaryLanguage,[StringComparison]::OrdinalIgnoreCase)){
            $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=4}
        }
    }
}
foreach($capabilityToRemove in ($capabilitiesToRemove | Sort-Object Priority,Name)){
    Write-Host ("Removing optional capability (priority {0}): {1}" -f $capabilityToRemove.Priority,$capabilityToRemove.Name) -ForegroundColor Yellow
    Remove-WindowsCapability -Path $MountPath -Name $capabilityToRemove.Name -ErrorAction Stop | Out-Null
    $removedCapabilities.Add([string]$capabilityToRemove.Name)
}

# Remove only explicitly unwanted third-party legacy device-class drivers.
# Inbox and boot-critical drivers are preserved, including all gaming hardware drivers.
if($RemoveLegacyDeviceDrivers){
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
    $imageDrivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)
    foreach($driver in $imageDrivers){
        $className=[string]$driver.ClassName
        if($className -notmatch $legacyDriverClassPattern){continue}
        $publishedName=[string]$driver.Driver
        if([bool]$driver.Inbox){
            $preservedInboxDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if([bool]$driver.BootCritical){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        if($publishedName -notmatch '(?i)^oem[0-9]+\.inf$'){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2} | Unrecognized published name" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        Write-Host ("Removing non-inbox legacy device driver: {0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName) -ForegroundColor Yellow
        Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
        $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
    }
}

# Disable only the explicitly excluded legacy device services in the offline SYSTEM hive.
# Keep all service binaries and the core Plug and Play / network / storage stacks intact.
$offlineServicesToDisable=New-Object System.Collections.Generic.List[string]
if($DisableBiometricsService){$offlineServicesToDisable.Add('WbioSrvc')}
if($DisableWIAService){$offlineServicesToDisable.Add('stisvc')}
if($DisableInfraredService){$offlineServicesToDisable.Add('irmon')}
if($DisableFloppyService){$offlineServicesToDisable.Add('flpydisk')}
$offlineServiceChanges=@()
if($offlineServicesToDisable.Count -gt 0){
    $offlineServiceScript=Join-Path $PSScriptRoot 'Set-REAOfflineServices.ps1'
    if(-not (Test-Path -LiteralPath $offlineServiceScript -PathType Leaf)){
        throw "Offline service configuration helper is missing: $offlineServiceScript"
    }
    $offlineSystemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
    if(-not (Test-Path -LiteralPath $offlineSystemHive -PathType Leaf)){
        throw "Offline SYSTEM registry hive is missing: $offlineSystemHive"
    }
    $offlineServiceReport=& $offlineServiceScript -SystemHivePath $offlineSystemHive -ServiceNames $offlineServicesToDisable.ToArray()
    if(-not $offlineServiceReport -or -not $offlineServiceReport.HiveUnloaded){
        throw 'Offline service configuration did not return a verified/unloaded hive result.'
    }
    $offlineServiceChanges=@($offlineServiceReport.Results)
}

# Remove only known optional/legacy features; preserve printing core and media playback.
$optionalFeatures=@(
    'SMB1Protocol',
    'SMB1Protocol-Client',
    'SMB1Protocol-Server',
    'TelnetClient',
    'TFTP',
    'WorkFolders-Client',
    'MicrosoftWindowsPowerShellV2Root',
    'MicrosoftWindowsPowerShellV2',
    'Xps-Foundation-Xps-Viewer',
    'StepsRecorder',
    'Internet-Explorer-Optional-amd64',
    'Printing-XPSServices-Features'
)
foreach($featureName in $optionalFeatures){
    $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction SilentlyContinue
    if($feature -and $feature.State -eq 'Enabled'){
        Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
        try{
            Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
            $removedFeatures.Add($featureName)
        }catch{
            $skippedFeatures.Add(("{0}: {1}" -f $featureName,$_.Exception.Message))
            throw "Failed to remove optional Windows feature '$featureName': $($_.Exception.Message)"
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        $winreBytesRemoved=[int64](Get-Item -LiteralPath $winre).Length
        Remove-Item -LiteralPath $winre -Force
        Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytesRemoved) -ForegroundColor Yellow
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
if($ResetBase){
    Write-Warning 'ResetBase is enabled by default. Existing superseded update packages cannot be uninstalled afterwards; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
}else{
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
}
if($LASTEXITCODE -ne 0){
    throw "DISM component cleanup failed with exit code $LASTEXITCODE."
}

Write-Host 'Capturing the post-cleanup component and payload inventory...' -ForegroundColor Cyan
$componentInventoryAfter=& $inventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
if(-not $componentInventoryAfter){throw 'Post-cleanup component inventory did not return a report.'}

[pscustomobject]@{
    ComponentInventoryBefore=$componentInventoryBefore
    ComponentInventoryAfter=$componentInventoryAfter
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    PreservedInboxDeviceDrivers=@($preservedInboxDeviceDrivers.ToArray())
    SkippedBootCriticalDeviceDrivers=@($skippedBootCriticalDeviceDrivers.ToArray())
    OfflineServiceChanges=@($offlineServiceChanges)
    OneDriveSetupBefore=@($oneDriveSetupBefore.ToArray())
    RemovedOneDriveSetup=@($removedOneDriveSetup.ToArray())
    OneDriveSetupBytesRemoved=[int64]$oneDriveSetupBytesRemoved
    EdgePayloadRemovalStatus='DeferredToSpecialize'
    EdgePayloadRemovalReason='Edge browser remains owned by its installer; no validated offline DISM package identity is available. WebView2 is retained.'
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}
