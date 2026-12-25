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
$legacyDriverCleanupSupported=(
    (Get-Command Get-WindowsDriver -ErrorAction SilentlyContinue) -and
    (Get-Command Remove-WindowsDriver -ErrorAction SilentlyContinue)
)
$removedApps=New-Object System.Collections.Generic.List[string]
$skippedApps=New-Object System.Collections.Generic.List[string]
$removedCapabilities=New-Object System.Collections.Generic.List[string]
$skippedCapabilities=New-Object System.Collections.Generic.List[string]
$removedFeatures=New-Object System.Collections.Generic.List[string]
$skippedFeatures=New-Object System.Collections.Generic.List[string]
$removedDeviceDrivers=New-Object System.Collections.Generic.List[string]
$skippedDeviceDrivers=New-Object System.Collections.Generic.List[string]
$preservedInboxDeviceDrivers=New-Object System.Collections.Generic.List[string]
$skippedBootCriticalDeviceDrivers=New-Object System.Collections.Generic.List[string]
$skippedOneDriveSetup=New-Object System.Collections.Generic.List[string]
$skippedOfflineServices=New-Object System.Collections.Generic.List[string]
$skippedInventoryOperations=New-Object System.Collections.Generic.List[string]
$componentCleanupWarnings=New-Object System.Collections.Generic.List[string]
$edgePostCleanupWarnings=New-Object System.Collections.Generic.List[string]
if($RemoveLegacyDeviceDrivers -and -not $legacyDriverCleanupSupported){
    $skippedInventoryOperations.Add('Legacy driver cleanup: DISM driver inventory/removal cmdlets are unavailable.')
    Write-Warning 'DISM driver cmdlets are unavailable; skipping optional legacy driver cleanup and continuing.'
}

$winreBytesRemoved=[int64]0
$inventoryScript=Join-Path $PSScriptRoot 'Get-REAComponentInventory.ps1'
if(-not (Test-Path -LiteralPath $inventoryScript)){throw "REA offline component inventory helper is missing: $inventoryScript"}
Write-Host 'Capturing the pre-cleanup component and payload inventory...' -ForegroundColor Cyan
try {
    $componentInventoryBefore=& $inventoryScript -MountPath $MountPath -Phase 'BeforeCleanup'
    if(-not $componentInventoryBefore){throw 'Inventory helper returned no object.'}
    $preInventoryStatus='Complete'
} catch {
    $preInventoryStatus='Unavailable'
    $skippedInventoryOperations.Add(("BeforeCleanup inventory: {0}" -f $_.Exception.Message))
    Write-Warning ("Pre-cleanup inventory unavailable; optional payload cleanup will use its own path guards. {0}" -f $_.Exception.Message)
    $componentInventoryBefore=[pscustomobject]@{
        Phase='BeforeCleanup'
        Status='Unavailable'
        Error=$_.Exception.Message
        TargetPayloads=@()
        Summary=[pscustomobject]@{}
    }
}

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
        '^Microsoft\.WindowsFeedbackHub$',
        '^Microsoft\.WindowsMaps$',
        '^Microsoft\.YourPhone$',
        '^Microsoft\.Windows\.CrossDevice$',
        '^Microsoft\.OutlookForWindows$',
        '^Microsoft\.ZuneMusic$',
        '^Microsoft\.ZuneVideo$',
        '^Microsoft\.OneDrive(Sync)?$',
        '^MicrosoftCorporationII\.QuickAssist$',
        '^MicrosoftWindows\.Client\.WebExperience$',
        '^Microsoft\.Copilot$',
        '^Microsoft\.MixedReality\.Portal$',
        '^Microsoft\.Print3D$',
        '^Microsoft\.Windows\.DevHome$',
        '^MSTeams$',
        '^MicrosoftTeams$'
    )
    try {
        $provisioned=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
    } catch {
        $provisioned=@()
        $skippedInventoryOperations.Add(("Provisioned Appx inventory: {0}" -f $_.Exception.Message))
        Write-Warning ("Provisioned Appx inventory failed; continuing without this optional cleanup stage. {0}" -f $_.Exception.Message)
    }
    foreach($package in $provisioned){
        $matched=$false
        foreach($pattern in $consumerPatterns){
            if($package.DisplayName -match $pattern){$matched=$true;break}
        }
        if($matched){
            Write-Host "Removing provisioned consumer app: $($package.DisplayName)" -ForegroundColor Yellow
            try {
                Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
                $removedApps.Add([string]$package.DisplayName)
            } catch {
                $skippedApps.Add(("{0}: {1}" -f $package.DisplayName,$_.Exception.Message))
                Write-Warning ("Could not remove optional provisioned app {0}; continuing. {1}" -f $package.DisplayName,$_.Exception.Message)
            }
        }
    }
}

