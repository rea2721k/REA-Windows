[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
    [string]$MountPath,
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
    [string]$MediaRoot,
    [Parameter(Mandatory=$true)]
    [psobject]$ComponentInventory,
    [bool]$EnableDefender=$true,
    [scriptblock]$WindowsPackageProvider,
    [scriptblock]$ProvisionedAppProvider,
    [scriptblock]$CapabilityProvider
)

$ErrorActionPreference='Stop'
if(-not $WindowsPackageProvider -or -not $ProvisionedAppProvider -or -not $CapabilityProvider){
    Import-Module Dism -ErrorAction Stop
}

$checks=New-Object System.Collections.Generic.List[object]
$failures=New-Object System.Collections.Generic.List[string]
function Add-REARequirementCheck {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][bool]$Passed,
        [Parameter(Mandatory=$true)][string]$Details
    )
    $checks.Add([pscustomobject]@{Name=$Name;Passed=[bool]$Passed;Details=$Details})
    if(-not $Passed){$failures.Add(("{0}: {1}" -f $Name,$Details))}
}
function Test-REARequiredFile {
    param([Parameter(Mandatory=$true)][string]$RelativePath)
    Test-Path -LiteralPath (Join-Path $MountPath $RelativePath) -PathType Leaf
}

# Windows Update and CBS: require an installed servicing stack and an installed
# cumulative update package, not merely the presence of servicing binaries.
$packages=if($WindowsPackageProvider){@(& $WindowsPackageProvider $MountPath)}else{@(Get-WindowsPackage -Path $MountPath -ErrorAction Stop)}
$installedPackages=@($packages | Where-Object {
    [string]$_.PackageState -in @('Installed','Install Pending')
})
$servicingStack=@($installedPackages | Where-Object {
    [string]$_.PackageName -match '(?i)Package_for_ServicingStack|ServicingStack'
})
$cumulativeUpdates=@($installedPackages | Where-Object {
    [string]$_.PackageName -match '(?i)Package_for_RollupFix|RollupFix'
})
Add-REARequirementCheck -Name 'WindowsUpdate.ServicingStack' -Passed:($servicingStack.Count -gt 0) -Details ("Installed servicing-stack packages: {0}" -f $servicingStack.Count)
Add-REARequirementCheck -Name 'WindowsUpdate.CumulativeUpdate' -Passed:($cumulativeUpdates.Count -gt 0) -Details ("Installed cumulative-update packages: {0}" -f $cumulativeUpdates.Count)
foreach($file in @(
    'Windows\System32\wuaueng.dll',
    'Windows\System32\UsoClient.exe',
    'Windows\servicing\TrustedInstaller.exe'
)){
    Add-REARequirementCheck -Name ("WindowsUpdate.File.{0}" -f $file) -Passed:(Test-REARequiredFile -RelativePath $file) -Details $file
}

# TiWorker is versioned inside the component store's servicing-stack component,
# not guaranteed to have a flat Windows\System32 copy.
$tiWorkerPaths=New-Object System.Collections.Generic.List[string]
$tiWorkerScanErrors=New-Object System.Collections.Generic.List[string]
$winSxSPath=Join-Path $MountPath 'Windows\WinSxS'
try {
    $servicingStackDirectories=@(
        Get-ChildItem -LiteralPath $winSxSPath -Directory -Force -ErrorAction Stop |
            Where-Object { $_.Name -match '(?i)^(?:amd64|wow64|arm64)_microsoft-windows-servicingstack_' }
    )
    foreach($componentDirectory in $servicingStackDirectories){
        $candidate=Join-Path $componentDirectory.FullName 'TiWorker.exe'
        if(Test-Path -LiteralPath $candidate -PathType Leaf){
            $tiWorkerPaths.Add($candidate.Substring($MountPath.Length).TrimStart([char[]]@([char]92,[char]47)))
        }
    }
} catch {
    $tiWorkerScanErrors.Add($_.Exception.Message)
}
$tiWorkerDetails=("Servicing-stack TiWorker.exe files: {0}; paths: {1}; scan errors: {2}" -f
    $tiWorkerPaths.Count,(@($tiWorkerPaths.ToArray()) -join ', '),(@($tiWorkerScanErrors.ToArray()) -join ' | '))
Add-REARequirementCheck -Name 'WindowsUpdate.TiWorker' -Passed:($tiWorkerPaths.Count -gt 0) -Details $tiWorkerDetails

