[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [switch]$KeepWinRE,
    [switch]$SkipAppCleanup,
    [bool]$ResetBase = $true
)
$ErrorActionPreference='Stop'

if(-not (Get-Command Get-AppxProvisionedPackage -ErrorAction SilentlyContinue)){
    throw 'DISM AppX servicing cmdlets are unavailable. Install/use the Windows ADK DISM PowerShell module.'
}

$removedApps=New-Object System.Collections.Generic.List[string]
$removedCapabilities=New-Object System.Collections.Generic.List[string]
$removedFeatures=New-Object System.Collections.Generic.List[string]
$warnings=New-Object System.Collections.Generic.List[string]

Write-Host 'REA MAX LEAN offline image optimization' -ForegroundColor Cyan
Write-Host "Mounted Windows image: $MountPath" -ForegroundColor DarkGray

if(-not $SkipAppCleanup){
    # Remove consumer apps only. Store, App Installer, VCLibs, .NET Native,
    # UI.Xaml, Photos, Calculator, Notepad, Snipping Tool and core frameworks stay.
    $consumerPatterns=@(
        '^Clipchamp\.Clipchamp$',
        '^Microsoft\.3DViewer$',
        '^Microsoft\.BingNews$',
        '^Microsoft\.BingWeather$',
        '^Microsoft\.BingTranslator$',
        '^Microsoft\.GetHelp$',
        '^Microsoft\.Getstarted$',
        '^Microsoft\.MicrosoftOfficeHub$',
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
        '^Microsoft\.ZuneMusic$',
        '^Microsoft\.ZuneVideo$',
        '^Microsoft\.Xbox(App|GamingOverlay|GameOverlay|\.TCUI|SpeechToTextOverlay|GameCallableUI)
        '^Microsoft\.GamingApp$',
        '^Microsoft\.OneDrive$',
        '^MicrosoftCorporationII\.QuickAssist$',
        '^MicrosoftWindows\.Client\.WebExperience$',
        '^Microsoft\.Copilot$',
        '^Microsoft\.MixedReality\.Portal$',
        '^Microsoft\.Print3D$',
        '^Microsoft\.Windows\.DevHome$',
        '^MSTeams$',
        '^MicrosoftTeams$'
    )

    $provisioned=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
    foreach($package in $provisioned){
        $matched=$false
        foreach($pattern in $consumerPatterns){
            if($package.DisplayName -match $pattern){$matched=$true;break}
        }
        if($matched){
            Write-Host "Removing provisioned consumer app: $($package.DisplayName)" -ForegroundColor Yellow
            try{
                Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
                $removedApps.Add([string]$package.DisplayName)
            }catch{
                $warnings.Add("Appx $($package.DisplayName): $($_.Exception.Message)")
                throw "Failed to remove provisioned consumer app '$($package.DisplayName)': $($_.Exception.Message)"
            }
        }
    }
}

# Remove only optional capabilities unrelated to Store, gaming, networking,
# Defender, Windows Update, WebView2 or common desktop input.
$optionalCapabilities=@(
    'App.Support.QuickAssist~~~~0.0.1.0',
    'App.StepsRecorder~~~~0.0.1.0',
    'MathRecognizer~~~~0.0.1.0',
    'XPS.Viewer~~~~0.0.1.0',
    'WorkFolders-Client~~~~0.0.1.0',
    'OpenSSH.Client~~~~0.0.1.0'
)
foreach($capabilityName in $optionalCapabilities){
    try{
        $capability=Get-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction Stop
        if($capability -and $capability.State -eq 'Installed'){
            Write-Host "Removing optional capability: $capabilityName" -ForegroundColor Yellow
            Remove-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction Stop | Out-Null
            $removedCapabilities.Add($capabilityName)
        }
    }catch{
        $message=$_.Exception.Message
        if($message -match 'not found|does not exist|0x800f080c|unknown capability'){
            Write-Host "Capability absent; skipping: $capabilityName" -ForegroundColor DarkGray
        }else{
            $warnings.Add("Capability $capabilityName: $message")
            throw "Failed to service optional capability '$capabilityName': $message"
        }
    }
}

