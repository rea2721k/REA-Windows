[CmdletBinding()]
param()

$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){
    throw 'The OneDrive offline removal test must run on Windows.'
}

$repoRoot=Split-Path -Parent $PSScriptRoot
$helperPath=Join-Path $repoRoot 'scripts\Remove-REAOfflineBootstrapper.ps1'
if(-not (Test-Path -LiteralPath $helperPath -PathType Leaf)){
    throw "OneDrive offline removal helper is missing: $helperPath"
}

$testRoot=Join-Path $env:RUNNER_TEMP ("rea-onedrive-payload-test-{0}" -f $PID)
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
$icaclsExe=Join-Path $env:SystemRoot 'System32\icacls.exe'

function Invoke-TestIcacls {
    param([Parameter(Mandatory=$true)][string[]]$Arguments)
    $output=@(& $icaclsExe @Arguments 2>&1)
    $exitCode=[int]$LASTEXITCODE
    if($exitCode -ne 0){
        throw ("icacls test fixture setup failed (exit {0}): {1}" -f $exitCode,(($output | ForEach-Object {[string]$_}) -join ' '))
    }
}

try {
    # The first file deliberately denies Administrators delete rights. The helper
    # must take ownership, reset only this file's ACL, grant temporary file-level
    # Administrators access, and remove the exact allow-listed payload.
    $system32=Join-Path $testRoot 'Windows\System32'
    New-Item -ItemType Directory -Path $system32 -Force | Out-Null
    $protectedFile=Join-Path $system32 'OneDriveSetup.exe'
    Set-Content -LiteralPath $protectedFile -Value 'protected-onedrive-bootstrapper' -Encoding ASCII

    Invoke-TestIcacls -Arguments @($system32,'/deny','*S-1-5-32-544:(DC)','/C')
    Invoke-TestIcacls -Arguments @($protectedFile,'/deny','*S-1-5-32-544:(D)','/C')

    $initialDeleteWasDenied=$false
    try {
        Remove-Item -LiteralPath $protectedFile -Force -ErrorAction Stop
    } catch {
        $initialDeleteWasDenied=$true
    }
    if(-not $initialDeleteWasDenied){
        throw 'Test fixture did not reproduce the protected-file delete denial.'
    }

    $protectedResult=& $helperPath -MountPath $testRoot -Path $protectedFile
    if(-not $protectedResult.Removed -or -not $protectedResult.ACLRecoveryApplied){
        throw 'Protected OneDrive file was not removed through the expected ACL recovery path.'
    }
    if(Test-Path -LiteralPath $protectedFile){
        throw 'Protected OneDrive bootstrapper still exists after ACL recovery.'
    }

    # The second allow-listed path should delete normally without ACL changes.
    $syswow64=Join-Path $testRoot 'Windows\SysWOW64'
    New-Item -ItemType Directory -Path $syswow64 -Force | Out-Null
    $normalFile=Join-Path $syswow64 'OneDriveSetup.exe'
    Set-Content -LiteralPath $normalFile -Value 'normal-onedrive-bootstrapper' -Encoding ASCII
    $normalResult=& $helperPath -MountPath $testRoot -Path $normalFile
    if(-not $normalResult.Removed -or $normalResult.ACLRecoveryApplied){
        throw 'Normal OneDrive file should be removed without ACL recovery.'
    }
    if(Test-Path -LiteralPath $normalFile){throw 'Normal OneDrive bootstrapper still exists.'}

    # The helper must not remove files outside the mounted image or outside the
    # exact System32/SysWOW64 OneDriveSetup.exe allow-list.
    $outsideFile=Join-Path $testRoot 'outside.txt'
    Set-Content -LiteralPath $outsideFile -Value 'must-remain' -Encoding ASCII
    $outsideRejected=$false
    try {
        & $helperPath -MountPath $testRoot -Path $outsideFile | Out-Null
    } catch {
        $outsideRejected=$true
    }
    if(-not $outsideRejected -or -not (Test-Path -LiteralPath $outsideFile -PathType Leaf)){
        throw 'OneDrive helper did not reject an out-of-allow-list file.'
    }

    Write-Host 'Offline OneDrive bootstrapper removal test passed.' -ForegroundColor Green
    Write-Host 'Verified: protected ACL recovery, normal deletion, and strict path allow-list.'
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