# OneDriveSetup.exe is a standalone preinstall bootstrapper, not a CBS package.
# Remove only the known machine-level setup executables. Do not touch CloudFiles,
# user-profile content, migration metadata, WinSxS manifests or servicing components.
function Get-REAOneDriveSetupFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){return $null}
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if($item.PSIsContainer){throw "OneDrive setup target unexpectedly resolved to a directory: $Path"}
    $hash=(Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
    [pscustomobject]@{Path=$Path;Bytes=[int64]$item.Length;SHA256=$hash}
}
$oneDriveSetupBefore=New-Object System.Collections.Generic.List[object]
$removedOneDriveSetup=New-Object System.Collections.Generic.List[object]
foreach($relativePath in @('Windows\System32\OneDriveSetup.exe','Windows\SysWOW64\OneDriveSetup.exe')){
    $setupPath=Join-Path $MountPath $relativePath
    $measure=$null
    try {
        $measure=Get-REAOneDriveSetupFile -Path $setupPath
    } catch {
        $skippedOneDriveSetup.Add(("{0}: inventory failed: {1}" -f $relativePath,$_.Exception.Message))
        Write-Warning ("Could not inventory OneDrive setup payload {0}; continuing. {1}" -f $relativePath,$_.Exception.Message)
    }
    $oneDriveSetupBefore.Add([pscustomobject]@{
        RelativePath=$relativePath;Exists=[bool]($null -ne $measure)
        Bytes=[int64]$(if($measure){$measure.Bytes}else{0})
        SHA256=$(if($measure){$measure.SHA256}else{$null})
    })
    if($RemoveOneDriveSetup -and $measure){
        Write-Host ("Removing standalone OneDrive setup bootstrapper: {0} ({1:N0} bytes)" -f $relativePath,$measure.Bytes) -ForegroundColor Yellow
        $oneDriveRemovalHelper=Join-Path $PSScriptRoot 'Remove-REAOfflineBootstrapper.ps1'
        if(-not (Test-Path -LiteralPath $oneDriveRemovalHelper -PathType Leaf)){
            throw "Offline OneDrive bootstrapper removal helper is missing: $oneDriveRemovalHelper"
        }
        try {
            $oneDriveRemovalResult=& $oneDriveRemovalHelper -MountPath $MountPath -Path $setupPath
            if(-not $oneDriveRemovalResult -or -not $oneDriveRemovalResult.Removed){
                throw "Offline OneDrive bootstrapper removal was not verified: $relativePath"
            }
            $removedOneDriveSetup.Add([pscustomobject]@{
                RelativePath=$relativePath;Bytes=[int64]$measure.Bytes;SHA256=$measure.SHA256
                ACLRecoveryApplied=[bool]$oneDriveRemovalResult.ACLRecoveryApplied
            })
        } catch {
            $skippedOneDriveSetup.Add(("{0}: removal failed: {1}" -f $relativePath,$_.Exception.Message))
            Write-Warning ("Could not remove optional OneDrive setup payload {0}; continuing. {1}" -f $relativePath,$_.Exception.Message)
        }
    }
}
$oneDriveSetupBytesRemoved=[int64]0
if($removedOneDriveSetup.Count -gt 0){
    $oneDriveSetupBytesRemoved=[int64](($removedOneDriveSetup | Measure-Object -Property Bytes -Sum).Sum)
}

# Inventory Edge browser and WebView2 as distinct offline payloads.
# The dedicated helper removes only the Edge Application browser directories and
# verifies the separate WebView2 runtime before and after deletion.
$edgeBrowserPayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeBrowser(X86|X64)$' -and [bool]$_.Exists
})
$edgeWebView2PayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeWebView2(X86|X64)$' -and [bool]$_.Exists
})
$removedEdgeBrowserPayloads=New-Object System.Collections.Generic.List[object]
$removedEdgeReparsePoints=New-Object System.Collections.Generic.List[object]
$edgeVolatilePathsSkipped=New-Object System.Collections.Generic.List[string]
$edgeBrowserPayloadBytesRemoved=[int64]0
$webView2RetainedAfterOfflineCleanup=$false
$edgePayloadRemovalStatus='NotRequested'
$edgePayloadRemovalReason='Offline Edge browser cleanup was not enabled.'
if($RemoveEdgeBrowserPayload){
    $edgeRemovalHelper=Join-Path $PSScriptRoot 'Remove-REAEdgeBrowserPayload.ps1'
    if(-not (Test-Path -LiteralPath $edgeRemovalHelper -PathType Leaf)){
        throw "Offline Edge browser payload helper is missing: $edgeRemovalHelper"
    }
    try {
        $edgeRemovalResult=& $edgeRemovalHelper -MountPath $MountPath
        if(-not $edgeRemovalResult){
            throw 'Offline Edge browser helper returned no assessment object.'
        }
        if([string]$edgeRemovalResult.Status -eq 'SkippedWebView2NotConfirmed'){
            Write-Warning 'Standalone WebView2 could not be confirmed. Edge removal skipped; preserving Edge and continuing.'
        } elseif(-not $edgeRemovalResult.WebView2Retained){
            throw 'WebView2 retention was not confirmed after the Edge best-effort operation.'
        }
    } catch {
        # Edge is an optional payload optimization. Keep the build moving and
        # record the failure; the post-build inventory shows the actual state.
        $edgeRemovalResult=[pscustomobject]@{
            Status='FailedBestEffort'
            Reason=$_.Exception.Message
            RemovedBrowserPayloads=@()
            ReparsePointsRemoved=@()
            VolatilePathsSkipped=@()
            BrowserBytesRemoved=[int64]0
            WebView2Retained=$false
        }
        Write-Warning ("Edge browser cleanup failed non-fatally; the build will continue and the post-cleanup inventory will record actual payload state. {0}" -f $_.Exception.Message)
    }
    foreach($removedPayload in @($edgeRemovalResult.RemovedBrowserPayloads)){
        $removedEdgeBrowserPayloads.Add($removedPayload)
    }
    foreach($removedReparsePoint in @($edgeRemovalResult.ReparsePointsRemoved)){
        $removedEdgeReparsePoints.Add($removedReparsePoint)
    }
    foreach($volatilePath in @($edgeRemovalResult.VolatilePathsSkipped)){
        $edgeVolatilePathsSkipped.Add([string]$volatilePath)
    }
    $edgeBrowserPayloadBytesRemoved=[int64]$edgeRemovalResult.BrowserBytesRemoved
    $edgePayloadRemovalStatus=[string]$edgeRemovalResult.Status
    $edgePayloadRemovalReason=[string]$edgeRemovalResult.Reason
    $webView2RetainedAfterOfflineCleanup=[bool]$edgeRemovalResult.WebView2Retained
}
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

