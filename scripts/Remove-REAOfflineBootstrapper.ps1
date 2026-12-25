[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
    [string]$MountPath,
    [Parameter(Mandatory=$true)]
    [string]$Path
)

$ErrorActionPreference='Stop'
$mountRoot=[IO.Path]::GetFullPath($MountPath).TrimEnd([char]92)
$mountPrefix=$mountRoot+[IO.Path]::DirectorySeparatorChar
$targetFullPath=[IO.Path]::GetFullPath($Path)

if(-not $targetFullPath.StartsWith($mountPrefix,[StringComparison]::OrdinalIgnoreCase)){
    throw "OneDrive bootstrapper target is outside the mounted image: $targetFullPath"
}
$relativePath=$targetFullPath.Substring($mountPrefix.Length).Replace('/','\')
$allowedRelativePaths=@(
    'Windows\System32\OneDriveSetup.exe',
    'Windows\SysWOW64\OneDriveSetup.exe'
)
if($allowedRelativePaths -notcontains $relativePath){
    throw "OneDrive bootstrapper target is outside the exact allow-list: $relativePath"
}

$item=Get-Item -LiteralPath $targetFullPath -Force -ErrorAction Stop
if($item.PSIsContainer){throw "OneDrive bootstrapper target unexpectedly resolved to a directory: $targetFullPath"}
if(($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
    throw "Refusing to remove a reparse-point OneDrive bootstrapper: $relativePath"
}

$aclRecoveryApplied=$false
try {
    Remove-Item -LiteralPath $targetFullPath -Force -ErrorAction Stop
} catch {
    $initialRemoveError=$_.Exception.Message
    if(Test-Path -LiteralPath $targetFullPath -PathType Leaf){
        # System image bootstrapper files can be owned by TrustedInstaller and grant
        # Administrators read/execute only. Recover rights on this exact, allow-listed
        # offline file; never change the parent directory or broad system ACLs.
        $takeownExe=Join-Path $env:SystemRoot 'System32\takeown.exe'
        $icaclsExe=Join-Path $env:SystemRoot 'System32\icacls.exe'
        if(-not (Test-Path -LiteralPath $takeownExe -PathType Leaf)){
            throw "Delete access was denied and takeown.exe is unavailable. Original error: $initialRemoveError"
        }
        if(-not (Test-Path -LiteralPath $icaclsExe -PathType Leaf)){
            throw "Delete access was denied and icacls.exe is unavailable. Original error: $initialRemoveError"
        }

        Write-Warning "Standard deletion was denied for $relativePath. Taking ownership and repairing ACL on this file only."
        $takeownOutput=@(& $takeownExe /F $targetFullPath /A 2>&1)
        $takeownExitCode=[int]$LASTEXITCODE
        if($takeownExitCode -ne 0){
            $takeownText=($takeownOutput | ForEach-Object {[string]$_}) -join ' '
            throw "Could not take ownership of $relativePath (exit $takeownExitCode). Output: $takeownText. Original delete error: $initialRemoveError"
        }

        $resetOutput=@(& $icaclsExe $targetFullPath /reset /C 2>&1)
        $resetExitCode=[int]$LASTEXITCODE
        if($resetExitCode -ne 0){
            $resetText=($resetOutput | ForEach-Object {[string]$_}) -join ' '
            throw "Could not reset the ACL on $relativePath (exit $resetExitCode). Output: $resetText. Original delete error: $initialRemoveError"
        }

        $grantOutput=@(& $icaclsExe $targetFullPath /grant '*S-1-5-32-544:F' /C 2>&1)
        $grantExitCode=[int]$LASTEXITCODE
        if($grantExitCode -ne 0){
            $grantText=($grantOutput | ForEach-Object {[string]$_}) -join ' '
            throw "Could not grant temporary Administrators access to $relativePath (exit $grantExitCode). Output: $grantText. Original delete error: $initialRemoveError"
        }

        Remove-Item -LiteralPath $targetFullPath -Force -ErrorAction Stop
        $aclRecoveryApplied=$true
    }
}

if(Test-Path -LiteralPath $targetFullPath){
    throw "OneDrive bootstrapper file still exists after cleanup: $relativePath"
}

[pscustomobject]@{
    RelativePath=$relativePath
    Removed=$true
    ACLRecoveryApplied=[bool]$aclRecoveryApplied
}
