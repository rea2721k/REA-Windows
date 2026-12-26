[CmdletBinding()]
param(
    [string]$WorkspacePath = '',
    [string]$BuildRoot = (Join-Path $env:USERPROFILE 'REA-Build')
)

$ErrorActionPreference='Stop'
Import-Module Dism -ErrorAction Stop
. (Join-Path $PSScriptRoot 'Get-REAReparseInfo.ps1')

$lines=New-Object System.Collections.Generic.List[string]
function Add-DiagnosticLine {
    param([string]$Value)
    $lines.Add($Value)
}

$work=$null
if(-not [string]::IsNullOrWhiteSpace($WorkspacePath)){
    $work=Get-Item -LiteralPath $WorkspacePath -ErrorAction Stop
} else {
    if(-not (Test-Path -LiteralPath $BuildRoot -PathType Container)){
        throw "REA build root was not found: $BuildRoot"
    }
    $candidates=@(
        Get-ChildItem -LiteralPath $BuildRoot -Directory -Filter 'REA-Build-*' -Force |
            Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'install.wim') -PathType Leaf } |
            Sort-Object LastWriteTime -Descending
    )
    if($candidates.Count -eq 0){
        throw "No retained failed-build install.wim was found under: $BuildRoot"
    }
    $work=$candidates[0]
}
$wim=Join-Path $work.FullName 'install.wim'
if(-not (Test-Path -LiteralPath $wim -PathType Leaf)){
    throw "Working WIM was not found: $wim"
}

$workMarkerPath=Join-Path $work.FullName '.rea-build-work.json'
$sourcePrefix=''
if(Test-Path -LiteralPath $workMarkerPath -PathType Leaf){
    try {
        $workMarker=Get-Content -LiteralPath $workMarkerPath -Raw | ConvertFrom-Json -ErrorAction Stop
        if($workMarker.SourceSHA256){$sourcePrefix=([string]$workMarker.SourceSHA256).Substring(0,12)}
    } catch {
        Add-DiagnosticLine ("WARNING: Could not parse work marker: {0}" -f $_.Exception.Message)
    }
}

$sourceMedia=$null
if($sourcePrefix){
    $candidateSource=Join-Path $BuildRoot ("SourceMedia-{0}" -f $sourcePrefix)
    if(Test-Path -LiteralPath $candidateSource -PathType Container){$sourceMedia=$candidateSource}
}
if(-not $sourceMedia){
    $sourceCandidates=@(
        Get-ChildItem -LiteralPath $BuildRoot -Directory -Filter 'SourceMedia-*' -Force -ErrorAction SilentlyContinue |
            Sort-Object LastWriteTime -Descending
    )
    if($sourceCandidates.Count -gt 0){$sourceMedia=$sourceCandidates[0].FullName}
}

