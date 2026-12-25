[CmdletBinding()]
param()

$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){
    throw 'The component inventory integration test must run on Windows.'
}

# Mock DISM cmdlets to exercise the real inventory script against an isolated filesystem.
function Get-AppxProvisionedPackage {
    param([string]$Path)
    @()
}
function Get-WindowsCapability {
    param([string]$Path,[string]$Name)
    @([pscustomobject]@{Name='Edge.Webview2.Platform~~~~';State='Installed'})
}
function Get-WindowsOptionalFeature {
    param([string]$Path,[string]$FeatureName)
    @()
}
function Get-WindowsPackage {
    param([string]$Path)
    @([pscustomobject]@{
        PackageName='Microsoft-Windows-EdgeWebView-Package'
        PackageState='Installed'
        ReleaseType='Feature Pack'
    })
}
function Get-WindowsDriver {
    param([string]$Path,[switch]$All)
    @()
}

$repoRoot=Split-Path -Parent $PSScriptRoot
$inventoryPath=Join-Path $repoRoot 'scripts\Get-REAComponentInventory.ps1'
if(-not (Test-Path -LiteralPath $inventoryPath -PathType Leaf)){
    throw "Component inventory helper is missing: $inventoryPath"
}

$testRoot=Join-Path $env:RUNNER_TEMP ("rea-component-inventory-{0}" -f $PID)
$mountRoot=Join-Path $testRoot 'Mount'
$runtimeRoot=Join-Path $mountRoot 'Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.61'
$runtimeExe=Join-Path $runtimeRoot 'msedgewebview2.exe'
New-Item -ItemType Directory -Path (Join-Path $mountRoot 'Windows\WinSxS') -Force | Out-Null
New-Item -ItemType Directory -Path (Join-Path $mountRoot 'Windows\SystemApps') -Force | Out-Null
New-Item -ItemType Directory -Path $runtimeRoot -Force | Out-Null
Set-Content -LiteralPath $runtimeExe -Value 'synthetic WebView2 executable fixture' -Encoding ASCII

try {
    $inventory=& $inventoryPath -MountPath $mountRoot -Phase 'BeforeCleanup'
    if(-not $inventory.Summary.WebView2RuntimeConfirmed){
        throw 'WebView2 runtime probe did not confirm the synthetic executable.'
    }
    if([int]$inventory.Summary.WebView2RuntimeExecutableCount -ne 1){
        throw "Expected one WebView2 executable; found $($inventory.Summary.WebView2RuntimeExecutableCount)."
    }
    if($inventory.WebView2RuntimeInventory.RuntimeExecutables[0].RelativePath -ne 'Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.61\msedgewebview2.exe'){
        throw "WebView2 executable relative path was not normalized: $($inventory.WebView2RuntimeInventory.RuntimeExecutables[0].RelativePath)"
    }
    if($inventory.WebView2Capabilities.Count -ne 1 -or $inventory.WebView2Capabilities[0].State -ne 'Installed'){
        throw 'WebView2 capability relationship was not recorded.'
    }
    if($inventory.WebView2RelatedInstalledPackages.Count -ne 1){
        throw 'WebView2-related CBS package identity was not recorded.'
    }

    Remove-Item -LiteralPath $runtimeExe -Force
    $missingInventory=& $inventoryPath -MountPath $mountRoot -Phase 'AfterCleanup'
    if($missingInventory.Summary.WebView2RuntimeConfirmed){
        throw 'WebView2 executable probe incorrectly reported a missing executable as confirmed.'
    }
    if($missingInventory.Summary.WebView2RuntimeExecutableCount -ne 0){
        throw 'Missing WebView2 executable was counted as present.'
    }

    Write-Host 'Offline component inventory test passed.' -ForegroundColor Green
    Write-Host 'Verified WebView2 executable path/version inventory, capability/CBS relationship, and missing-executable result.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