# Remove unused legacy Windows features. These are not prerequisites for Store,
# App Installer, modern games, Defender, Windows Update or WebView2.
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
    'StepsRecorder'
)
foreach($featureName in $optionalFeatures){
    try{
        $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction Stop
        if($feature -and $feature.State -eq 'Enabled'){
            Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
            Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
            $removedFeatures.Add($featureName)
        }
    }catch{
        $message=$_.Exception.Message
        if($message -match 'not found|does not exist|0x800f080c|unknown feature'){
            Write-Host "Feature absent; skipping: $featureName" -ForegroundColor DarkGray
        }else{
            $warnings.Add("Feature $featureName: $message")
            throw "Failed to remove optional Windows feature '$featureName': $message"
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        $winreBytes=(Get-Item -LiteralPath $winre).Length
        Remove-Item -LiteralPath $winre -Force
        Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytes) -ForegroundColor Yellow
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
if($ResetBase){
    Write-Warning 'REA MAX LEAN uses ResetBase by default. Existing superseded updates become non-uninstallable; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase
}else{
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup
}
if($LASTEXITCODE -ne 0){
    throw "DISM component cleanup failed with exit code $LASTEXITCODE."
}

[pscustomobject]@{
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=(-not $KeepWinRE)
    Warnings=@($warnings.ToArray())
}
,
        '^Microsoft\.GamingApp$',
        '^Microsoft\.OneDrive$',
        '^MicrosoftCorporationII\.QuickAssist$',
        '^MicrosoftWindows\.Client\.WebExperience$',
        '^Microsoft\.Copilot$',
        '^Microsoft\.MixedReality\.Portal$',
        '^Microsoft\.Print3D$',
        '^Microsoft\.Windows\.DevHome$',
        '^MSTeams$',
        '^MicrosoftTeams$'
    )

    $provisioned=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
    foreach($package in $provisioned){
        $matched=$false
        foreach($pattern in $consumerPatterns){
            if($package.DisplayName -match $pattern){$matched=$true;break}
        }
        if($matched){
            Write-Host "Removing provisioned consumer app: $($package.DisplayName)" -ForegroundColor Yellow
            try{
                Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
                $removedApps.Add([string]$package.DisplayName)
            }catch{
                $warnings.Add("Appx $($package.DisplayName): $($_.Exception.Message)")
                throw "Failed to remove provisioned consumer app '$($package.DisplayName)': $($_.Exception.Message)"
            }
        }
    }
}

# Remove only optional capabilities unrelated to Store, gaming, networking,
# Defender, Windows Update, WebView2 or common desktop input.
$optionalCapabilities=@(
    'App.Support.QuickAssist~~~~0.0.1.0',
    'App.StepsRecorder~~~~0.0.1.0',
    'MathRecognizer~~~~0.0.1.0',
    'XPS.Viewer~~~~0.0.1.0',
    'WorkFolders-Client~~~~0.0.1.0',
    'OpenSSH.Client~~~~0.0.1.0'
)
foreach($capabilityName in $optionalCapabilities){
    try{
        $capability=Get-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction Stop
        if($capability -and $capability.State -eq 'Installed'){
            Write-Host "Removing optional capability: $capabilityName" -ForegroundColor Yellow
            Remove-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction Stop | Out-Null
            $removedCapabilities.Add($capabilityName)
        }
    }catch{
        $message=$_.Exception.Message
        if($message -match 'not found|does not exist|0x800f080c|unknown capability'){
            Write-Host "Capability absent; skipping: $capabilityName" -ForegroundColor DarkGray
        }else{
            $warnings.Add("Capability $capabilityName: $message")
            throw "Failed to service optional capability '$capabilityName': $message"
        }
    }
}

# Remove unused legacy Windows features. These are not prerequisites for Store,
# App Installer, modern games, Defender, Windows Update or WebView2.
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
    'StepsRecorder'
)
foreach($featureName in $optionalFeatures){
    try{
        $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction Stop
        if($feature -and $feature.State -eq 'Enabled'){
            Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
            Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
            $removedFeatures.Add($featureName)
        }
    }catch{
        $message=$_.Exception.Message
        if($message -match 'not found|does not exist|0x800f080c|unknown feature'){
            Write-Host "Feature absent; skipping: $featureName" -ForegroundColor DarkGray
        }else{
            $warnings.Add("Feature $featureName: $message")
            throw "Failed to remove optional Windows feature '$featureName': $message"
        }
    }
}

if(-not $KeepWinRE){
    $winre=Join-Path $MountPath 'Windows\System32\Recovery\winre.wim'
    if(Test-Path -LiteralPath $winre){
        $winreBytes=(Get-Item -LiteralPath $winre).Length
        Remove-Item -LiteralPath $winre -Force
        Write-Host ("Removed WinRE image: {0:N0} bytes" -f $winreBytes) -ForegroundColor Yellow
    }
}

Write-Host 'Cleaning the component store...' -ForegroundColor Cyan
if($ResetBase){
    Write-Warning 'REA MAX LEAN uses ResetBase by default. Existing superseded updates become non-uninstallable; future cumulative updates can still install.'
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup /ResetBase
}else{
    & dism.exe ("/Image:{0}" -f $MountPath) /Cleanup-Image /StartComponentCleanup
}
if($LASTEXITCODE -ne 0){
    throw "DISM component cleanup failed with exit code $LASTEXITCODE."
}

[pscustomobject]@{
    RemovedProvisionedApps=@($removedApps.ToArray())
    RemovedCapabilities=@($removedCapabilities.ToArray())
    RemovedOptionalFeatures=@($removedFeatures.ToArray())
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=(-not $KeepWinRE)
    Warnings=@($warnings.ToArray())
}
