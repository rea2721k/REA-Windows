[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [switch]$KeepWinRE,
    [switch]$SkipAppCleanup,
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

Write-Host 'REA MAX LEAN offline image optimization' -ForegroundColor Cyan
Write-Host "Mounted Windows image: $MountPath" -ForegroundColor DarkGray

if(-not $SkipAppCleanup){
    # Keep Microsoft Store, App Installer/WinGet, VCLibs, .NET Native,
    # UI.Xaml, Photos, Calculator, Notepad, Snipping Tool and core frameworks.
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
            Remove-AppxProvisionedPackage -Path $MountPath -PackageName $package.PackageName -ErrorAction Stop | Out-Null
            $removedApps.Add([string]$package.DisplayName)
        }
    }
}

# These capabilities are not needed for REA's Store, gaming, security,
# Windows Update, WebView2, networking or common desktop input requirements.
$optionalCapabilities=@(
    'App.Support.QuickAssist~~~~0.0.1.0',
    'App.StepsRecorder~~~~0.0.1.0',
    'MathRecognizer~~~~0.0.1.0',
    'XPS.Viewer~~~~0.0.1.0',
    'WorkFolders-Client~~~~0.0.1.0',
    'OpenSSH.Client~~~~0.0.1.0'
)
foreach($capabilityName in $optionalCapabilities){
    $capability=Get-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction SilentlyContinue
    if($capability -and $capability.State -eq 'Installed'){
        Write-Host "Removing optional capability: $capabilityName" -ForegroundColor Yellow
        Remove-WindowsCapability -Path $MountPath -Name $capabilityName -ErrorAction Stop | Out-Null
        $removedCapabilities.Add($capabilityName)
    }
}

# Remove legacy features that have no role in this desktop gaming profile.
# Printing, media playback, .NET Framework 3.5, Hyper-V/VBS, networking,
# Defender, Windows Update, Store and WebView2 components are deliberately kept.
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
    $feature=Get-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -ErrorAction SilentlyContinue
    if($feature -and $feature.State -eq 'Enabled'){
        Write-Host "Removing optional Windows feature and payload: $featureName" -ForegroundColor Yellow
        Disable-WindowsOptionalFeature -Path $MountPath -FeatureName $featureName -NoRestart -Remove -ErrorAction Stop | Out-Null
        $removedFeatures.Add($featureName)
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
    ResetBaseApplied=[bool]$ResetBase
    WinRERemoved=(-not $KeepWinRE)
}
