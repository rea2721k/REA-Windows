[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
    [string]$MountPath,
    [string]$InventoryScript=(Join-Path $PSScriptRoot 'Get-REAComponentInventory.ps1'),
    [switch]$DefenderEnabled
)

$ErrorActionPreference='Stop'
foreach($commandName in @('Get-WindowsPackage','Get-AppxProvisionedPackage','Get-WindowsDriver')){
    if(-not (Get-Command $commandName -ErrorAction SilentlyContinue)){
        throw "Required-image validation cmdlet is unavailable: $commandName"
    }
}

$packages=@(Get-WindowsPackage -Path $MountPath -ErrorAction Stop)
$installedPackages=@($packages | Where-Object { [string]$_.PackageState -eq 'Installed' })
$provisionedApps=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
$drivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)

$checks=New-Object System.Collections.Generic.List[object]
$failures=New-Object System.Collections.Generic.List[string]
function Add-REARequiredCheck {
    param([string]$Name,[bool]$Passed,[string]$Evidence)
    $checks.Add([pscustomobject]@{Name=$Name;Passed=$Passed;Evidence=$Evidence})
    if(-not $Passed){$failures.Add("$Name : $Evidence")}
}
function Test-REAFile {
    param([string]$RelativePath)
    return (Test-Path -LiteralPath (Join-Path $MountPath $RelativePath) -PathType Leaf)
}
function Add-REAFileCheck {
    param([string]$Name,[string[]]$Paths,[int]$Minimum=1)
    $present=@($Paths | Where-Object {Test-REAFile $_})
    Add-REARequiredCheck -Name $Name -Passed:($present.Count -ge $Minimum) -Evidence=("present {0}/{1}: {2}" -f $present.Count,$Paths.Count,($present -join ', '))
}

$servicingStack=@($installedPackages | Where-Object { [string]$_.PackageName -match '(?i)Package_for_ServicingStack' })
$cumulativeUpdate=@($installedPackages | Where-Object { [string]$_.PackageName -match '(?i)Package_for_RollupFix' })
Add-REARequiredCheck -Name 'Windows Update servicing stack' -Passed:($servicingStack.Count -gt 0) -Evidence=("Installed SSU packages: {0}" -f (($servicingStack | ForEach-Object PackageName) -join '; '))
Add-REARequiredCheck -Name 'Windows Update cumulative update' -Passed:($cumulativeUpdate.Count -gt 0) -Evidence=("Installed LCU packages: {0}" -f (($cumulativeUpdate | ForEach-Object PackageName) -join '; '))

$store=@($provisionedApps | Where-Object { [string]$_.DisplayName -eq 'Microsoft.WindowsStore' })
$appInstaller=@($provisionedApps | Where-Object { [string]$_.DisplayName -eq 'Microsoft.DesktopAppInstaller' })
Add-REARequiredCheck -Name 'Microsoft Store provisioned package' -Passed:($store.Count -gt 0) -Evidence=("Microsoft.WindowsStore count: {0}" -f $store.Count)
Add-REARequiredCheck -Name 'App Installer provisioned package' -Passed:($appInstaller.Count -gt 0) -Evidence=("Microsoft.DesktopAppInstaller count: {0}" -f $appInstaller.Count)

Add-REAFileCheck -Name 'AppX deployment infrastructure' -Paths @(
    'Windows\System32\AppXSvc.dll',
    'Windows\System32\AppxDeploymentClient.dll',
    'Windows\System32\AppxPackaging.dll'
) -Minimum 2
Add-REAFileCheck -Name 'Windows Update client' -Paths @(
    'Windows\System32\wuaueng.dll',
    'Windows\System32\UsoSvc.exe'
) -Minimum 2
Add-REAFileCheck -Name 'WMI provider' -Paths @(
    'Windows\System32\wbem\WmiPrvSE.exe'
)
Add-REAFileCheck -Name 'Code Integrity / HVCI foundation' -Paths @(
    'Windows\System32\CodeIntegrity\ci.dll',
    'Windows\System32\ci.dll'
)
Add-REAFileCheck -Name 'VBS hypervisor support' -Paths @(
    'Windows\System32\hvax64.exe',
    'Windows\System32\hvix64.exe'
)
Add-REAFileCheck -Name 'TPM support' -Paths @(
    'Windows\System32\drivers\tpm.sys',
    'Windows\System32\tbs.dll'
) -Minimum 2
Add-REAFileCheck -Name 'Secure Boot loader support' -Paths @(
    'Windows\System32\winload.efi',
    'Windows\Boot\EFI\bootmgfw.efi'
) -Minimum 1
Add-REAFileCheck -Name 'Network and Wi-Fi stack' -Paths @(
    'Windows\System32\drivers\ndis.sys',
    'Windows\System32\drivers\tcpip.sys',
    'Windows\System32\wlanapi.dll'
) -Minimum 3
Add-REAFileCheck -Name 'Audio stack' -Paths @(
    'Windows\System32\drivers\portcls.sys',
    'Windows\System32\drivers\ks.sys',
    'Windows\System32\audiosrv.dll'
) -Minimum 3
Add-REAFileCheck -Name 'Bluetooth stack' -Paths @(
    'Windows\System32\drivers\bthport.sys'
)

foreach($class in @('Net','MEDIA','Bluetooth')){
    $classDrivers=@($drivers | Where-Object { [string]$_.ClassName -eq $class })
    Add-REARequiredCheck -Name ("Inbox driver class: {0}" -f $class) -Passed:($classDrivers.Count -gt 0) -Evidence=("driver packages: {0}" -f $classDrivers.Count)
}

if(-not (Test-Path -LiteralPath $InventoryScript -PathType Leaf)){
    throw "Component inventory helper is missing: $InventoryScript"
}
$inventory=& $InventoryScript -MountPath $MountPath -Phase 'AfterCleanup'
$webView2Count=[int]$inventory.Summary.WebView2RuntimeExecutableCount
Add-REARequiredCheck -Name 'Standalone WebView2 runtime' -Passed:([bool]$inventory.Summary.WebView2RuntimeConfirmed -and $webView2Count -gt 0) -Evidence=("confirmed={0}; executable count={1}" -f $inventory.Summary.WebView2RuntimeConfirmed,$webView2Count)

if($DefenderEnabled){
    Add-REAFileCheck -Name 'Microsoft Defender engine' -Paths @(
        'Program Files\Windows Defender\MsMpEng.exe',
        'Windows\System32\MpClient.dll'
    ) -Minimum 1
}

$report=[pscustomobject]@{
    Status=$(if($failures.Count -eq 0){'Passed'}else{'Failed'})
    CheckedAt=(Get-Date).ToString('o')
    RequiredChecks=@($checks.ToArray())
    Failures=@($failures.ToArray())
    ServicingStackPackages=@($servicingStack | ForEach-Object {[string]$_.PackageName})
    CumulativeUpdatePackages=@($cumulativeUpdate | ForEach-Object {[string]$_.PackageName})
    WebView2RuntimeExecutableCount=$webView2Count
    DriverClassCounts=[ordered]@{
        Net=@($drivers | Where-Object ClassName -eq 'Net').Count
        MEDIA=@($drivers | Where-Object ClassName -eq 'MEDIA').Count
        Bluetooth=@($drivers | Where-Object ClassName -eq 'Bluetooth').Count
    }
}
if($failures.Count -gt 0){
    $failureText=$failures -join [Environment]::NewLine
    throw ("REA mandatory-component validation failed; refusing to publish the image." + [Environment]::NewLine + $failureText)
}
$report
