[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)]
    [ValidateScript({Test-Path -LiteralPath $_ -PathType Container})]
    [string]$MountPath
)

$ErrorActionPreference='Stop'
$mountRoot=[IO.Path]::GetFullPath($MountPath).TrimEnd([char]92)

$webView2RelativePaths=@(
    'Program Files (x86)\Microsoft\EdgeWebView\Application',
    'Program Files\Microsoft\EdgeWebView\Application'
)
$edgeBrowserRelativePaths=@(
    'Program Files (x86)\Microsoft\Edge\Application',
    'Program Files\Microsoft\Edge\Application'
)

$script:reaEdgeSkippedVolatilePaths=New-Object System.Collections.Generic.List[string]

function Test-REAPathExists {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        $null=[IO.File]::GetAttributes($Path)
        return $true
    } catch [System.IO.FileNotFoundException] {
        return $false
    } catch [System.IO.DirectoryNotFoundException] {
        return $false
    }
}

function Get-REAItemAttributesOrNull {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        return [IO.File]::GetAttributes($Path)
    } catch [System.IO.FileNotFoundException] {
        $script:reaEdgeSkippedVolatilePaths.Add($Path)
        return $null
    } catch [System.IO.DirectoryNotFoundException] {
        $script:reaEdgeSkippedVolatilePaths.Add($Path)
        return $null
    }
}

function Get-REAFileLengthOrNull {
    param([Parameter(Mandatory=$true)][string]$Path)
    try {
        return [int64]([IO.FileInfo]::new($Path).Length)
    } catch [System.IO.FileNotFoundException] {
        $script:reaEdgeSkippedVolatilePaths.Add($Path)
        return $null
    } catch [System.IO.DirectoryNotFoundException] {
        $script:reaEdgeSkippedVolatilePaths.Add($Path)
        return $null
    }
}