try {
    $installedCapabilities=@(Get-WindowsCapability -Path $MountPath -ErrorAction Stop |
        Where-Object State -eq 'Installed')
} catch {
    $installedCapabilities=@()
    $skippedInventoryOperations.Add(("Installed capability inventory: {0}" -f $_.Exception.Message))
    Write-Warning ("Capability inventory failed; continuing without capability removal. {0}" -f $_.Exception.Message)
}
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
    try {
        Remove-WindowsCapability -Path $MountPath -Name $capabilityToRemove.Name -ErrorAction Stop | Out-Null
        $removedCapabilities.Add([string]$capabilityToRemove.Name)
    } catch {
        $skippedCapabilities.Add(("{0}: {1}" -f $capabilityToRemove.Name,$_.Exception.Message))
        Write-Warning ("Could not remove optional capability {0}; continuing. {1}" -f $capabilityToRemove.Name,$_.Exception.Message)
    }
}

# Remove only explicitly unwanted third-party legacy device-class drivers.
# Inbox and boot-critical drivers are preserved, including all gaming hardware drivers.
if($RemoveLegacyDeviceDrivers){
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
    try {
        $imageDrivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)
    } catch {
        $imageDrivers=@()
        $skippedInventoryOperations.Add(("Legacy driver inventory: {0}" -f $_.Exception.Message))
        Write-Warning ("Legacy driver inventory failed; driver cleanup skipped. {0}" -f $_.Exception.Message)
    }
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
        try {
            Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
            $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
        } catch {
            $skippedDeviceDrivers.Add(("{0} | {1} | {2} | {3}" -f $publishedName,$className,$driver.ProviderName,$_.Exception.Message))
            Write-Warning ("Could not remove optional OEM driver {0}; continuing. {1}" -f $publishedName,$_.Exception.Message)
        }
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
    $offlineSystemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
    try {
        if(-not (Test-Path -LiteralPath $offlineServiceScript -PathType Leaf)){
            throw "Offline service configuration helper is missing: $offlineServiceScript"
        }
        if(-not (Test-Path -LiteralPath $offlineSystemHive -PathType Leaf)){
            throw "Offline SYSTEM registry hive is missing: $offlineSystemHive"
        }
        $offlineServiceReport=& $offlineServiceScript -SystemHivePath $offlineSystemHive -ServiceNames $offlineServicesToDisable.ToArray()
        if(-not $offlineServiceReport -or -not $offlineServiceReport.HiveUnloaded){
            throw 'Offline service configuration did not return a verified/unloaded hive result.'
        }
        $offlineServiceChanges=@($offlineServiceReport.Results)
    } catch {
        if($_.Exception.Message -match '(?i)could not unload offline SYSTEM hive'){
            throw
        }
        $skippedOfflineServices.Add($_.Exception.Message)
        Write-Warning ("Optional offline legacy-service configuration was not fully applied; continuing. {0}" -f $_.Exception.Message)
    }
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
            Write-Warning ("Could not remove optional Windows feature {0}; continuing. {1}" -f $featureName,$_.Exception.Message)
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        try {
            $winreBytesRemoved=[int64](Get-Item -LiteralPath $winre -ErrorAction Stop).Length
            Remove-Item -LiteralPath $winre -Force -ErrorAction Stop
            Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytesRemoved) -ForegroundColor Yellow
        } catch {
            $winreBytesRemoved=[int64]0
            $componentCleanupWarnings.Add(("WinRE removal: {0}" -f $_.Exception.Message))
            Write-Warning ("WinRE removal failed; continuing with the build. {0}" -f $_.Exception.Message)
        }
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
$componentCleanupSucceeded=$false
$componentCleanupExitCode=-1
if($ResetBase){
    Write-Warning 'ResetBase is enabled by default. Existing superseded update packages cannot be uninstalled afterwards; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
    $componentCleanupExitCode=[int]$LASTEXITCODE
    if($componentCleanupExitCode -eq 0){
        $componentCleanupSucceeded=$true
    } else {
        $componentCleanupWarnings.Add(("ResetBase cleanup failed with exit code {0}; retrying ordinary component cleanup." -f $componentCleanupExitCode))
        Write-Warning ("DISM ResetBase cleanup failed ({0}); retrying without ResetBase." -f $componentCleanupExitCode)
        & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
        $fallbackExitCode=[int]$LASTEXITCODE
        if($fallbackExitCode -eq 0){
            $componentCleanupSucceeded=$true
            $componentCleanupExitCode=0
            $ResetBase=$false
        } else {
            $componentCleanupWarnings.Add(("Ordinary component cleanup also failed with exit code {0}." -f $fallbackExitCode))
            $componentCleanupExitCode=$fallbackExitCode
            Write-Warning ("DISM ordinary component cleanup also failed ({0}); retaining the current component store and continuing to image validation." -f $fallbackExitCode)
        }
    }
} else {
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
    $componentCleanupExitCode=[int]$LASTEXITCODE
    if($componentCleanupExitCode -eq 0){
        $componentCleanupSucceeded=$true
    } else {
        $componentCleanupWarnings.Add(("Ordinary component cleanup failed with exit code {0}." -f $componentCleanupExitCode))
        Write-Warning ("Optional component cleanup failed ({0}); keeping the existing component store and continuing." -f $componentCleanupExitCode)
    }
}