$mount=Join-Path $work.FullName ("Mount-GateDiagnostics-{0}" -f ([guid]::NewGuid().ToString('N').Substring(0,8)))
$mounted=$false
$fatalError=$null
try {
    New-Item -ItemType Directory -Path $mount -ErrorAction Stop | Out-Null
    Add-DiagnosticLine 'REA offline mandatory-gate diagnostics (read-only)'
    Add-DiagnosticLine ("Workspace: {0}" -f $work.FullName)
    Add-DiagnosticLine ("WIM: {0}" -f $wim)
    Add-DiagnosticLine ("Source media: {0}" -f $sourceMedia)

    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mount -ReadOnly -CheckIntegrity | Out-Null
    $mounted=$true
    Add-DiagnosticLine ''
    Add-DiagnosticLine '=== WINDOWS UPDATE / TIWORKER ==='
    $winSxS=Join-Path $mount 'Windows\WinSxS'
    $stackDirs=@(
        Get-ChildItem -LiteralPath $winSxS -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '(?i)^(?:amd64|wow64|arm64)_microsoft-windows-servicingstack_' }
    )
    if($stackDirs.Count -eq 0){Add-DiagnosticLine 'No servicing-stack component directories found.'}
    foreach($dir in $stackDirs){
        $worker=Join-Path $dir.FullName 'TiWorker.exe'
        Add-DiagnosticLine ("{0} | TiWorker.exe={1}" -f $dir.FullName,(Test-Path -LiteralPath $worker -PathType Leaf))
    }

    Add-DiagnosticLine ''
    Add-DiagnosticLine '=== WEBVIEW2 CAPABILITY ==='
    $capabilities=@(Get-WindowsCapability -Path $mount -Name '*Edge.WebView2*' -ErrorAction Stop)
    if($capabilities.Count -eq 0){Add-DiagnosticLine 'No Edge.WebView2 capability record returned.'}
    foreach($cap in $capabilities){Add-DiagnosticLine ("{0} | {1}" -f $cap.Name,$cap.State)}

    Add-DiagnosticLine ''
    Add-DiagnosticLine '=== WEBVIEW2 RUNTIME ROOTS ==='
    $runtimeRoots=@(
        'Program Files (x86)\Microsoft\EdgeWebView\Application',
        'Program Files\Microsoft\EdgeWebView\Application'
    )
    foreach($relativeRoot in $runtimeRoots){
        $root=Join-Path $mount $relativeRoot
        if(-not (Test-Path -LiteralPath $root)){
            Add-DiagnosticLine ("{0} | ROOT MISSING" -f $relativeRoot)
            continue
        }
        $rootAttributes=[IO.File]::GetAttributes($root)
        Add-DiagnosticLine ("{0} | Attributes={1}" -f $relativeRoot,$rootAttributes)
        if(($rootAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            $info=Get-REAReparseInfo -Path $root
            Add-DiagnosticLine ("ROOT REPARSE: {0} {1}; not traversed." -f $info.Classification,$info.TagHex)
            continue
        }

        $versionDirectories=@(Get-ChildItem -LiteralPath $root -Directory -Force -ErrorAction SilentlyContinue)
        Add-DiagnosticLine ("Immediate version folders: {0}" -f $versionDirectories.Count)
        foreach($versionDirectory in $versionDirectories){
            $runtimeExe=Join-Path $versionDirectory.FullName 'msedgewebview2.exe'
            if(Test-Path -LiteralPath $runtimeExe -PathType Leaf){
                $item=Get-Item -LiteralPath $runtimeExe -Force
                $attributes=[IO.File]::GetAttributes($runtimeExe)
                $reparseText=''
                if(($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
                    $info=Get-REAReparseInfo -Path $runtimeExe
                    $reparseText=(" | Reparse={0} {1}; TreatAsFile={2}" -f $info.Classification,$info.TagHex,$info.TreatAsFile)
                }
                $version=[Diagnostics.FileVersionInfo]::GetVersionInfo($runtimeExe)
                Add-DiagnosticLine ("FOUND: {0} | Bytes={1} | FileVersion={2}{3}" -f $runtimeExe,$item.Length,$version.FileVersion,$reparseText)
            } else {
                Add-DiagnosticLine ("{0} | msedgewebview2.exe missing" -f $versionDirectory.FullName)
            }
        }

        $recursiveMatches=@(
            Get-ChildItem -LiteralPath $root -File -Recurse -Force -Filter 'msedgewebview2.exe' -ErrorAction SilentlyContinue
        )
        Add-DiagnosticLine ("Recursive non-following file matches: {0}" -f $recursiveMatches.Count)
        foreach($match in $recursiveMatches){Add-DiagnosticLine ("MATCH: {0} | {1} bytes" -f $match.FullName,$match.Length)}
    }

    $system32Runtime=Join-Path $mount 'Windows\System32\msedgewebview2.exe'
    Add-DiagnosticLine ("System32 msedgewebview2.exe: {0}" -f (Test-Path -LiteralPath $system32Runtime -PathType Leaf))
    if(Test-Path -LiteralPath $system32Runtime -PathType Leaf){
        Add-DiagnosticLine ("System32 runtime bytes: {0}" -f (Get-Item -LiteralPath $system32Runtime).Length)
    }

    Add-DiagnosticLine ''
    Add-DiagnosticLine '=== UEFI SOURCE MEDIA ==='
    if($sourceMedia){
        foreach($relative in @(
            'efi\Microsoft\Boot\efisys.bin',
            'efi\Microsoft\Boot\bootmgfw.efi',
            'efi\Boot\bootx64.efi'
        )){
            $path=Join-Path $sourceMedia $relative
            if(Test-Path -LiteralPath $path -PathType Leaf){
                Add-DiagnosticLine ("PRESENT: {0} | {1} bytes" -f $relative,(Get-Item -LiteralPath $path).Length)
            } else {
                Add-DiagnosticLine ("MISSING: {0}" -f $relative)
            }
        }
    } else {
        Add-DiagnosticLine 'Extracted source media folder could not be located.'
    }
    $imageBootManager=Join-Path $mount 'Windows\Boot\EFI\bootmgfw.efi'
    Add-DiagnosticLine ("WIM Windows\Boot\EFI\bootmgfw.efi: {0}" -f (Test-Path -LiteralPath $imageBootManager -PathType Leaf))
} catch {
    $fatalError=$_
    Add-DiagnosticLine ("DIAGNOSTIC ERROR: {0}" -f $_.Exception.ToString())
} finally {
    if($mounted){
        try { Dismount-WindowsImage -Path $mount -Discard | Out-Null }
        catch { Add-DiagnosticLine ("WARNING: Dismount failed: {0}" -f $_.Exception.Message) }
    }
    if(Test-Path -LiteralPath $mount -PathType Container){
        Remove-Item -LiteralPath $mount -Recurse -Force -ErrorAction SilentlyContinue
    }
}

$desktop=[Environment]::GetFolderPath('Desktop')
$logPath=Join-Path $desktop ("REA-OfflineGate-Diagnostics-{0}.txt" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
$lines | Set-Content -LiteralPath $logPath -Encoding UTF8
$lines | ForEach-Object {Write-Host $_}
Write-Host ''
Write-Host ("Diagnostic report: {0}" -f $logPath) -ForegroundColor Green
if($fatalError){throw $fatalError}
