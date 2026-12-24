[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path $_ -PathType Leaf})][string]$SourceIso,
    [Parameter(Mandatory=$true)][string]$DestinationPath,
    [switch]$Force
)
$ErrorActionPreference='Stop'

function Get-REASevenZipPath {
    $programFilesX86=[Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)
    # Always force an array. PowerShell unwraps a one-item pipeline into a scalar
    # string; indexing that scalar with [0] returns only its first character ("C").
    $candidateItems=@(
        (Get-Command 7z.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1),
        (Join-Path $env:ProgramFiles '7-Zip\7z.exe'),
        (Join-Path $programFilesX86 '7-Zip\7z.exe')
    )
    $candidates=@($candidateItems | Where-Object {$_ -and (Test-Path -LiteralPath ([string]$_) -PathType Leaf)})
    if($candidates.Count -gt 0){return [string]$candidates[0]}

    $version='26.06'
    $installerName='7z2606-x64.exe'
    $downloadUrl='https://github.com/ip7z/7zip/releases/download/26.06/7z2606-x64.exe'
    $expectedSha256='9B697F65ECC2D9B0152F5EE96D72DDE522A7827690349D9307935DACF40F42EC'
    $downloadRoot=Join-Path $env:TEMP 'REA-Dependencies'
    New-Item -ItemType Directory -Force -Path $downloadRoot | Out-Null
    $installer=Join-Path $downloadRoot $installerName

    if(-not (Test-Path -LiteralPath $installer)){
        Write-Host "Downloading official 7-Zip $version x64 installer..." -ForegroundColor Cyan
        [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -Uri $downloadUrl -OutFile $installer -UseBasicParsing
    }

    $actualHash=(Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
    if($actualHash -ne $expectedSha256){
        Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
        throw "7-Zip installer SHA-256 mismatch. Expected $expectedSha256, got $actualHash. The installer was rejected."
    }
    Write-Host "7-Zip installer SHA-256 verified: $actualHash" -ForegroundColor Green

    $install=Start-Process -FilePath $installer -ArgumentList '/S' -Wait -PassThru
    if($install.ExitCode -ne 0){throw "7-Zip setup failed with exit code $($install.ExitCode)."}

    $installedItems=@(
        (Join-Path $env:ProgramFiles '7-Zip\7z.exe'),
        (Join-Path $programFilesX86 '7-Zip\7z.exe')
    )
    $installed=@($installedItems | Where-Object {Test-Path -LiteralPath ([string]$_) -PathType Leaf})
    if($installed.Count -eq 0){throw '7-Zip setup returned success but 7z.exe was not found.'}
    return [string]$installed[0]
}

$source=(Resolve-Path -LiteralPath $SourceIso).Path
$sourceHash=(Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash
$destination=[IO.Path]::GetFullPath($DestinationPath)
$markerPath=Join-Path $destination '.rea-source.json'

if((Test-Path -LiteralPath $markerPath) -and -not $Force){
    try {
        $old=Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json
        if($old.SourceSHA256 -eq $sourceHash -and
           ((Test-Path (Join-Path $destination 'sources\install.wim')) -or
            (Test-Path (Join-Path $destination 'sources\install.esd')))){
            Write-Host "Reusing existing extracted ISO files: $destination" -ForegroundColor Green
            return $destination
        }
    } catch {}
}

$parent=Split-Path -Parent $destination
New-Item -ItemType Directory -Force -Path $parent | Out-Null
$root=([IO.Path]::GetPathRoot($destination))
$driveInfo=[System.IO.DriveInfo]::new($root)
if(-not $driveInfo.IsReady){throw "Build destination drive is not ready: $root"}
$freeGB=[math]::Round($driveInfo.AvailableFreeSpace/1GB,1)
if($freeGB -lt 45){
    throw "At least 45 GB free space is required before ISO extraction. Current free space on $root is $freeGB GB."
}

$sevenZip=[string](Get-REASevenZipPath)
if(-not (Test-Path -LiteralPath $sevenZip -PathType Leaf)){
    throw "7-Zip executable was not found at the resolved path: $sevenZip"
}
Write-Host "Using 7-Zip executable: $sevenZip" -ForegroundColor DarkGray

if(Test-Path -LiteralPath $destination){
    Write-Host "Removing previous REA-managed ISO extraction: $destination" -ForegroundColor Yellow
    Remove-Item -LiteralPath $destination -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $destination | Out-Null

Write-Host 'The Windows virtual-disk provider is not required. Extracting ISO contents with 7-Zip...' -ForegroundColor Cyan
Write-Host "Source: $source"
Write-Host "Destination: $destination"

# Start-Process treats the executable path separately from its arguments.
# This avoids command-token parsing of drive-letter paths on customized PowerShell hosts.
$extractArgumentLine='x -y -bsp1 -o"{0}" "{1}"' -f $destination,$source
$extractProcess=Start-Process -FilePath $sevenZip -ArgumentList $extractArgumentLine -Wait -PassThru -NoNewWindow
$exitCode=$extractProcess.ExitCode
if($exitCode -ne 0){
    throw "7-Zip ISO extraction failed with exit code $exitCode. Source ISO was not modified."
}

$installWim=Join-Path $destination 'sources\install.wim'
$installEsd=Join-Path $destination 'sources\install.esd'
if(-not (Test-Path -LiteralPath $installWim) -and -not (Test-Path -LiteralPath $installEsd)){
    throw 'ISO extraction completed but sources\install.wim / install.esd was not found. The selected file is not valid Windows installation media.'
}
foreach($required in @('boot\etfsboot.com','efi\microsoft\boot\efisys.bin','bootmgr','bootmgr.efi')){
    if(-not (Test-Path -LiteralPath (Join-Path $destination $required))){
        throw "Extracted ISO is missing required boot file: $required"
    }
}
$sevenZipVersion=(Get-Item -LiteralPath $sevenZip).VersionInfo.FileVersion
[ordered]@{
    SourceISO=(Split-Path -Leaf $source)
    SourceSHA256=$sourceHash
    ExtractedAt=(Get-Date).ToString('o')
    Extractor='7-Zip'
    ExtractorVersion=$sevenZipVersion
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $markerPath -Encoding UTF8

Write-Host 'ISO extraction and boot-file checks completed.' -ForegroundColor Green
Write-Host "Windows image: $(if(Test-Path $installWim){$installWim}else{$installEsd})" -ForegroundColor Green
return $destination