Write-Host 'Capturing the post-cleanup component and payload inventory...' -ForegroundColor Cyan
try {
    $componentInventoryAfter=& $inventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
    if(-not $componentInventoryAfter){throw 'Inventory helper returned no object.'}
    $postInventoryStatus='Complete'
} catch {
    $postInventoryStatus='Unavailable'
    $skippedInventoryOperations.Add(("AfterCleanup inventory: {0}" -f $_.Exception.Message))
    Write-Warning ("Post-cleanup inventory unavailable; continuing to build and record the diagnostic failure. {0}" -f $_.Exception.Message)
    $componentInventoryAfter=[pscustomobject]@{
        Phase='AfterCleanup'
        Status='Unavailable'
        Error=$_.Exception.Message
        TargetPayloads=@()
        Summary=[pscustomobject]@{}
    }
}
if($RemoveEdgeBrowserPayload){
    $edgeBrowserPayloadsAfter=@($componentInventoryAfter.TargetPayloads | Where-Object {
        [string]$_.Name -match '^EdgeBrowser(X86|X64)$' -and [bool]$_.Exists
    })
    $edgeWebView2PayloadsAfter=@($componentInventoryAfter.TargetPayloads | Where-Object {
        [string]$_.Name -match '^EdgeWebView2(X86|X64)$' -and [bool]$_.Exists
    })

    if($edgePayloadRemovalStatus -eq 'SkippedWebView2NotConfirmed'){
        # This is an expected best-effort outcome. The helper made no Edge
        # changes; post-cleanup counts are informational and must never veto
        # the build because DISM inventory can differ from the initial scan.
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
        $edgePostCleanupWarnings.Add('Edge payload removal was skipped because standalone WebView2 could not be confirmed.')
        Write-Warning 'Edge payload removal was skipped; actual Edge/WebView2 state is recorded and the build continues.'
    } elseif($edgePayloadRemovalStatus -eq 'FailedBestEffort'){
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
        $edgePostCleanupWarnings.Add('Edge removal encountered an error; actual post-cleanup payload state is recorded.')
        Write-Warning 'Edge removal did not complete; actual payload state is recorded and the build continues.'
    } else {
        if($edgeBrowserPayloadsAfter.Count -gt 0){
            $edgePostCleanupWarnings.Add(("Edge Application payload paths remain after cleanup: {0}" -f (($edgeBrowserPayloadsAfter | ForEach-Object Path) -join ', ')))
            Write-Warning 'Some Edge browser payload paths remain after the best-effort cleanup.'
        }
        if($edgeWebView2PayloadsAfter.Count -lt $edgeWebView2PayloadsBefore.Count){
            $edgePostCleanupWarnings.Add('One or more previously inventoried WebView2 payload directories were not present in the post-cleanup inventory.')
            Write-Warning 'WebView2 payload inventory changed during cleanup; see the BuildReport.'
        }
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
    }
}
[pscustomobject]@{
    ComponentInventoryBefore=$componentInventoryBefore
    ComponentInventoryAfter=$componentInventoryAfter
    RemovedProvisionedApps=@($removedApps.ToArray())
    SkippedProvisionedApps=@($skippedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    SkippedCapabilities=@($skippedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    SkippedDeviceDrivers=@($skippedDeviceDrivers.ToArray())
    SkippedOneDriveSetup=@($skippedOneDriveSetup.ToArray())
    SkippedOfflineServices=@($skippedOfflineServices.ToArray())
    SkippedInventoryOperations=@($skippedInventoryOperations.ToArray())
    ComponentCleanupSucceeded=[bool]$componentCleanupSucceeded
    ResetBaseApplied=[bool]($ResetBase -and $componentCleanupSucceeded)
    ComponentCleanupExitCode=[int]$componentCleanupExitCode
    ComponentCleanupWarnings=@($componentCleanupWarnings.ToArray())
    EdgePostCleanupWarnings=@($edgePostCleanupWarnings.ToArray())
    BeforeInventoryStatus=[string]$preInventoryStatus
    AfterInventoryStatus=[string]$postInventoryStatus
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
    EdgeReparsePointsRemoved=@($removedEdgeReparsePoints.ToArray())
    EdgeVolatilePathsSkipped=@($edgeVolatilePathsSkipped.ToArray())
    EdgeBrowserPayloadBytesRemoved=[int64]$edgeBrowserPayloadBytesRemoved
    EdgePayloadRemovalStatus=[string]$edgePayloadRemovalStatus
    EdgePayloadRemovalReason=[string]$edgePayloadRemovalReason
    WebView2RetainedAfterOfflineCleanup=[bool]$webView2RetainedAfterOfflineCleanup
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}

    )
    try {
        $provisioned=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
    } catch {
        $provisioned=@()
        $skippedInventoryOperations.Add(("Provisioned Appx inventory: {0}" -f $_.Exception.Message))
        Write-Warning ("Provisioned Appx inventory failed; continuing without this optional cleanup stage. {0}" -f $_.Exception.Message)
    }
    foreach($package in $provisioned){
        $matched=$false
        foreach($pattern in $consumerPatterns){
            if($package.DisplayName -match $pattern){$matched=$true;break}
        }
        if($matched){
            Write-Host "Removing provisioned consumer app: $($package.DisplayName)" -ForegroundColor Yellow
            try {
                Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
                $removedApps.Add([string]$package.DisplayName)
            } catch {
                $skippedApps.Add(("{0}: {1}" -f $package.DisplayName,$_.Exception.Message))
                Write-Warning ("Could not remove optional provisioned app {0}; continuing. {1}" -f $package.DisplayName,$_.Exception.Message)
            }
        }
    }
}

