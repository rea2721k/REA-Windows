[CmdletBinding()]
param(
    [switch]$InstallAvailableUpdates,
    [bool]$EnableDefender=$true,
    [string]$ReportPath
)

$ErrorActionPreference='Stop'
$isAdmin=([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if(-not $isAdmin){throw 'Run installed-system validation from an elevated PowerShell session.'}

$checks=New-Object System.Collections.Generic.List[object]
$failures=New-Object System.Collections.Generic.List[string]
function Add-REAInstalledCheck {
    param([string]$Name,[bool]$Passed,[string]$Details)
    $checks.Add([pscustomobject]@{Name=$Name;Passed=$Passed;Details=$Details})
    if(-not $Passed){$failures.Add(("{0}: {1}" -f $Name,$Details))}
}
function Test-REAServiceAvailable {
    param([string]$Name)
    $service=Get-CimInstance Win32_Service -Filter ("Name='{0}'" -f $Name.Replace("'","''")) -ErrorAction SilentlyContinue
    if(-not $service){return [pscustomobject]@{Exists=$false;StartMode='Missing';State='Missing'}}
    [pscustomobject]@{Exists=$true;StartMode=[string]$service.StartMode;State=[string]$service.State}
}

$os=Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
Add-REAInstalledCheck -Name 'WMI.Win32_OperatingSystem' -Passed:($null -ne $os) -Details ([string]$os.Caption)

# The WMI provider itself and Device Guard class are mandatory; report capability
# separately from whether the user has chosen to enable VBS/HVCI at runtime.
$deviceGuard=Get-CimInstance -ClassName Win32_DeviceGuard -Namespace 'root\Microsoft\Windows\DeviceGuard' -ErrorAction Stop
$availableServices=@($deviceGuard.SecurityServicesAvailable | ForEach-Object {[int]$_})
$runningServices=@($deviceGuard.SecurityServicesRunning | ForEach-Object {[int]$_})
Add-REAInstalledCheck -Name 'VBS.HVCI.Available' -Passed:($availableServices -contains 2) -Details ("SecurityServicesAvailable={0}; SecurityServicesRunning={1}" -f ($availableServices -join ','),($runningServices -join ','))
Add-REAInstalledCheck -Name 'VBS.HypervisorStatus' -Passed:([int]$deviceGuard.VirtualizationBasedSecurityStatus -in @(0,1,2)) -Details ("VirtualizationBasedSecurityStatus={0}" -f $deviceGuard.VirtualizationBasedSecurityStatus)

$tpm=Get-Tpm -ErrorAction Stop
Add-REAInstalledCheck -Name 'TPM.Present' -Passed:([bool]$tpm.TpmPresent) -Details ("TpmPresent={0}; TpmReady={1}" -f $tpm.TpmPresent,$tpm.TpmReady)

$secureBootSupported=$false
$secureBootEnabled=$false
$secureBootDetail=''
try {
    $secureBootEnabled=[bool](Confirm-SecureBootUEFI -ErrorAction Stop)
    $secureBootSupported=$true
    $secureBootDetail=("UEFI Secure Boot interface responded; enabled={0}" -f $secureBootEnabled)
} catch {
    $secureBootDetail=$_.Exception.Message
}
Add-REAInstalledCheck -Name 'SecureBoot.UEFISupport' -Passed:$secureBootSupported -Details $secureBootDetail

# Core Update/servicing, AppX, WMI, network, Wi-Fi, audio and Bluetooth services
# may be Manual/TriggerStart, but must never be disabled.
$requiredServices=@(
    'wuauserv','UsoSvc','BITS','CryptSvc','TrustedInstaller','WaaSMedicSvc',
    'AppXSvc','ClipSVC','InstallService','StateRepository','Winmgmt',
    'Dhcp','NlaSvc','WlanSvc','AudioSrv','AudioEndpointBuilder','BthServ'
)
foreach($name in $requiredServices){
    $service=Test-REAServiceAvailable -Name $name
    Add-REAInstalledCheck -Name ("Service.{0}" -f $name) -Passed:($service.Exists -and $service.StartMode -ne 'Disabled') -Details ("Exists={0}; StartMode={1}; State={2}" -f $service.Exists,$service.StartMode,$service.State)
}
$defenderService=Test-REAServiceAvailable -Name 'WinDefend'
$defenderStatus=$null
if($EnableDefender){
    Add-REAInstalledCheck -Name 'Defender.Service' -Passed:($defenderService.Exists -and $defenderService.StartMode -ne 'Disabled') -Details ("Exists={0}; StartMode={1}; State={2}" -f $defenderService.Exists,$defenderService.StartMode,$defenderService.State)
    $defenderStatus=Get-MpComputerStatus -ErrorAction Stop
    $defenderProtectionPassed=([bool]$defenderStatus.AMServiceEnabled -and [bool]$defenderStatus.AntivirusEnabled -and [bool]$defenderStatus.RealTimeProtectionEnabled)
    Add-REAInstalledCheck -Name 'Defender.RealTimeProtection' -Passed:$defenderProtectionPassed -Details ("AMServiceEnabled={0}; AntivirusEnabled={1}; RealTimeProtectionEnabled={2}" -f $defenderStatus.AMServiceEnabled,$defenderStatus.AntivirusEnabled,$defenderStatus.RealTimeProtectionEnabled)
} else {
    # Defender's payload and service must remain present even when the user opts
    # out of real-time monitoring in the build profile.
    Add-REAInstalledCheck -Name 'Defender.Payload' -Passed:$defenderService.Exists -Details ("WinDefend service exists={0}; monitoring opt-out selected." -f $defenderService.Exists)
}

# Installed Store/App Installer packages and WinGet executable.
$installedApps=@(Get-AppxPackage -AllUsers -ErrorAction Stop)
foreach($requiredApp in @('Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.DesktopAppInstaller')){
    $found=@($installedApps | Where-Object {$_.Name -eq $requiredApp -or $_.PackageFamilyName -like ($requiredApp+'_*')})
    Add-REAInstalledCheck -Name ("Store.Appx.{0}" -f $requiredApp) -Passed:($found.Count -gt 0) -Details ("Installed package count: {0}" -f $found.Count)
}
$winget=Get-Command winget.exe -ErrorAction SilentlyContinue
if(-not $winget){
    $appInstaller=@($installedApps | Where-Object Name -eq 'Microsoft.DesktopAppInstaller' | Select-Object -First 1)
    if($appInstaller.Count -gt 0 -and $appInstaller[0].InstallLocation){
        $wingetPath=Join-Path $appInstaller[0].InstallLocation 'winget.exe'
        if(Test-Path -LiteralPath $wingetPath -PathType Leaf){$winget=[pscustomobject]@{Source=$wingetPath}}
    }
}
Add-REAInstalledCheck -Name 'AppInstaller.WinGet' -Passed:($null -ne $winget) -Details ([string]$winget.Source)

# WebView2 is required even when the standalone Edge browser is absent.
$webViewCandidates=@(
    (Join-Path ${env:ProgramFiles(x86)} 'Microsoft\EdgeWebView\Application'),
    (Join-Path $env:ProgramFiles 'Microsoft\EdgeWebView\Application')
)
$webViewExecutables=New-Object System.Collections.Generic.List[string]
foreach($root in $webViewCandidates){
    if(Test-Path -LiteralPath $root -PathType Container){
        $found=Get-ChildItem -LiteralPath $root -Filter 'msedgewebview2.exe' -File -Recurse -Force -ErrorAction SilentlyContinue
        foreach($item in $found){$webViewExecutables.Add($item.FullName)}
    }
}
Add-REAInstalledCheck -Name 'WebView2.Runtime' -Passed:($webViewExecutables.Count -gt 0) -Details ("Runtime executables: {0}" -f $webViewExecutables.Count)

# Hardware-backed device enumeration is performed on the actual installed PC.
$netDevices=@(Get-PnpDevice -Class Net -ErrorAction SilentlyContinue | Where-Object Status -eq 'OK')
$wifiDevices=@(Get-PnpDevice -Class Net -ErrorAction SilentlyContinue | Where-Object {$_.Status -eq 'OK' -and $_.FriendlyName -match '(?i)wi-?fi|wireless|802\.11'})
$audioDevices=@(Get-PnpDevice -Class Media -ErrorAction SilentlyContinue | Where-Object Status -eq 'OK')
$bluetoothDevices=@(Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | Where-Object Status -eq 'OK')
Add-REAInstalledCheck -Name 'Hardware.Network' -Passed:($netDevices.Count -gt 0) -Details ("Operational network devices: {0}" -f $netDevices.Count)
Add-REAInstalledCheck -Name 'Hardware.WiFi' -Passed:($wifiDevices.Count -gt 0) -Details ("Operational Wi-Fi devices: {0}" -f $wifiDevices.Count)
Add-REAInstalledCheck -Name 'Hardware.Audio' -Passed:($audioDevices.Count -gt 0) -Details ("Operational audio devices: {0}" -f $audioDevices.Count)
Add-REAInstalledCheck -Name 'Hardware.Bluetooth' -Passed:($bluetoothDevices.Count -gt 0) -Details ("Operational Bluetooth devices: {0}" -f $bluetoothDevices.Count)

# Windows Update Agent must successfully search; optionally download/install the
# available software updates and hard-fail on an unsuccessful cumulative-update run.
$updateSession=New-Object -ComObject Microsoft.Update.Session
$updateSearcher=$updateSession.CreateUpdateSearcher()
$searchResult=$updateSearcher.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
if([int]$searchResult.ResultCode -notin @(2,3)){
    throw ("Windows Update search failed. ResultCode={0}" -f $searchResult.ResultCode)
}
$updateSummary=[ordered]@{
    SearchResultCode=[int]$searchResult.ResultCode
    AvailableSoftwareUpdates=[int]$searchResult.Updates.Count
    InstallRequested=[bool]$InstallAvailableUpdates
    InstallResultCode=$null
    RebootRequired=$false
    InstalledTitles=@()
}
if($InstallAvailableUpdates -and $searchResult.Updates.Count -gt 0){
    $collection=New-Object -ComObject Microsoft.Update.UpdateColl
    for($i=0;$i -lt $searchResult.Updates.Count;$i++){
        $update=$searchResult.Updates.Item($i)
        if(-not $update.EulaAccepted){$update.AcceptEula()}
        [void]$collection.Add($update)
    }
    $downloader=$updateSession.CreateUpdateDownloader()
    $downloader.Updates=$collection
    $downloadResult=$downloader.Download()
    if([int]$downloadResult.ResultCode -notin @(2,3)){
        throw ("Windows Update download failed. ResultCode={0}" -f $downloadResult.ResultCode)
    }
    $installer=$updateSession.CreateUpdateInstaller()
    $installer.Updates=$collection
    $installResult=$installer.Install()
    $updateSummary.InstallResultCode=[int]$installResult.ResultCode
    $updateSummary.RebootRequired=[bool]$installResult.RebootRequired
    $titles=New-Object System.Collections.Generic.List[string]
    for($i=0;$i -lt $collection.Count;$i++){
        $titles.Add([string]$collection.Item($i).Title)
    }
    $updateSummary.InstalledTitles=@($titles.ToArray())
    if([int]$installResult.ResultCode -ne 2){
        throw ("Windows Update installation did not fully succeed. ResultCode={0}; HResult=0x{1:X8}" -f $installResult.ResultCode,$installResult.HResult)
    }
}
Add-REAInstalledCheck -Name 'WindowsUpdate.AgentSearch' -Passed:$true -Details ("ResultCode={0}; available={1}; installRequested={2}; installResult={3}" -f $updateSummary.SearchResultCode,$updateSummary.AvailableSoftwareUpdates,$InstallAvailableUpdates,$updateSummary.InstallResultCode)

$failed=$failures.Count
$result=[pscustomobject]@{
    SchemaVersion=1
    CheckedAt=(Get-Date).ToString('o')
    Status=$(if($failed -eq 0){'Passed'}else{'Failed'})
    OperatingSystem=$os.Caption
    BuildNumber=$os.BuildNumber
    DefenderEnabledServicePresent=[bool]$defenderService.Exists
    DefenderRealtimeProtectionEnabled=[bool]$(if($defenderStatus){$defenderStatus.RealTimeProtectionEnabled}else{$false})
    SecureBootSupported=[bool]$secureBootSupported
    SecureBootEnabled=[bool]$secureBootEnabled
    TPMPresent=[bool]$tpm.TpmPresent
    TPMReady=[bool]$tpm.TpmReady
    VBSStatus=[int]$deviceGuard.VirtualizationBasedSecurityStatus
    HVCIAvailable=([bool]($availableServices -contains 2))
    HVCIRunning=([bool]($runningServices -contains 2))
    WindowsUpdate=$updateSummary
    Checks=@($checks.ToArray())
    Failures=@($failures.ToArray())
}
if($ReportPath){
    $parent=Split-Path -Parent ([IO.Path]::GetFullPath($ReportPath))
    if($parent -and -not (Test-Path -LiteralPath $parent)){New-Item -ItemType Directory -Path $parent -Force | Out-Null}
    $result | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath $ReportPath -Encoding UTF8
}
if($failed -gt 0){
    $failureText=($failures | ForEach-Object {" - $_"}) -join [Environment]::NewLine
    throw ("Installed-system requirements failed ({0} checks):{1}{2}" -f $failed,[Environment]::NewLine,$failureText)
}
$result
