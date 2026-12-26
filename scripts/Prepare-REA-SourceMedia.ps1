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
$sourceFullPath=[IO.Path]::GetFullPath($source)
$sourceHash=(Get-FileHash -LiteralPath $sourceFullPath -Algorithm SHA256).Hash
$destination=[IO.Path]::GetFullPath($DestinationPath)
$destinationRoot=[IO.Path]::GetPathRoot($destination)
$destinationTrimmed=$destination.TrimEnd([char[]]@('\','/'))
$rootTrimmed=$destinationRoot.TrimEnd([char[]]@('\','/'))
if([string]::IsNullOrWhiteSpace($destinationTrimmed) -or
   [string]::Equals($destinationTrimmed,$rootTrimmed,[StringComparison]::OrdinalIgnoreCase)){
    throw "Refusing to use a filesystem root as the ISO extraction destination: $destination"
}
$destinationPrefix=$destinationTrimmed+[IO.Path]::DirectorySeparatorChar
if($sourceFullPath.StartsWith($destinationPrefix,[StringComparison]::OrdinalIgnoreCase)){
    throw "The source ISO is inside the extraction destination. Choose a separate destination so REA cannot delete the source ISO: $sourceFullPath"
}
if([string]::Equals($sourceFullPath,$destination,[StringComparison]::OrdinalIgnoreCase)){
    throw 'The source ISO path cannot also be the extraction destination.'
}
$markerPath=Join-Path $destination '.rea-source.json'
$destinationExists=Test-Path -LiteralPath $destination -PathType Container
if(Test-Path -LiteralPath $destination -PathType Leaf){
    throw "The extraction destination already exists as a file: $destination"
}
if($destinationExists){
    if(Test-Path -LiteralPath $markerPath -PathType Leaf){
        try {
            $old=Get-Content -LiteralPath $markerPath -Raw | ConvertFrom-Json -ErrorAction Stop
        } catch {
            throw "The existing extraction marker is unreadable. REA will preserve the folder instead of deleting it: $markerPath"
        }
        if($old.Project -ne 'REA' -or
           $old.ManagedBy -ne 'REA-SourceMedia' -or
           [int]$old.SchemaVersion -ne 1 -or
           $old.Extractor -ne '7-Zip' -or
           [string]$old.SourceSHA256 -notmatch '^[A-Fa-f0-9]{64}$' -or
           [string]::IsNullOrWhiteSpace([string]$old.SourceISO)){
            throw "The existing marker does not identify a valid REA-managed extraction. The folder was left untouched: $destination"
        }
        $oldInstallWim=Join-Path $destination 'sources\install.wim'
        $oldInstallEsd=Join-Path $destination 'sources\install.esd'
        $oldBootFiles=@('boot\etfsboot.com','efi\microsoft\boot\efisys.bin','bootmgr','bootmgr.efi')
        $oldBootFilesValid=$true
        foreach($relative in $oldBootFiles){
            if(-not (Test-Path -LiteralPath (Join-Path $destination $relative) -PathType Leaf)){
                $oldBootFilesValid=$false
                break
            }
        }
        $oldMediaValid=((Test-Path -LiteralPath $oldInstallWim -PathType Leaf) -or
                       (Test-Path -LiteralPath $oldInstallEsd -PathType Leaf)) -and $oldBootFilesValid
        if($old.SourceSHA256 -eq $sourceHash -and $oldMediaValid -and -not $Force){
            Write-Host "Reusing existing extracted ISO files: $destination" -ForegroundColor Green
            return $destination
        }
        Write-Host "Removing previously verified REA-managed ISO extraction: $destination" -ForegroundColor Yellow
        Remove-Item -LiteralPath $destination -Recurse -Force
        $destinationExists=$false
    } else {
        $existingItems=@(Get-ChildItem -LiteralPath $destination -Force -ErrorAction Stop)
        if($existingItems.Count -gt 0){
            throw "The extraction destination already contains files but has no valid REA ownership marker. REA will not delete or overwrite them: $destination"
        }
        Write-Host "Using the existing empty extraction directory: $destination" -ForegroundColor DarkGray
    }
}

$parent=Split-Path -Parent $destination
if(-not (Test-Path -LiteralPath $parent -PathType Container)){
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
}
if(-not $destinationExists){
    New-Item -ItemType Directory -Path $destination -ErrorAction Stop | Out-Null
}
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

try {
    Write-Host 'The Windows virtual-disk provider is not required. Extracting ISO contents with 7-Zip...' -ForegroundColor Cyan
    Write-Host "Source: $sourceFullPath"
    Write-Host "Destination: $destination"

    # Start-Process treats the executable path separately from its arguments.
    # The destination is empty or a verified REA-owned directory at this point.
    $extractArgumentLine='x -y -bsp1 -o"{0}" "{1}"' -f $destination,$sourceFullPath
    $extractProcess=Start-Process -FilePath $sevenZip -ArgumentList $extractArgumentLine -Wait -PassThru -NoNewWindow
    $exitCode=$extractProcess.ExitCode
    if($exitCode -ne 0){
        throw "7-Zip ISO extraction failed with exit code $exitCode. Source ISO was not modified."
    }

    $installWim=Join-Path $destination 'sources\install.wim'
    $installEsd=Join-Path $destination 'sources\install.esd'
    if(-not (Test-Path -LiteralPath $installWim -PathType Leaf) -and
       -not (Test-Path -LiteralPath $installEsd -PathType Leaf)){
        throw 'ISO extraction completed but sources\install.wim / install.esd was not found. The selected file is not valid Windows installation media.'
    }
    foreach($required in @('boot\etfsboot.com','efi\microsoft\boot\efisys.bin','bootmgr','bootmgr.efi')){
        if(-not (Test-Path -LiteralPath (Join-Path $destination $required) -PathType Leaf)){
            throw "Extracted ISO is missing required boot file: $required"
        }
    }
    $sevenZipVersion=(Get-Item -LiteralPath $sevenZip).VersionInfo.FileVersion
    $marker=[ordered]@{
        Project='REA'
        ManagedBy='REA-SourceMedia'
        SchemaVersion=1
        SourceISO=(Split-Path -Leaf $sourceFullPath)
        SourceSHA256=$sourceHash
        ExtractedAt=(Get-Date).ToString('o')
        Extractor='7-Zip'
        ExtractorVersion=$sevenZipVersion
    }
    $markerTempPath=$markerPath+'.tmp'
    $marker | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $markerTempPath -Encoding UTF8
    Move-Item -LiteralPath $markerTempPath -Destination $markerPath -Force

    Write-Host 'ISO extraction and boot-file checks completed.' -ForegroundColor Green
    Write-Host "Windows image: $(if(Test-Path -LiteralPath $installWim){$installWim}else{$installEsd})" -ForegroundColor Green
    return $destination
} catch {
    # This directory was empty or verified REA-owned before extraction, so it is safe to
    # remove the incomplete extraction created during this invocation.
    if(Test-Path -LiteralPath $destination){
        Remove-Item -LiteralPath $destination -Recurse -Force -ErrorAction SilentlyContinue
    }
    throw
}