# OneDriveSetup.exe is a standalone preinstall bootstrapper, not a CBS package.
# Remove only the known machine-level setup executables. Do not touch CloudFiles,
# user-profile content, migration metadata, WinSxS manifests or servicing components.
function Get-REAOneDriveSetupFile {
    param([Parameter(Mandatory=$true)][string]$Path)
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)){return $null}
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction Stop
    if($item.PSIsContainer){throw "OneDrive setup target unexpectedly resolved to a directory: $Path"}
    $hash=(Get-FileHash -LiteralPath $Path -Algorithm SHA256 -ErrorAction Stop).Hash
    [pscustomobject]@{Path=$Path;Bytes=[int64]$item.Length;SHA256=$hash}
}
$oneDriveSetupBefore=New-Object System.Collections.Generic.List[object]
$removedOneDriveSetup=New-Object System.Collections.Generic.List[object]
foreach($relativePath in @('Windows\System32\OneDriveSetup.exe','Windows\SysWOW64\OneDriveSetup.exe')){
    $setupPath=Join-Path $MountPath $relativePath
    $measure=$null
    try {
        $measure=Get-REAOneDriveSetupFile -Path $setupPath
    } catch {
        $skippedOneDriveSetup.Add(("{0}: inventory failed: {1}" -f $relativePath,$_.Exception.Message))
        Write-Warning ("Could not inventory OneDrive setup payload {0}; continuing. {1}" -f $relativePath,$_.Exception.Message)
    }
    $oneDriveSetupBefore.Add([pscustomobject]@{
        RelativePath=$relativePath;Exists=[bool]($null -ne $measure)
        Bytes=[int64]$(if($measure){$measure.Bytes}else{0})
        SHA256=$(if($measure){$measure.SHA256}else{$null})
    })
    if($RemoveOneDriveSetup -and $measure){
        Write-Host ("Removing standalone OneDrive setup bootstrapper: {0} ({1:N0} bytes)" -f $relativePath,$measure.Bytes) -ForegroundColor Yellow
        $oneDriveRemovalHelper=Join-Path $PSScriptRoot 'Remove-REAOfflineBootstrapper.ps1'
        if(-not (Test-Path -LiteralPath $oneDriveRemovalHelper -PathType Leaf)){
            throw "Offline OneDrive bootstrapper removal helper is missing: $oneDriveRemovalHelper"
        }
        try {
            $oneDriveRemovalResult=& $oneDriveRemovalHelper -MountPath $MountPath -Path $setupPath
            if(-not $oneDriveRemovalResult -or -not $oneDriveRemovalResult.Removed){
                throw "Offline OneDrive bootstrapper removal was not verified: $relativePath"
            }
            $removedOneDriveSetup.Add([pscustomobject]@{
                RelativePath=$relativePath;Bytes=[int64]$measure.Bytes;SHA256=$measure.SHA256
                ACLRecoveryApplied=[bool]$oneDriveRemovalResult.ACLRecoveryApplied
            })
        } catch {
            $skippedOneDriveSetup.Add(("{0}: removal failed: {1}" -f $relativePath,$_.Exception.Message))
            Write-Warning ("Could not remove optional OneDrive setup payload {0}; continuing. {1}" -f $relativePath,$_.Exception.Message)
        }
    }
}
$oneDriveSetupBytesRemoved=[int64]0
if($removedOneDriveSetup.Count -gt 0){
    $oneDriveSetupBytesRemoved=[int64](($removedOneDriveSetup | Measure-Object -Property Bytes -Sum).Sum)
}