function Get-REASafeTreeInventory {
    param([Parameter(Mandatory=$true)][string]$Path)

    $files=New-Object System.Collections.Generic.List[string]
    $directories=New-Object System.Collections.Generic.List[string]
    $reparsePoints=New-Object System.Collections.Generic.List[object]

    $rootAttributes=Get-REAItemAttributesOrNull -Path $Path
    if($null -eq $rootAttributes){
        return [pscustomobject]@{
            RootIsDirectory=$false
            RootIsReparse=$false
            RootMissing=$true
            Files=@()
            Directories=@()
            ReparsePoints=@()
        }
    }
    $rootIsDirectory=(($rootAttributes -band [IO.FileAttributes]::Directory) -ne 0)
    $rootIsReparse=(($rootAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)

    if($rootIsReparse){
        # The root itself is removed in the caller's root-delete phase. Keeping
        # it out of the child list avoids attempting to unlink it twice.
    } elseif($rootIsDirectory) {
        $pending=New-Object 'System.Collections.Generic.Stack[string]'
        $pending.Push($Path)
        while($pending.Count -gt 0){
            $current=$pending.Pop()
            $entries=$null
            try {
                $entries=[IO.Directory]::GetFileSystemEntries($current)
            } catch [System.IO.DirectoryNotFoundException] {
                $script:reaEdgeSkippedVolatilePaths.Add($current)
                continue
            } catch [System.IO.FileNotFoundException] {
                $script:reaEdgeSkippedVolatilePaths.Add($current)
                continue
            }
            foreach($entry in $entries){
                $attributes=Get-REAItemAttributesOrNull -Path $entry
                if($null -eq $attributes){continue}
                $isDirectory=(($attributes -band [IO.FileAttributes]::Directory) -ne 0)
                $isReparse=(($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)

                if($isReparse){
                    # Never enumerate through a reparse directory. A WOF-compressed
                    # msedgewebview2.exe is a reparse-point file (tag 0x80000017),
                    # not a symlink; recognize that exact tag and expose only that
                    # exact executable to the WebView2-preservation check.
                    $isWofRuntimeExecutable=$false
                    if(-not $isDirectory -and [string]::Equals([IO.Path]::GetFileName($entry),'msedgewebview2.exe',[StringComparison]::OrdinalIgnoreCase)){
                        $fsutil=Join-Path $env:SystemRoot 'System32\\fsutil.exe'
                        if(Test-Path -LiteralPath $fsutil -PathType Leaf){
                            $reparseOutput=@(& $fsutil reparsepoint query $entry 2>&1)
                            $reparseExit=[int]$LASTEXITCODE
                            $reparseText=($reparseOutput | ForEach-Object {[string]$_}) -join ' '
                            $isWofRuntimeExecutable=($reparseExit -eq 0 -and $reparseText -match '(?i)0x80000017')
                        }
                    }
                    if($isWofRuntimeExecutable){
                        $files.Add($entry)
                    } else {
                        $reparsePoints.Add([pscustomobject]@{
                            Path=$entry
                            IsDirectory=[bool]$isDirectory
                            IsRoot=$false
                        })
                    }
                    continue
                }

                if($isDirectory){
                    $directories.Add($entry)
                    $pending.Push($entry)
                } else {
                    $files.Add($entry)
                }
            }
        }
    } else {
        $files.Add($Path)
    }

    [pscustomobject]@{
        RootIsDirectory=[bool]$rootIsDirectory
        RootIsReparse=[bool]$rootIsReparse
        RootMissing=$false
        Files=@($files.ToArray())
        Directories=@($directories.ToArray())
        ReparsePoints=@($reparsePoints.ToArray())
    }
}

function Get-REASafeWebView2Executables {
    param([Parameter(Mandatory=$true)][string[]]$RelativePaths)

    $result=New-Object System.Collections.Generic.List[string]
    foreach($relativePath in $RelativePaths){
        $root=Join-Path $mountRoot $relativePath
        if(-not (Test-Path -LiteralPath $root -PathType Container)){continue}

        $rootAttributes=Get-REAItemAttributesOrNull -Path $root
        if($null -eq $rootAttributes){continue}
        if(($rootAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
            # Do not follow an uncertain WebView2 root. The caller will treat
            # the runtime as unconfirmed and leave Edge browser payloads intact.
            $script:reaEdgeSkippedVolatilePaths.Add($root)
            continue
        }

        $inventory=Get-REASafeTreeInventory -Path $root
        foreach($file in $inventory.Files){
            if([string]::Equals([IO.Path]::GetFileName($file),'msedgewebview2.exe',[StringComparison]::OrdinalIgnoreCase) -and
               (Test-REAPathExists -Path $file)){
                $result.Add($file)
            }
        }
    }
    return @($result.ToArray())
}

function Invoke-REAExactDelete {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][bool]$IsDirectory,
        [Parameter(Mandatory=$true)][bool]$IsReparsePoint
    )

    if($IsReparsePoint){
        # Remove the junction/symlink entry only. Do not recurse or take ownership
        # of it, because either operation could affect the link destination.
        if(-not (Test-REAPathExists -Path $Path)){return $false}
        try {
            if($IsDirectory){
                [IO.Directory]::Delete($Path,$false)
            } else {
                [IO.File]::Delete($Path)
            }
        } catch [System.IO.FileNotFoundException] {
            return $false
        } catch [System.IO.DirectoryNotFoundException] {
            return $false
        }
        return $false
    }

    try {
        if($IsDirectory){
            [IO.Directory]::Delete($Path,$false)
        } else {
            try {
                $attributes=[IO.File]::GetAttributes($Path)
                if(($attributes -band [IO.FileAttributes]::ReadOnly) -ne 0){
                    $attributes=$attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
                    [IO.File]::SetAttributes($Path,$attributes)
                }
            } catch {}
            [IO.File]::Delete($Path)
        }
        return $false
    } catch {
        $initialError=$_.Exception.Message
        if(-not (Test-REAPathExists -Path $Path)){return $false}

        # Administrator is the execution identity, but an offline Windows file
        # can still carry a TrustedInstaller ACL. Change rights only on this
        # exact allow-listed Edge node; never use /T or modify a parent tree.
        $takeownExe=Join-Path $env:SystemRoot 'System32\takeown.exe'
        $icaclsExe=Join-Path $env:SystemRoot 'System32\icacls.exe'
        if(-not (Test-Path -LiteralPath $takeownExe -PathType Leaf)){
            throw "Deletion was denied and takeown.exe is unavailable for $Path. Original error: $initialError"
        }
        if(-not (Test-Path -LiteralPath $icaclsExe -PathType Leaf)){
            throw "Deletion was denied and icacls.exe is unavailable for $Path. Original error: $initialError"
        }

        Write-Warning "Deletion was denied for an allow-listed Edge payload node. Taking ownership and granting Administrators rights on this node only: $Path"
        $takeownOutput=@(& $takeownExe /F $Path /A 2>&1)
        $takeownExitCode=[int]$LASTEXITCODE
        if($takeownExitCode -ne 0){
            $takeownText=($takeownOutput | ForEach-Object {[string]$_}) -join ' '
            throw "Could not take ownership of $Path (exit $takeownExitCode). Output: $takeownText. Original error: $initialError"
        }

        $grantOutput=@(& $icaclsExe $Path /grant '*S-1-5-32-544:F' /C 2>&1)
        $grantExitCode=[int]$LASTEXITCODE
        if($grantExitCode -ne 0){
            $grantText=($grantOutput | ForEach-Object {[string]$_}) -join ' '
            throw "Could not grant Administrators access to $Path (exit $grantExitCode). Output: $grantText. Original error: $initialError"
        }

        if($IsDirectory){
            [IO.Directory]::Delete($Path,$false)
        } else {
            try {
                $attributes=[IO.File]::GetAttributes($Path)
                if(($attributes -band [IO.FileAttributes]::ReadOnly) -ne 0){
                    $attributes=$attributes -band (-bnot [IO.FileAttributes]::ReadOnly)
                    [IO.File]::SetAttributes($Path,$attributes)
                }
            } catch {}
            [IO.File]::Delete($Path)
        }
        return $true
    }
}

$webView2RuntimeExecutables=@(Get-REASafeWebView2Executables -RelativePaths $webView2RelativePaths)
if($webView2RuntimeExecutables.Count -eq 0){
    # Edge removal is deliberately best-effort. If WebView2 cannot be proved
    # present in the expected standalone runtime locations, preserve Edge and
    # return a structured non-fatal result so the ISO build can continue.
    $edgePayloadsUnchanged=@($edgeBrowserRelativePaths | ForEach-Object {
        $target=Join-Path $mountRoot $_
        [pscustomobject]@{RelativePath=$_;Exists=(Test-REAPathExists -Path $target)}
    })
    return [pscustomobject]@{
        Status='SkippedWebView2NotConfirmed'
        Reason='A separate msedgewebview2.exe runtime could not be confirmed in the standalone WebView2 Application paths. No Edge browser payload was changed; keeping Edge is safer than risking WebView2-dependent applications.'
        BrowserPayloadsBefore=@()
        RemovedBrowserPayloads=@()
        BrowserPayloadsAfter=@($edgePayloadsUnchanged)
        BrowserBytesRemoved=[int64]0
        ReparsePointsRemoved=@()
        ACLRecoveryPaths=@()
        VolatilePathsSkipped=@($script:reaEdgeSkippedVolatilePaths.ToArray())
        WebView2RuntimeExecutablesBefore=@()
        WebView2RuntimeExecutablesAfter=@()
        WebView2Retained=$false
    }
}

$allowedEdgeBrowserFullPaths=@(
    $edgeBrowserRelativePaths | ForEach-Object {
        [IO.Path]::GetFullPath((Join-Path $mountRoot $_)).TrimEnd([char]92)
    }
)
$edgePayloadsBefore=New-Object System.Collections.Generic.List[object]
$edgePayloadsToRemove=New-Object System.Collections.Generic.List[object]
foreach($relativePath in $edgeBrowserRelativePaths){
    $targetPath=Join-Path $mountRoot $relativePath
    $fullTargetPath=[IO.Path]::GetFullPath($targetPath).TrimEnd([char]92)

    if(-not ($allowedEdgeBrowserFullPaths | Where-Object {
        [string]::Equals($_,$fullTargetPath,[StringComparison]::OrdinalIgnoreCase)
    })){
        throw "Edge browser removal target failed the path allow-list: $relativePath"
    }

    if(-not (Test-REAPathExists -Path $targetPath)){
        $edgePayloadsBefore.Add([pscustomobject]@{
            RelativePath=$relativePath
            Exists=$false
            FileCount=[int64]0
            Bytes=[int64]0
            ReparsePointCount=[int]0
        })
        continue
    }

    $inventory=Get-REASafeTreeInventory -Path $targetPath
    if($inventory.RootMissing){continue}
    $bytes=[int64]0
    $existingFiles=New-Object System.Collections.Generic.List[string]
    foreach($file in $inventory.Files){
        $length=Get-REAFileLengthOrNull -Path $file
        if($null -eq $length){continue}
        $bytes=[int64]($bytes+[int64]$length)
        $existingFiles.Add($file)
    }
    $inventory.Files=@($existingFiles.ToArray())

    $measure=[pscustomobject]@{
        RelativePath=$relativePath
        Exists=$true
        FileCount=[int64]$inventory.Files.Count
        Bytes=[int64]$bytes
        ReparsePointCount=[int]$inventory.ReparsePoints.Count
    }
    $edgePayloadsBefore.Add($measure)
    $edgePayloadsToRemove.Add([pscustomobject]@{
        Path=$targetPath
        Inventory=$inventory
        Measure=$measure
    })
}

$removedPayloads=New-Object System.Collections.Generic.List[object]
$removedReparsePoints=New-Object System.Collections.Generic.List[object]
$aclRecoveryPaths=New-Object System.Collections.Generic.List[string]
foreach($payload in $edgePayloadsToRemove){
    $targetPath=[string]$payload.Path
    $inventory=$payload.Inventory
    $measure=$payload.Measure
    Write-Host ("Removing exact Edge browser payload: {0} ({1:N0} regular-file bytes, {2:N0} files, {3:N0} reparse points)" -f $measure.RelativePath,$measure.Bytes,$measure.FileCount,$measure.ReparsePointCount) -ForegroundColor Yellow

    foreach($file in $inventory.Files){
        $aclUsed=Invoke-REAExactDelete -Path $file -IsDirectory:$false -IsReparsePoint:$false
        if($aclUsed){$aclRecoveryPaths.Add($file)}
    }

    foreach($reparse in $inventory.ReparsePoints){
        $null=Invoke-REAExactDelete -Path $reparse.Path -IsDirectory:$reparse.IsDirectory -IsReparsePoint:$true
        $removedReparsePoints.Add([pscustomobject]@{
            RelativePath=$reparse.Path.Substring($mountRoot.Length).TrimStart('\')
            IsDirectory=[bool]$reparse.IsDirectory
            DestinationFollowed=$false
        })
    }

    foreach($directory in ($inventory.Directories | Sort-Object Length -Descending)){
        $aclUsed=Invoke-REAExactDelete -Path $directory -IsDirectory:$true -IsReparsePoint:$false
        if($aclUsed){$aclRecoveryPaths.Add($directory)}
    }

    $rootIsReparse=[bool]$inventory.RootIsReparse
    $rootIsDirectory=[bool]$inventory.RootIsDirectory
    if($rootIsReparse){
        $removedReparsePoints.Add([pscustomobject]@{
            RelativePath=$targetPath.Substring($mountRoot.Length).TrimStart('\')
            IsDirectory=[bool]$rootIsDirectory
            DestinationFollowed=$false
        })
    }
    $aclUsed=Invoke-REAExactDelete -Path $targetPath -IsDirectory:$rootIsDirectory -IsReparsePoint:$rootIsReparse
    if($aclUsed){$aclRecoveryPaths.Add($targetPath)}

    if(Test-REAPathExists -Path $targetPath){
        throw "Edge browser payload path still exists after removal: $($measure.RelativePath)"
    }

    $removedPayloads.Add([pscustomobject]@{
        RelativePath=[string]$measure.RelativePath
        FileCount=[int64]$measure.FileCount
        Bytes=[int64]$measure.Bytes
        ReparsePointCount=[int]$measure.ReparsePointCount
    })
}

$edgePayloadsAfter=@($edgeBrowserRelativePaths | ForEach-Object {
    $target=Join-Path $mountRoot $_
    [pscustomobject]@{RelativePath=$_;Exists=(Test-REAPathExists -Path $target)}
})
$remainingEdgePayloads=@($edgePayloadsAfter | Where-Object Exists)
if($remainingEdgePayloads.Count -gt 0){
    throw ("Edge browser payload remains after removal: {0}" -f (($remainingEdgePayloads | ForEach-Object RelativePath) -join ', '))
}

$webView2RuntimeAfter=@(Get-REASafeWebView2Executables -RelativePaths $webView2RelativePaths)
if($webView2RuntimeAfter.Count -lt $webView2RuntimeExecutables.Count){
    throw 'WebView2 preservation check failed: one or more previously confirmed runtime executables disappeared.'
}

$bytesRemoved=[int64]0
foreach($payload in $removedPayloads){$bytesRemoved=[int64]($bytesRemoved+[int64]$payload.Bytes)}
$status=if($removedPayloads.Count -gt 0){'RemovedOffline'}else{'NotPresent'}
$reason=if($removedPayloads.Count -gt 0){
    'Only the exact Edge Application browser payload directories were removed. Reparse-point entries inside them were unlinked without following destinations. ACL recovery, when needed, was limited to exact allow-listed nodes. EdgeUpdate, EdgeCore, EdgeWebView, WinSxS, SystemApps and Setup/migration metadata were not targeted.'
}else{
    'No standalone Edge Application browser payload was present; the separate WebView2 runtime remains.'
}

[pscustomobject]@{
    Status=$status
    Reason=$reason
    BrowserPayloadsBefore=@($edgePayloadsBefore.ToArray())
    RemovedBrowserPayloads=@($removedPayloads.ToArray())
    BrowserPayloadsAfter=@($edgePayloadsAfter)
    BrowserBytesRemoved=[int64]$bytesRemoved
    ReparsePointsRemoved=@($removedReparsePoints.ToArray())
    ACLRecoveryPaths=@($aclRecoveryPaths.ToArray())
    VolatilePathsSkipped=@($script:reaEdgeSkippedVolatilePaths.ToArray())
    WebView2RuntimeExecutablesBefore=@($webView2RuntimeExecutables)
    WebView2RuntimeExecutablesAfter=@($webView2RuntimeAfter)
    WebView2Retained=[bool]($webView2RuntimeAfter.Count -ge $webView2RuntimeExecutables.Count)
}
