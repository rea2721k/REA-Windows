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

$webView2RuntimeExecutables=New-Object System.Collections.Generic.List[string]
foreach($relativePath in $webView2RelativePaths){
    $webViewPath=Join-Path $mountRoot $relativePath
    if(-not (Test-Path -LiteralPath $webViewPath -PathType Container)){continue}

    $webViewItem=Get-Item -LiteralPath $webViewPath -Force -ErrorAction Stop
    if(($webViewItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
        throw "WebView2 root unexpectedly resolves to a reparse point: $relativePath"
    }
    $executables=@(Get-ChildItem -LiteralPath $webViewPath -Filter 'msedgewebview2.exe' -File -Recurse -Force -ErrorAction Stop)
    foreach($executable in $executables){
        $webView2RuntimeExecutables.Add($executable.FullName)
    }
}
if($webView2RuntimeExecutables.Count -eq 0){
    throw 'Refusing to remove Edge browser offline: a separate msedgewebview2.exe runtime could not be confirmed.'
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

    if(-not (Test-Path -LiteralPath $targetPath -PathType Container)){
        $edgePayloadsBefore.Add([pscustomobject]@{
            RelativePath=$relativePath
            Exists=$false
            FileCount=[int64]0
            Bytes=[int64]0
        })
        continue
    }

    $rootItem=Get-Item -LiteralPath $targetPath -Force -ErrorAction Stop
    if(($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0){
        throw "Refusing to remove a reparse-point Edge browser payload: $relativePath"
    }

    $reparsePoints=@(Get-ChildItem -LiteralPath $targetPath -Recurse -Force -ErrorAction Stop |
        Where-Object { ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 })
    if($reparsePoints.Count -gt 0){
        throw "Refusing to remove Edge browser payload containing reparse points: $relativePath"
    }

    $files=@(Get-ChildItem -LiteralPath $targetPath -File -Recurse -Force -ErrorAction Stop)
    $bytes=[int64]0
    foreach($file in $files){$bytes=[int64]($bytes+[int64]$file.Length)}

    $measure=[pscustomobject]@{
        RelativePath=$relativePath
        Exists=$true
        FileCount=[int64]$files.Count
        Bytes=[int64]$bytes
    }
    $edgePayloadsBefore.Add($measure)
    $edgePayloadsToRemove.Add([pscustomobject]@{
        Path=$targetPath
        Measure=$measure
    })
}

$removedPayloads=New-Object System.Collections.Generic.List[object]
foreach($payload in $edgePayloadsToRemove){
    $targetPath=[string]$payload.Path
    $measure=$payload.Measure
    Write-Host ("Removing exact Edge browser payload: {0} ({1:N0} logical bytes, {2:N0} files)" -f $measure.RelativePath,$measure.Bytes,$measure.FileCount) -ForegroundColor Yellow
    Remove-Item -LiteralPath $targetPath -Recurse -Force -ErrorAction Stop
    if(Test-Path -LiteralPath $targetPath){
        throw "Edge browser payload removal did not complete: $($measure.RelativePath)"
    }
    $removedPayloads.Add([pscustomobject]@{
        RelativePath=[string]$measure.RelativePath
        FileCount=[int64]$measure.FileCount
        Bytes=[int64]$measure.Bytes
    })
}

$edgePayloadsAfter=@($edgeBrowserRelativePaths | ForEach-Object {
    $target=Join-Path $mountRoot $_
    [pscustomobject]@{RelativePath=$_;Exists=(Test-Path -LiteralPath $target -PathType Container)}
})
$remainingEdgePayloads=@($edgePayloadsAfter | Where-Object Exists)
if($remainingEdgePayloads.Count -gt 0){
    throw ("Edge browser payload remains after removal: {0}" -f (($remainingEdgePayloads | ForEach-Object RelativePath) -join ', '))
}

$webView2RuntimeAfter=New-Object System.Collections.Generic.List[string]
foreach($relativePath in $webView2RelativePaths){
    $webViewPath=Join-Path $mountRoot $relativePath
    if(-not (Test-Path -LiteralPath $webViewPath -PathType Container)){continue}
    $executables=@(Get-ChildItem -LiteralPath $webViewPath -Filter 'msedgewebview2.exe' -File -Recurse -Force -ErrorAction Stop)
    foreach($executable in $executables){$webView2RuntimeAfter.Add($executable.FullName)}
}
if($webView2RuntimeAfter.Count -lt $webView2RuntimeExecutables.Count){
    throw 'WebView2 preservation check failed: one or more previously confirmed runtime executables disappeared.'
}

$bytesRemoved=[int64]0
foreach($payload in $removedPayloads){$bytesRemoved=[int64]($bytesRemoved+[int64]$payload.Bytes)}
$status=if($removedPayloads.Count -gt 0){'RemovedOffline'}else{'NotPresent'}
$reason=if($removedPayloads.Count -gt 0){
    'Only the exact Edge Application browser payload directories were removed; EdgeUpdate, EdgeCore, EdgeWebView, WinSxS, SystemApps and Setup/migration metadata were not targeted.'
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
    WebView2RuntimeExecutablesBefore=@($webView2RuntimeExecutables.ToArray())
    WebView2RuntimeExecutablesAfter=@($webView2RuntimeAfter.ToArray())
    WebView2Retained=[bool]($webView2RuntimeAfter.Count -ge $webView2RuntimeExecutables.Count)
}