# Store, AppX deployment and WinGet are a single mandatory functional group.
$provisionedApps=if($ProvisionedAppProvider){@(& $ProvisionedAppProvider $MountPath)}else{@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)}
foreach($requiredApp in @('Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.DesktopAppInstaller')){
    $found=@($provisionedApps | Where-Object {[string]$_.DisplayName -eq $requiredApp})
    Add-REARequirementCheck -Name ("Store.Appx.{0}" -f $requiredApp) -Passed:($found.Count -gt 0) -Details ("Provisioned package count: {0}" -f $found.Count)
}

# WebView2 requires both its installed optional capability (when exposed by DISM)
# and an actual runtime executable. The inventory understands WOF reparse files.
$capabilities=if($CapabilityProvider){@(& $CapabilityProvider $MountPath)}else{@(Get-WindowsCapability -Path $MountPath -Name '*' -ErrorAction Stop)}
$webViewCapability=@($capabilities | Where-Object {
    [string]$_.Name -match '(?i)^Edge\.Webview2\.Platform' -and [string]$_.State -eq 'Installed'
})
$webViewExecutables=@()
if($ComponentInventory -and $ComponentInventory.WebView2RuntimeInventory){
    $webViewExecutables=@($ComponentInventory.WebView2RuntimeInventory.RuntimeExecutables)
}
Add-REARequirementCheck -Name 'WebView2.Capability' -Passed:($webViewCapability.Count -gt 0) -Details ("Installed WebView2 platform capabilities: {0}" -f $webViewCapability.Count)
$webViewProbeDetails=@()
if($ComponentInventory -and $ComponentInventory.WebView2RuntimeInventory){
    $webViewProbeDetails=@($ComponentInventory.WebView2RuntimeInventory.RootProbes | ForEach-Object {
        "{0}: Exists={1}; Status={2}; VersionFolders={3}; RuntimeExecutables={4}; ReparsePoints={5}; Errors={6}" -f
            $_.RelativePath,$_.Exists,$_.Status,$_.DirectoriesSeen,$_.RuntimeExecutables.Count,$_.ReparsePointPaths.Count,
            (@($_.Errors | ForEach-Object {$_.Message}) -join ' | ')
    })
}
Add-REARequirementCheck -Name 'WebView2.RuntimeExecutable' -Passed:($webViewExecutables.Count -gt 0) -Details ("Confirmed msedgewebview2.exe executables: {0}; probes: {1}" -f $webViewExecutables.Count,($webViewProbeDetails -join ' || '))

# Firmware/security support is not forced on or disabled offline. Preserve the
# OS code-integrity, secure-kernel and TPM plumbing and the UEFI boot manager.
foreach($file in @(
    'Windows\System32\ci.dll',
    'Windows\System32\SecureKernel.exe',
    'Windows\System32\tbs.dll',
    'Windows\System32\drivers\tpm.sys'
)){
    Add-REARequirementCheck -Name ("VBS-HVCI-TPM.File.{0}" -f $file) -Passed:(Test-REARequiredFile -RelativePath $file) -Details $file
}
# Verify the Windows image's actual UEFI boot manager and the EFI boot image
# consumed by the builder's oscdimg -bootdata entry. efisys.bin contains the
# EFI startup files; loose copies beside it are not a required ISO layout contract.
$windowsBootManager=Join-Path $MountPath 'Windows\Boot\EFI\bootmgfw.efi'
$efiBootImage=Join-Path $MediaRoot 'efi\Microsoft\Boot\efisys.bin'
Add-REARequirementCheck -Name 'SecureBoot.WindowsUEFIBootManager' -Passed:(Test-Path -LiteralPath $windowsBootManager -PathType Leaf) -Details 'Windows\Boot\EFI\bootmgfw.efi'
$efiBootImageExists=(Test-Path -LiteralPath $efiBootImage -PathType Leaf)
$efiBootImageBytes=[int64]0
if($efiBootImageExists){$efiBootImageBytes=[int64](Get-Item -LiteralPath $efiBootImage -ErrorAction Stop).Length}
Add-REARequirementCheck -Name 'SecureBoot.UEFIInstallBootImage' -Passed:($efiBootImageExists -and $efiBootImageBytes -gt 0) -Details ("efi\Microsoft\Boot\efisys.bin present={0}; bytes={1}" -f $efiBootImageExists,$efiBootImageBytes)