# Inventory Edge browser and WebView2 as distinct offline payloads.
# The dedicated helper removes only the Edge Application browser directories and
# verifies the separate WebView2 runtime before and after deletion.
$edgeBrowserPayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeBrowser(X86|X64)$' -and [bool]$_.Exists
})
$edgeWebView2PayloadsBefore=@($componentInventoryBefore.TargetPayloads | Where-Object {
    [string]$_.Name -match '^EdgeWebView2(X86|X64)$' -and [bool]$_.Exists
})
$removedEdgeBrowserPayloads=New-Object System.Collections.Generic.List[object]
$removedEdgeReparsePoints=New-Object System.Collections.Generic.List[object]
$edgeVolatilePathsSkipped=New-Object System.Collections.Generic.List[string]
$edgeBrowserPayloadBytesRemoved=[int64]0
$webView2RetainedAfterOfflineCleanup=$false
$edgePayloadRemovalStatus='NotRequested'
$edgePayloadRemovalReason='Offline Edge browser cleanup was not enabled.'
if($RemoveEdgeBrowserPayload){
    $edgeRemovalHelper=Join-Path $PSScriptRoot 'Remove-REAEdgeBrowserPayload.ps1'
    if(-not (Test-Path -LiteralPath $edgeRemovalHelper -PathType Leaf)){
        throw "Offline Edge browser payload helper is missing: $edgeRemovalHelper"
    }
    try {
        $edgeRemovalResult=& $edgeRemovalHelper -MountPath $MountPath
        if(-not $edgeRemovalResult){
            throw 'Offline Edge browser helper returned no assessment object.'
        }
        if([string]$edgeRemovalResult.Status -eq 'SkippedWebView2NotConfirmed'){
            Write-Warning 'Standalone WebView2 could not be confirmed. Edge removal skipped; preserving Edge and continuing.'
        } elseif(-not $edgeRemovalResult.WebView2Retained){
            throw 'WebView2 retention was not confirmed after the Edge best-effort operation.'
        }
    } catch {
        # Edge is an optional payload optimization. Keep the build moving and
        # record the failure; the post-build inventory shows the actual state.
        $edgeRemovalResult=[pscustomobject]@{
            Status='FailedBestEffort'
            Reason=$_.Exception.Message
            RemovedBrowserPayloads=@()
            ReparsePointsRemoved=@()
            VolatilePathsSkipped=@()
            BrowserBytesRemoved=[int64]0
            WebView2Retained=$false
        }
        Write-Warning ("Edge browser cleanup failed non-fatally; the build will continue and the post-cleanup inventory will record actual payload state. {0}" -f $_.Exception.Message)
    }
    foreach($removedPayload in @($edgeRemovalResult.RemovedBrowserPayloads)){
        $removedEdgeBrowserPayloads.Add($removedPayload)
    }
    foreach($removedReparsePoint in @($edgeRemovalResult.ReparsePointsRemoved)){
        $removedEdgeReparsePoints.Add($removedReparsePoint)
    }
    foreach($volatilePath in @($edgeRemovalResult.VolatilePathsSkipped)){
        $edgeVolatilePathsSkipped.Add([string]$volatilePath)
    }
    $edgeBrowserPayloadBytesRemoved=[int64]$edgeRemovalResult.BrowserBytesRemoved
    $edgePayloadRemovalStatus=[string]$edgeRemovalResult.Status
    $edgePayloadRemovalReason=[string]$edgeRemovalResult.Reason
    $webView2RetainedAfterOfflineCleanup=[bool]$edgeRemovalResult.WebView2Retained
}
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

try {
    $installedCapabilities=@(Get-WindowsCapability -Path $MountPath -ErrorAction Stop |
        Where-Object State -eq 'Installed')
} catch {
    $installedCapabilities=@()
    $skippedInventoryOperations.Add(("Installed capability inventory: {0}" -f $_.Exception.Message))
    Write-Warning ("Capability inventory failed; continuing without capability removal. {0}" -f $_.Exception.Message)
}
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
    try {
        Remove-WindowsCapability -Path $MountPath -Name $capabilityToRemove.Name -ErrorAction Stop | Out-Null
        $removedCapabilities.Add([string]$capabilityToRemove.Name)
    } catch {
        $skippedCapabilities.Add(("{0}: {1}" -f $capabilityToRemove.Name,$_.Exception.Message))
        Write-Warning ("Could not remove optional capability {0}; continuing. {1}" -f $capabilityToRemove.Name,$_.Exception.Message)
    }
}

