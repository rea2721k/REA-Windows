[CmdletBinding()]
param()

$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){throw 'Mandatory offline requirements test must run on Windows.'}

Import-Module Dism -ErrorAction Stop
$repoRoot=Split-Path -Parent $PSScriptRoot
$validator=Join-Path $repoRoot 'scripts\Test-REAOfflineRequirements.ps1'
if(-not (Test-Path -LiteralPath $validator -PathType Leaf)){throw "Offline requirements validator is missing: $validator"}

$testRoot=Join-Path $env:RUNNER_TEMP ("rea-offline-requirements-{0}" -f $PID)
$mount=Join-Path $testRoot 'Mount'
$media=Join-Path $testRoot 'Media'
$systemConfig=Join-Path $mount 'Windows\System32\Config'
New-Item -ItemType Directory -Path $systemConfig -Force | Out-Null
New-Item -ItemType Directory -Path $media -Force | Out-Null

$requiredFiles=@(
    'Windows\System32\wuaueng.dll',
    'Windows\System32\UsoClient.exe',
    'Windows\System32\TiWorker.exe',
    'Windows\servicing\TrustedInstaller.exe',
    'Windows\System32\ci.dll',
    'Windows\System32\SecureKernel.exe',
    'Windows\System32\tbs.dll',
    'Windows\System32\drivers\tpm.sys',
    'Windows\System32\wbem\winmgmt.exe',
    'Windows\System32\wbem\cimwin32.dll',
    'Windows\System32\drivers\tcpip.sys',
    'Windows\System32\drivers\ndis.sys',
    'Windows\System32\wlanext.exe',
    'Windows\System32\audiodg.exe',
    'Windows\System32\drivers\portcls.sys',
    'Windows\System32\drivers\bthport.sys'
)
foreach($relative in $requiredFiles){
    $path=Join-Path $mount $relative
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    Set-Content -LiteralPath $path -Value 'mandatory component fixture' -Encoding ASCII
}
$runtime=Join-Path $mount 'Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.0.0\msedgewebview2.exe'
New-Item -ItemType Directory -Path (Split-Path -Parent $runtime) -Force | Out-Null
Set-Content -LiteralPath $runtime -Value 'runtime fixture' -Encoding ASCII
$efi1=Join-Path $media 'efi\Microsoft\Boot\bootmgfw.efi'
$efi2=Join-Path $media 'efi\Boot\bootx64.efi'
New-Item -ItemType Directory -Path (Split-Path -Parent $efi1) -Force | Out-Null
New-Item -ItemType Directory -Path (Split-Path -Parent $efi2) -Force | Out-Null
Set-Content -LiteralPath $efi1 -Value 'UEFI boot fixture' -Encoding ASCII
Set-Content -LiteralPath $efi2 -Value 'UEFI boot fixture' -Encoding ASCII

# Build an isolated copy of the runner SYSTEM hive and create deterministic,
# non-disabled service entries in every boot-selectable control set.
$sourceSystemHive=Join-Path $env:SystemRoot 'System32\Config\SYSTEM'
$systemHive=Join-Path $systemConfig 'SYSTEM'
$saveOutput=@(& reg.exe save 'HKLM\SYSTEM' $systemHive /y 2>&1)
if($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $systemHive -PathType Leaf)){
    throw ("Could not snapshot the live SYSTEM hive with reg.exe save: {0}" -f (($saveOutput | ForEach-Object {[string]$_}) -join ' '))
}
$hiveAlias='REAOfflineFixture_'+[guid]::NewGuid().ToString('N')
$hiveKey='HKLM\'+$hiveAlias
$load=@(& reg.exe load $hiveKey $systemHive 2>&1)
if($LASTEXITCODE -ne 0){throw ("Could not load copied SYSTEM hive: {0}" -f (($load | ForEach-Object {[string]$_}) -join ' '))}
try {
    # Use a synthetic control set in the disposable hive. Some live Windows
    # services (notably TrustedInstaller) have protected ACLs even for an
    # Administrator. The fixture must test the validator, not those ACLs.
    $selectKey=$hiveKey+'\Select'
    foreach($selectName in @('Default','Current','LastKnownGood')){
        $null=& reg.exe add $selectKey /v $selectName /t REG_DWORD /d 999 /f 2>&1
        if($LASTEXITCODE -ne 0){throw "Could not select synthetic control set for $selectName."}
    }
    $controlSet='ControlSet999'
    $services=@(
        'wuauserv','UsoSvc','BITS','CryptSvc','TrustedInstaller','WaaSMedicSvc',
        'AppXSvc','ClipSVC','InstallService','StateRepository','Winmgmt',
        'Dhcp','NlaSvc','WlanSvc','AudioSrv','AudioEndpointBuilder','BthServ','WinDefend'
    )
    foreach($service in $services){
        $keyPath=Join-Path $hiveKey ("{0}\Services\{1}" -f $controlSet,$service)
        $null=& reg.exe add $keyPath /v Start /t REG_DWORD /d 3 /f 2>&1
        if($LASTEXITCODE -ne 0){throw "Could not create synthetic test service key: $keyPath"}
    }
} finally {
    [gc]::Collect();[gc]::WaitForPendingFinalizers()
    $null=& reg.exe unload $hiveKey 2>&1
    if($LASTEXITCODE -ne 0){throw 'Could not unload the fixture SYSTEM hive after setup.'}
}