# WMI, core networking, Wi-Fi, audio and Bluetooth binaries.
foreach($file in @(
    'Windows\System32\wbem\winmgmt.exe',
    'Windows\System32\wbem\cimwin32.dll',
    'Windows\System32\drivers\tcpip.sys',
    'Windows\System32\drivers\ndis.sys',
    'Windows\System32\wlanext.exe',
    'Windows\System32\audiodg.exe',
    'Windows\System32\drivers\portcls.sys',
    'Windows\System32\drivers\bthport.sys'
)){
    Add-REARequirementCheck -Name ("Platform.File.{0}" -f $file) -Passed:(Test-REARequiredFile -RelativePath $file) -Details $file
}

# Inspect offline SYSTEM service entries in every boot-selectable control set.
$systemHive=Join-Path $MountPath 'Windows\System32\Config\SYSTEM'
if(-not (Test-Path -LiteralPath $systemHive -PathType Leaf)){
    throw "Offline SYSTEM hive is missing; mandatory service validation cannot run: $systemHive"
}
$hiveAlias='REARequiredSystem_'+[guid]::NewGuid().ToString('N')
$hiveKey='HKLM\'+$hiveAlias
$registryRoot="Registry::HKEY_LOCAL_MACHINE\$hiveAlias"
$loaded=$false
$requiredServices=@(
    'wuauserv','UsoSvc','BITS','CryptSvc','TrustedInstaller','WaaSMedicSvc',
    'AppXSvc','ClipSVC','InstallService','StateRepository',
    'Winmgmt','Dhcp','NlaSvc','WlanSvc','AudioSrv','AudioEndpointBuilder','BthServ'
)
if($EnableDefender){$requiredServices+='WinDefend'}
try {
    $loadOutput=@(& reg.exe load $hiveKey $systemHive 2>&1)
    if($LASTEXITCODE -ne 0){
        throw ("Could not load the offline SYSTEM hive for mandatory validation: {0}" -f (($loadOutput | ForEach-Object {[string]$_}) -join ' '))
    }
    $loaded=$true
    $select=Get-ItemProperty -LiteralPath (Join-Path $registryRoot 'Select') -ErrorAction Stop
    $controlSets=@(@($select.Default,$select.Current,$select.LastKnownGood) | Where-Object {$_ -gt 0} | Sort-Object -Unique)
    foreach($service in ($requiredServices | Select-Object -Unique)){
        foreach($controlSetNumber in $controlSets){
            $controlSet='ControlSet{0:D3}' -f [int]$controlSetNumber
            $serviceKey=Join-Path $registryRoot ("{0}\Services\{1}" -f $controlSet,$service)
            $serviceExists=Test-Path -LiteralPath $serviceKey
            $startValue=$null
            if($serviceExists){
                $serviceProperties=Get-ItemProperty -LiteralPath $serviceKey -ErrorAction Stop
                if($null -ne $serviceProperties.Start){$startValue=[int]$serviceProperties.Start}
            }
            $passed=($serviceExists -and $null -ne $startValue -and $startValue -ne 4)
            Add-REARequirementCheck -Name ("Service.{0}.{1}" -f $controlSet,$service) -Passed:$passed -Details ("Exists={0}; Start={1}; Start=4 means Disabled." -f $serviceExists,$startValue)
        }
    }
} finally {
    if($loaded){
        [gc]::Collect()
        [gc]::WaitForPendingFinalizers()
        $unloadOutput=@(& reg.exe unload $hiveKey 2>&1)
        if($LASTEXITCODE -ne 0){
            throw ("Could not unload offline SYSTEM hive after mandatory validation: {0}" -f (($unloadOutput | ForEach-Object {[string]$_}) -join ' '))
        }
    }
}

$failedCount=$failures.Count
$summary=[pscustomobject]@{
    Status=$(if($failedCount -eq 0){'Passed'}else{'Failed'})
    CheckedAt=(Get-Date).ToString('o')
    EnableDefender=[bool]$EnableDefender
    ServicingStackPackageCount=[int]$servicingStack.Count
    InstalledCumulativeUpdatePackageCount=[int]$cumulativeUpdates.Count
    StorePackages=@($provisionedApps | Where-Object {
        [string]$_.DisplayName -in @('Microsoft.WindowsStore','Microsoft.StorePurchaseApp','Microsoft.DesktopAppInstaller')
    } | ForEach-Object DisplayName)
    WebView2RuntimeExecutables=@($webViewExecutables)
    Checks=@($checks.ToArray())
    Failures=@($failures.ToArray())
    FirmwareRuntimeValidation='PendingPostInstall'
}
if($failedCount -gt 0){
    $failureText=($failures | ForEach-Object {" - $_"}) -join [Environment]::NewLine
    throw ("Mandatory REA component validation failed ({0} checks):{1}{2}" -f $failedCount,[Environment]::NewLine,$failureText)
}
$summary
