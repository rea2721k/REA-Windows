function Add-REA26H2EnablementPackage {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
        [Parameter(Mandatory=$true)][string]$CachePath,
        [Parameter(Mandatory=$true)][string]$LogPath
    )

    $packageName='Windows11.0-KB5121794-x64.msu'
    $packageUrl='https://catalog.sf.dl.delivery.mp.microsoft.com/filestreamingservice/files/94520a88-858f-4832-a57d-7211f6d84a4e/public/Windows11.0-KB5121794-x64_5e20a3cce48d6611b16bdec42b07167f5456586a.msu'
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

    # MSU files are CAB containers. Check the CAB signature bytes before passing the file to DISM.
    $stream=[System.IO.File]::OpenRead($packagePath)
    try {
        $header=New-Object byte[] 4
        $read=$stream.Read($header,0,4)
    } finally {
        $stream.Dispose()
    }
    if($read -ne 4 -or [System.Text.Encoding]::ASCII.GetString($header) -ne 'MSCF'){
        Remove-Item -LiteralPath $packagePath -Force -ErrorAction SilentlyContinue
        throw 'The KB5121794 download is not a valid Microsoft Update CAB/MSU container. The file was rejected.'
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
    & dism.exe @dismArgs | Out-Host
    $dismExit=$LASTEXITCODE
    if($dismExit -ne 0){
        throw "DISM could not apply KB5121794 to the offline image (exit $dismExit). The image build has been stopped rather than producing a 24H2 ISO labelled as 26H2. See: $LogPath"
    }

    # A zero DISM exit code is not the only acceptance signal: query the serviced
    # offline image and require the KB package to be registered by CBS.
    $imagePackages=@(Get-WindowsPackage -Path $MountPath -ErrorAction Stop)
    $matchingPackage=@($imagePackages | Where-Object {
        $_.PackageName -match 'KB5121794' -and
        $_.PackageState -in @('Installed','Install Pending','Staged')
    })
    if($matchingPackage.Count -eq 0){
        $packageSummary=($imagePackages | Where-Object {$_.PackageName -match 'KB5121794'} | ForEach-Object {
            '{0} [{1}]' -f $_.PackageName,$_.PackageState
        }) -join '; '
        throw ("DISM returned success, but KB5121794 was not registered as Installed/Install Pending/Staged in the offline image. Found: {0}. See: {1}" -f $packageSummary,$LogPath)
    }
    $packageState=($matchingPackage | ForEach-Object {$_.PackageState} | Select-Object -Unique) -join ', '

    [pscustomobject]@{
        Package='KB5121794'
        FileName=$packageName
        SHA256=$packageHash
        Bytes=$packageFile.Length
        Source='Microsoft Update Delivery CDN'
        Applied=$true
        PackageState=$packageState
        LogPath=$LogPath
    }
}
