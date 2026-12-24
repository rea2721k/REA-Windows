function Add-REA26H2EnablementPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
        [Parameter(Mandatory=$true)][string]$CachePath,
        [Parameter(Mandatory=$true)][string]$LogPath
    )

    $packageName='Windows11.0-KB5121794-x64.msu'
    $packageUrl='https://catalog.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/ad9dbefc-fd26-4e9f-80cf-16743b6c4faa/public/Windows11.0-KB5121794-x64_870a6b16d4e0e0eeeaa02b5306df5b4ecb39f563.msu'
    $packageUri=[uri]$packageUrl
    if($packageUri.Scheme -ne 'https' -or $packageUri.DnsSafeHost -ne 'catalog.sf.dl.delivery.mp.microsoft.com'){
        throw 'The 26H2 enablement package URL is not the pinned Microsoft delivery host.'
    }

    New-Item -ItemType Directory -Force -Path $CachePath | Out-Null
    $packagePath=Join-Path $CachePath $packageName

    if(-not (Test-Path -LiteralPath $packagePath -PathType Leaf)){
        Write-Host 'Downloading Microsoft Windows 11 26H2 enablement package KB5121794...' -ForegroundColor Cyan
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $packageUrl -OutFile $packagePath -UseBasicParsing
    }

    $packageFile=Get-Item -LiteralPath $packagePath
    if($packageFile.Length -lt 4096){
        Remove-Item -LiteralPath $packagePath -Force -ErrorAction SilentlyContinue
        throw 'The downloaded KB5121794 file is unexpectedly small; it was rejected.'
    }

    # Confirm the MSU container identifies itself as KB5121794 before servicing.
    $expand=Join-Path $env:SystemRoot 'System32\expand.exe'
    if(-not (Test-Path -LiteralPath $expand)){throw 'Windows expand.exe is required to inspect the downloaded MSU package.'}
    $listing=@(& $expand '-D' $packagePath 2>&1)
    $listExit=$LASTEXITCODE
    $listingText=($listing | ForEach-Object {[string]$_}) -join [Environment]::NewLine
    if($listExit -ne 0 -or $listingText -notmatch 'KB5121794'){
        throw ("The downloaded MSU container did not pass its package-name check. expand exit={0}; output:{1}{2}" -f $listExit,[Environment]::NewLine,$listingText)
    }

    $packageHash=(Get-FileHash -LiteralPath $packagePath -Algorithm SHA256).Hash
    Write-Host ("KB5121794 package: {0} bytes | SHA256 {1}" -f $packageFile.Length,$packageHash) -ForegroundColor Green
    Write-Host 'Applying the enablement package to the offline Windows image with DISM. Package applicability and servicing signatures are checked by Windows servicing; no IgnoreCheck switch is used.' -ForegroundColor Cyan

    $dismArgs=@(
        ("/Image:{0}" -f $MountPath),
        '/Add-Package',
        ("/PackagePath:{0}" -f $packagePath),
        ("/LogPath:{0}" -f $LogPath)
    )
    & dism.exe @dismArgs
    $dismExit=$LASTEXITCODE
    if($dismExit -ne 0){
        throw "DISM could not apply KB5121794 to the offline image (exit $dismExit). The image build has been stopped rather than producing a 24H2 ISO labelled as 26H2. See: $LogPath"
    }

    [pscustomobject]@{
        Package='KB5121794'
        FileName=$packageName
        SHA256=$packageHash
        Bytes=$packageFile.Length
        Source='Microsoft Update Delivery CDN'
        Applied=$true
        LogPath=$LogPath
    }
}