# Remove only explicitly unwanted third-party legacy device-class drivers.
# Inbox and boot-critical drivers are preserved, including all gaming hardware drivers.
if($RemoveLegacyDeviceDrivers){
    $legacyDriverClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
    try {
        $imageDrivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)
    } catch {
        $imageDrivers=@()
        $skippedInventoryOperations.Add(("Legacy driver inventory: {0}" -f $_.Exception.Message))
        Write-Warning ("Legacy driver inventory failed; driver cleanup skipped. {0}" -f $_.Exception.Message)
    }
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
        try {
            Remove-WindowsDriver -Path $MountPath -Driver $publishedName -ErrorAction Stop | Out-Null
            $removedDeviceDrivers.Add(("{0} | {1} | {2}" -f $publishedName,$className,$driver.ProviderName))
        } catch {
            $skippedDeviceDrivers.Add(("{0} | {1} | {2} | {3}" -f $publishedName,$className,$driver.ProviderName,$_.Exception.Message))
            Write-Warning ("Could not remove optional OEM driver {0}; continuing. {1}" -f $publishedName,$_.Exception.Message)
        }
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
    $offlineSystemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
    try {
        if(-not (Test-Path -LiteralPath $offlineServiceScript -PathType Leaf)){
            throw "Offline service configuration helper is missing: $offlineServiceScript"
        }
        if(-not (Test-Path -LiteralPath $offlineSystemHive -PathType Leaf)){
            throw "Offline SYSTEM registry hive is missing: $offlineSystemHive"
        }
        $offlineServiceReport=& $offlineServiceScript -SystemHivePath $offlineSystemHive -ServiceNames $offlineServicesToDisable.ToArray()
        if(-not $offlineServiceReport -or -not $offlineServiceReport.HiveUnloaded){
            throw 'Offline service configuration did not return a verified/unloaded hive result.'
        }
        $offlineServiceChanges=@($offlineServiceReport.Results)
    } catch {
        if($_.Exception.Message -match '(?i)could not unload offline SYSTEM hive'){
            throw
        }
        $skippedOfflineServices.Add($_.Exception.Message)
        Write-Warning ("Optional offline legacy-service configuration was not fully applied; continuing. {0}" -f $_.Exception.Message)
    }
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
            Write-Warning ("Could not remove optional Windows feature {0}; continuing. {1}" -f $featureName,$_.Exception.Message)
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        try {
            $winreBytesRemoved=[int64](Get-Item -LiteralPath $winre -ErrorAction Stop).Length
            Remove-Item -LiteralPath $winre -Force -ErrorAction Stop
            Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytesRemoved) -ForegroundColor Yellow
        } catch {
            $winreBytesRemoved=[int64]0
            $componentCleanupWarnings.Add(("WinRE removal: {0}" -f $_.Exception.Message))
            Write-Warning ("WinRE removal failed; continuing with the build. {0}" -f $_.Exception.Message)
        }
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
$componentCleanupSucceeded=$false
$componentCleanupExitCode=-1
if($ResetBase){
    Write-Warning 'ResetBase is enabled by default. Existing superseded update packages cannot be uninstalled afterwards; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase | Out-Host
    $componentCleanupExitCode=[int]$LASTEXITCODE
    if($componentCleanupExitCode -eq 0){
        $componentCleanupSucceeded=$true
    } else {
        $componentCleanupWarnings.Add(("ResetBase cleanup failed with exit code {0}; retrying ordinary component cleanup." -f $componentCleanupExitCode))
        Write-Warning ("DISM ResetBase cleanup failed ({0}); retrying without ResetBase." -f $componentCleanupExitCode)
        & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
        $fallbackExitCode=[int]$LASTEXITCODE
        if($fallbackExitCode -eq 0){
            $componentCleanupSucceeded=$true
            $componentCleanupExitCode=0
            $ResetBase=$false
        } else {
            $componentCleanupWarnings.Add(("Ordinary component cleanup also failed with exit code {0}." -f $fallbackExitCode))
            $componentCleanupExitCode=$fallbackExitCode
            Write-Warning ("DISM ordinary component cleanup also failed ({0}); retaining the current component store and continuing to image validation." -f $fallbackExitCode)
        }
    }
} else {
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup | Out-Host
    $componentCleanupExitCode=[int]$LASTEXITCODE
    if($componentCleanupExitCode -eq 0){
        $componentCleanupSucceeded=$true
    } else {
        $componentCleanupWarnings.Add(("Ordinary component cleanup failed with exit code {0}." -f $componentCleanupExitCode))
        Write-Warning ("Optional component cleanup failed ({0}); keeping the existing component store and continuing." -f $componentCleanupExitCode)
    }
}

