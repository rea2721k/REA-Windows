[CmdletBinding()]
param()

$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT'){
    throw 'The Edge offline payload test must run on Windows.'
}

$repoRoot=Split-Path -Parent $PSScriptRoot
$helperPath=Join-Path $repoRoot 'scripts\Remove-REAEdgeBrowserPayload.ps1'
if(-not (Test-Path -LiteralPath $helperPath -PathType Leaf)){
    throw "Edge payload helper is missing: $helperPath"
}

$testRoot=Join-Path $env:RUNNER_TEMP ("rea-edge-payload-test-{0}" -f $PID)
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null

function New-TestFile {
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][string]$Content)
    $parent=Split-Path -Parent $Path
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    Set-Content -LiteralPath $Path -Value $Content -Encoding UTF8
}

try {
    # Positive case: both browser payloads are removed while WebView2 and EdgeUpdate remain.
    $positiveRoot=Join-Path $testRoot 'positive'
    $edgeX86=Join-Path $positiveRoot 'Program Files (x86)\Microsoft\Edge\Application'
    $edgeX64=Join-Path $positiveRoot 'Program Files\Microsoft\Edge\Application'
    $webViewX86=Join-Path $positiveRoot 'Program Files (x86)\Microsoft\EdgeWebView\Application'
    $edgeUpdate=Join-Path $positiveRoot 'Program Files (x86)\Microsoft\EdgeUpdate'

    $edgeX86File=Join-Path $edgeX86 '136.0.0.1\msedge.exe'
    $edgeX86Aux=Join-Path $edgeX86 '136.0.0.1\resources.pak'
    $edgeX64File=Join-Path $edgeX64 '136.0.0.1\msedge.exe'
    $webViewFile=Join-Path $webViewX86 '136.0.0.1\msedgewebview2.exe'
    $edgeUpdateFile=Join-Path $edgeUpdate 'MicrosoftEdgeUpdate.exe'

    New-TestFile -Path $edgeX86File -Content 'edge-browser-x86'
    New-TestFile -Path $edgeX86Aux -Content 'edge-resource-payload'
    New-TestFile -Path $edgeX64File -Content 'edge-browser-x64'
    New-TestFile -Path $webViewFile -Content 'webview2-runtime'
    New-TestFile -Path $edgeUpdateFile -Content 'edge-update-service'

    # Add a directory junction inside the Edge payload that points outside the
    # removable tree. The helper must unlink the junction but preserve its target.
    $outsideTarget=Join-Path $positiveRoot 'outside-edge-target'
    $outsideTargetFile=Join-Path $outsideTarget 'must-remain.txt'
    New-TestFile -Path $outsideTargetFile -Content 'outside-target-must-remain'
    $edgeJunction=Join-Path (Split-Path -Parent $edgeX86File) 'external-junction'
    $junctionCommand='mklink /J "'+$edgeJunction+'" "'+$outsideTarget+'"'
    $junctionOutput=@(& $env:ComSpec /c $junctionCommand 2>&1)
    if($LASTEXITCODE -ne 0){
        throw ("Could not create the Edge junction regression fixture: {0}" -f (($junctionOutput | ForEach-Object {[string]$_}) -join ' '))
    }

    $expectedRemovedBytes=[int64]((Get-Item -LiteralPath $edgeX86File).Length+
        (Get-Item -LiteralPath $edgeX86Aux).Length+
        (Get-Item -LiteralPath $edgeX64File).Length)

    $positiveResult=& $helperPath -MountPath $positiveRoot
    if($positiveResult.Status -ne 'RemovedOffline'){
        throw "Positive Edge cleanup returned unexpected status: $($positiveResult.Status)"
    }
    if(-not $positiveResult.WebView2Retained){
        throw 'Positive Edge cleanup did not report WebView2 retention.'
    }
    if([int64]$positiveResult.BrowserBytesRemoved -ne $expectedRemovedBytes){
        throw ("Edge byte accounting mismatch. Expected {0}; got {1}." -f $expectedRemovedBytes,$positiveResult.BrowserBytesRemoved)
    }
    if(Test-Path -LiteralPath $edgeX86){throw 'x86 Edge browser Application directory still exists.'}
    if(Test-Path -LiteralPath $edgeX64){throw 'x64 Edge browser Application directory still exists.'}
    if(-not (Test-Path -LiteralPath $webViewFile -PathType Leaf)){throw 'WebView2 runtime executable was removed.'}
    if(-not (Test-Path -LiteralPath $edgeUpdateFile -PathType Leaf)){throw 'EdgeUpdate payload was removed unexpectedly.'}
    if($positiveResult.RemovedBrowserPayloads.Count -ne 2){throw 'Positive test did not report both x86 and x64 browser payload directories.'}
    if($positiveResult.ReparsePointsRemoved.Count -ne 1){throw "Expected exactly one Edge junction to be unlinked; found $($positiveResult.ReparsePointsRemoved.Count)."}
    if(-not (Test-Path -LiteralPath $outsideTargetFile -PathType Leaf)){
        throw 'Edge cleanup followed the junction and deleted its external destination.'
    }
    if(Test-Path -LiteralPath $edgeJunction){
        throw 'Edge junction entry remains after cleanup.'
    }
    if($positiveResult.ReparsePointsRemoved[0].DestinationFollowed -ne $false){
        throw 'Edge reparse-point audit did not confirm that the destination was not followed.'
    }

    # Negative case: without a separate WebView2 executable, no Edge payload may be removed.
    $negativeRoot=Join-Path $testRoot 'no-webview'
    $negativeEdge=Join-Path $negativeRoot 'Program Files (x86)\Microsoft\Edge\Application'
    $negativeEdgeFile=Join-Path $negativeEdge '136.0.0.1\msedge.exe'
    New-TestFile -Path $negativeEdgeFile -Content 'edge-must-remain'
    $negativeResult=& $helperPath -MountPath $negativeRoot
    if($negativeResult.Status -ne 'SkippedWebView2NotConfirmed'){
        throw "Missing-WebView2 case returned unexpected status: $($negativeResult.Status)"
    }
    if($negativeResult.BrowserBytesRemoved -ne 0 -or $negativeResult.RemovedBrowserPayloads.Count -ne 0){
        throw 'Missing-WebView2 case reported Edge browser files as removed.'
    }
    if(-not (Test-Path -LiteralPath $negativeEdgeFile -PathType Leaf)){
        throw 'Edge browser files were removed even though WebView2 was not present.'
    }

    # Not-present case: no browser payload is removed, but WebView2 stays usable.
    $notPresentRoot=Join-Path $testRoot 'no-edge-browser'
    $notPresentWebView=Join-Path $notPresentRoot 'Program Files (x86)\Microsoft\EdgeWebView\Application'
    $notPresentExe=Join-Path $notPresentWebView '136.0.0.1\msedgewebview2.exe'
    New-TestFile -Path $notPresentExe -Content 'webview2-remains'
    $notPresentResult=& $helperPath -MountPath $notPresentRoot
    if($notPresentResult.Status -ne 'NotPresent'){throw "Not-present case returned unexpected status: $($notPresentResult.Status)"}
    if(-not $notPresentResult.WebView2Retained -or -not (Test-Path -LiteralPath $notPresentExe -PathType Leaf)){
        throw 'Not-present case did not preserve WebView2.'
    }

    # Deterministic transient-path case: a .DATA sidecar path whose parent has
    # disappeared must be skipped as a vanished inventory entry, not a fatal error.
    $volatileProbeRoot=Join-Path $testRoot 'volatile-probe'
    $volatileProbeWebView=Join-Path $volatileProbeRoot 'Program Files (x86)\Microsoft\EdgeWebView\Application'
    $volatileProbeExe=Join-Path $volatileProbeWebView '136.0.0.1\msedgewebview2.exe'
    New-TestFile -Path $volatileProbeExe -Content 'webview2-volatile-probe'
    $volatileProbeResult=. $helperPath -MountPath $volatileProbeRoot
    $vanishedPath=Join-Path $volatileProbeRoot 'Program Files (x86)\Microsoft\EdgeWebView\Application\158.0.4370.81\resources\missing\logo.png.DATA'
    $vanishedAttributes=Get-REAItemAttributesOrNull -Path $vanishedPath
    if($null -ne $vanishedAttributes){
        throw 'Missing volatile .DATA path unexpectedly returned file attributes.'
    }
    if(-not $script:reaEdgeSkippedVolatilePaths.Contains($vanishedPath)){
        throw 'Missing volatile .DATA path was not recorded as skipped.'
    }

    Write-Host 'Offline Edge payload removal test passed.' -ForegroundColor Green
    Write-Host ("Verified Edge bytes removed: {0}; WebView2 retained; EdgeUpdate retained; missing-WebView2 best-effort skip passed." -f $positiveResult.BrowserBytesRemoved)
} finally {
    Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
}
