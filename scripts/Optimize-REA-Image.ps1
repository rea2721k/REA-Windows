[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [switch]$KeepWinRE,
    [switch]$SkipAppCleanup,
    [switch]$RemoveLanguageCompanionCapabilities,
    [switch]$RemoveEastAsianFontCapabilities,
    [switch]$RemoveWindowsHelloFaceCapability,
    [switch]$RemoveLegacyDeviceDrivers,
    [string]$PrimaryLanguage = '',
    [bool]$ResetBase = $true
)
$ErrorActionPreference='Stop'

foreach($commandName in @('Get-AppxProvisionedPackage','Remove-AppxProvisionedPackage','Get-WindowsCapability','Remove-WindowsCapability','Get-WindowsOptionalFeature','Disable-WindowsOptionalFeature')){
    if(-not (Get-Command $commandName -ErrorAction SilentlyContinue)){
        throw "Required DISM servicing cmdlet is unavailable: $commandName"
    }
}

$removedApps=New-Object System.Collections.Generic.List[string]
$removedCapabilities=New-Object System.Collections.Generic.List[string]
$removedFeatures=New-Object System.Collections.Generic.List[string]
$skippedFeatures=New-Object System.Collections.Generic.List[string]
$removedDeviceDrivers=New-Object System.Collections.Generic.List[string]
$preservedInboxDeviceDrivers=New-Object System.Collections.Generic.List[string]
$skippedBootCriticalDeviceDrivers=New-Object System.Collections.Generic.List[string]
$winreBytesRemoved=[int64]0

Write-Host 'REA MAX LEAN offline image optimization' -ForegroundColor Cyan
Write-Host "Mounted Windows image: $MountPath" -ForegroundColor DarkGray

if(-not $SkipAppCleanup){
    # Keep Store, App Installer/WinGet and all shared application frameworks.
    # Optional consumer utilities are removed from the base image and can be reinstalled from Store.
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
        '^Microsoft\.OneDrive$',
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

# Deduplicate identical payload files among the remaining provisioned AppX packages.
# This is an offline hard-link optimization; it does not remove Store/framework packages.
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


# Inventory the actual installed capabilities instead of assuming that every
# Windows release contains the same fixed set. Basic keyboard input, fonts,
# Store frameworks and core networking capabilities are deliberately retained.
$optionalCapabilityPatterns=@(
    '^App\.Support\.QuickAssist~',
    '^App\.StepsRecorder~',
    '^MathRecognizer~',
    '^XPS\.Viewer~',
    '^WorkFolders-Client~',
    '^OpenSSH\.Client~',
    '^Microsoft\.Windows\.PowerShell\.ISE~',
    '^OneCoreUAP\.OneSync~'
)
if($RemoveLanguageCompanionCapabilities){
    $optionalCapabilityPatterns+= '^Language\.(Handwriting|OCR|Speech|TextToSpeech)~'
}

if($RemoveEastAsianFontCapabilities){
    # Microsoft separates these East Asian font families into language FODs.
    # Latin/Turkish base fonts remain untouched.
    $optionalCapabilityPatterns+= '^Language\.Fonts\.(Jpan|Kore|Hans|Hant)~'
}
if($RemoveWindowsHelloFaceCapability){
    $optionalCapabilityPatterns+= '^Hello\.Face~'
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
        # Remove dependents before their shared language base payload.
        $priority=3
        if($capabilityName -match '^Language\.Speech~'){$priority=0}
        elseif($capabilityName -match '^Language\.(Handwriting|OCR)~'){$priority=1}
        elseif($capabilityName -match '^Language\.TextToSpeech~'){$priority=2}
        $capabilitiesToRemove+= [pscustomobject]@{Name=$capabilityName;Priority=$priority}
    }
}

# Only prune Language.Basic when its locale is explicitly non-primary. Keep the base language package.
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
# Microsoft inbox drivers generally cannot be removed from offline Windows images.
# Never remove inbox or boot-critical packages; keep chipset, display, audio,
# network, USB, storage and all other classes untouched.
if($RemoveLegacyDeviceDrivers){
    if(-not (Get-Command Get-WindowsDriver -ErrorAction SilentlyContinue) -or
       -not (Get-Command Remove-WindowsDriver -ErrorAction SilentlyContinue)){
        throw 'DISM driver inventory/removal cmdlets are required for legacy device-class cleanup.'
    }
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk) Printing core, media
# playback, .NET Framework 3.5, Hyper-V/VBS, Defender and networking are retained.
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

[pscustomobject]@{
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    PreservedInboxDeviceDrivers=@($preservedInboxDeviceDrivers.ToArray())
    SkippedBootCriticalDeviceDrivers=@($skippedBootCriticalDeviceDrivers.ToArray())
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}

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
        if($publishedName -notmatch '(?i)^oem[0-9]+\.inf Printing core, media
# playback, .NET Framework 3.5, Hyper-V/VBS, Defender and networking are retained.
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

[pscustomobject]@{
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}
){
            $skippedBootCriticalDeviceDrivers.Add(("{0} | {1} | {2} | Unrecognized published name" -f $publishedName,$className,$driver.ProviderName))
            continue
        }
        Write-Host ("Removing non-inbox legacy device driver: {0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName) -ForegroundColor Yellow
        Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
        $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
    }
}

# Remove only known optional/legacy Windows features. Printing core, media
# playback, .NET Framework 3.5, Hyper-V/VBS, Defender and networking are retained.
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

[pscustomobject]@{
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}