Write-Host 'Capturing the post-cleanup component and payload inventory...' -ForegroundColor Cyan
try {
    $componentInventoryAfter=& $inventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
    if(-not $componentInventoryAfter){throw 'Inventory helper returned no object.'}
    $postInventoryStatus='Complete'
} catch {
    $postInventoryStatus='Unavailable'
    $skippedInventoryOperations.Add(("AfterCleanup inventory: {0}" -f $_.Exception.Message))
    Write-Warning ("Post-cleanup inventory unavailable; continuing to build and record the diagnostic failure. {0}" -f $_.Exception.Message)
    $componentInventoryAfter=[pscustomobject]@{
        Phase='AfterCleanup'
        Status='Unavailable'
        Error=$_.Exception.Message
        TargetPayloads=@()
        Summary=[pscustomobject]@{}
    }
}
if($RemoveEdgeBrowserPayload){
    $edgeBrowserPayloadsAfter=@($componentInventoryAfter.TargetPayloads | Where-Object {
        [string]$_.Name -match '^EdgeBrowser(X86|X64)$' -and [bool]$_.Exists
    })
    $edgeWebView2PayloadsAfter=@($componentInventoryAfter.TargetPayloads | Where-Object {
        [string]$_.Name -match '^EdgeWebView2(X86|X64)$' -and [bool]$_.Exists
    })

    if($edgePayloadRemovalStatus -eq 'SkippedWebView2NotConfirmed'){
        # This is an expected best-effort outcome. The helper made no Edge
        # changes; post-cleanup counts are informational and must never veto
        # the build because DISM inventory can differ from the initial scan.
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
        $edgePostCleanupWarnings.Add('Edge payload removal was skipped because standalone WebView2 could not be confirmed.')
        Write-Warning 'Edge payload removal was skipped; actual Edge/WebView2 state is recorded and the build continues.'
    } elseif($edgePayloadRemovalStatus -eq 'FailedBestEffort'){
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
        $edgePostCleanupWarnings.Add('Edge removal encountered an error; actual post-cleanup payload state is recorded.')
        Write-Warning 'Edge removal did not complete; actual payload state is recorded and the build continues.'
    } else {
        if($edgeBrowserPayloadsAfter.Count -gt 0){
            $edgePostCleanupWarnings.Add(("Edge Application payload paths remain after cleanup: {0}" -f (($edgeBrowserPayloadsAfter | ForEach-Object Path) -join ', ')))
            Write-Warning 'Some Edge browser payload paths remain after the best-effort cleanup.'
        }
        if($edgeWebView2PayloadsAfter.Count -lt $edgeWebView2PayloadsBefore.Count){
            $edgePostCleanupWarnings.Add('One or more previously inventoried WebView2 payload directories were not present in the post-cleanup inventory.')
            Write-Warning 'WebView2 payload inventory changed during cleanup; see the BuildReport.'
        }
        $webView2RetainedAfterOfflineCleanup=($edgeWebView2PayloadsAfter.Count -gt 0)
    }
}
[pscustomobject]@{
    ComponentInventoryBefore=$componentInventoryBefore
    ComponentInventoryAfter=$componentInventoryAfter
    RemovedProvisionedApps=@($removedApps.ToArray())
    SkippedProvisionedApps=@($skippedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    SkippedCapabilities=@($skippedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    SkippedOptionalFeatures=@($skippedFeatures.ToArray())
    RemovedDeviceDrivers=@($removedDeviceDrivers.ToArray())
    SkippedDeviceDrivers=@($skippedDeviceDrivers.ToArray())
    SkippedOneDriveSetup=@($skippedOneDriveSetup.ToArray())
    SkippedOfflineServices=@($skippedOfflineServices.ToArray())
    SkippedInventoryOperations=@($skippedInventoryOperations.ToArray())
    ComponentCleanupSucceeded=[bool]$componentCleanupSucceeded
    ResetBaseApplied=[bool]($ResetBase -and $componentCleanupSucceeded)
    ComponentCleanupExitCode=[int]$componentCleanupExitCode
    ComponentCleanupWarnings=@($componentCleanupWarnings.ToArray())
    EdgePostCleanupWarnings=@($edgePostCleanupWarnings.ToArray())
    BeforeInventoryStatus=[string]$preInventoryStatus
    AfterInventoryStatus=[string]$postInventoryStatus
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
    EdgeReparsePointsRemoved=@($removedEdgeReparsePoints.ToArray())
    EdgeVolatilePathsSkipped=@($edgeVolatilePathsSkipped.ToArray())
    EdgeBrowserPayloadBytesRemoved=[int64]$edgeBrowserPayloadBytesRemoved
    EdgePayloadRemovalStatus=[string]$edgePayloadRemovalStatus
    EdgePayloadRemovalReason=[string]$edgePayloadRemovalReason
    WebView2RetainedAfterOfflineCleanup=[bool]$webView2RetainedAfterOfflineCleanup
    InstalledCapabilitiesBeforeCleanup=@($installedCapabilities | ForEach-Object Name)
    WinRERemoved=($winreBytesRemoved -gt 0)
    WinREBytesRemoved=[int64]$winreBytesRemoved
    AppxPackageOptimizationAttempted=[bool]$appxOptimizationAttempted
    AppxPackageOptimizationSucceeded=[bool]$appxOptimizationSucceeded
    AppxPackageOptimizationExitCode=[int]$appxOptimizationExitCode
}