$mockPackageContext=[pscustomobject]@{
    Items=@(
        [pscustomobject]@{PackageName='Package_for_ServicingStack_10248~amd64~~26100.10248.1.15';PackageState='Installed'},
        [pscustomobject]@{PackageName='Package_for_RollupFix~amd64~~26100.10251.1.1';PackageState='Installed'}
    )
}
$windowsPackageProvider={ param($Path) @($mockPackageContext.Items) }.GetNewClosure()
$provisionedAppProvider={
    param($Path)
    @(
        [pscustomobject]@{DisplayName='Microsoft.WindowsStore'},
        [pscustomobject]@{DisplayName='Microsoft.StorePurchaseApp'},
        [pscustomobject]@{DisplayName='Microsoft.DesktopAppInstaller'}
    )
}
$capabilityProvider={ param($Path) @([pscustomobject]@{Name='Edge.Webview2.Platform~~~~0.0.1.0';State='Installed'}) }
$inventory=[pscustomobject]@{
    WebView2RuntimeInventory=[pscustomobject]@{
        RuntimeExecutables=@([pscustomobject]@{RelativePath='Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.0.0\msedgewebview2.exe'})
    }
}

try {
    $result=& $validator -MountPath $mount -MediaRoot $media -ComponentInventory $inventory -EnableDefender:$true -WindowsPackageProvider $windowsPackageProvider -ProvisionedAppProvider $provisionedAppProvider -CapabilityProvider $capabilityProvider
    if($result.Status -ne 'Passed'){throw 'Mandatory offline validator did not return Passed.'}
    if($result.Checks.Count -lt 30){throw "Expected a comprehensive mandatory check set; found $($result.Checks.Count)."}

    # Negative test: an image without an installed cumulative update must be rejected.
    $mockPackageContext.Items=@([pscustomobject]@{PackageName='Package_for_ServicingStack_10248~amd64~~26100.10248.1.15';PackageState='Installed'})
    $negativeFailed=$false
    try {
        & $validator -MountPath $mount -MediaRoot $media -ComponentInventory $inventory -EnableDefender:$true -WindowsPackageProvider $windowsPackageProvider -ProvisionedAppProvider $provisionedAppProvider -CapabilityProvider $capabilityProvider | Out-Null
    } catch {
        $negativeFailed=$true
        if($_.Exception.Message -notmatch 'WindowsUpdate.CumulativeUpdate'){
            throw "Cumulative-update failure was not reported as a mandatory gate: $($_.Exception.Message)"
        }
    }
    if(-not $negativeFailed){throw 'Mandatory validator accepted an image without an installed cumulative update.'}

    Write-Host 'Mandatory offline component requirements test passed.' -ForegroundColor Green
    Write-Host 'Verified CBS/SSU/LCU, Store/AppX, WebView2, VBS/HVCI/TPM/UEFI/WMI, network/Wi-Fi/audio/Bluetooth and non-disabled service control sets.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
