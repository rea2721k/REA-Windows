[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Leaf})][string]$BootWimPath
)
$ErrorActionPreference='Stop'

$metadataHelper=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $metadataHelper)){throw "Image metadata helper missing: $metadataHelper"}
. $metadataHelper

$source=Get-Item -LiteralPath $BootWimPath
$sourceBytes=[int64]$source.Length
$images=@(Get-WindowsImage -ImagePath $BootWimPath -ErrorAction Stop)
if($images.Count -lt 2){
    return [pscustomobject]@{
        Shrunk=$false;Reason='The stock boot.wim contains fewer than two image indexes.'
        BeforeBytes=$sourceBytes;AfterBytes=$sourceBytes;SavedBytes=0
        SourceIndex=$null;OutputIndex=1;ImageName=$null;SHA256=(Get-FileHash -LiteralPath $BootWimPath -Algorithm SHA256).Hash
    }
}

$metadata=@()
foreach($entry in $images){
    $metadata+=Get-REAImageMetadata -ImagePath $BootWimPath -Index ([int]$entry.ImageIndex)
}
$setupImage=$metadata | Where-Object { $_.ImageName -match 'Windows Setup' } | Select-Object -First 1
if(-not $setupImage){
    # Windows installation media normally stores the Setup environment at index 2.
    # Never guess at index 1 (plain WinPE) because that would create a bootable shell
    # without Windows Setup.
    $setupImage=$metadata | Where-Object ImageIndex -eq 2 | Select-Object -First 1
}
if(-not $setupImage -or $setupImage.Architecture -notmatch 'x64'){
    return [pscustomobject]@{
        Shrunk=$false;Reason='A matching x64 Windows Setup image could not be identified; original boot.wim retained.'
        BeforeBytes=$sourceBytes;AfterBytes=$sourceBytes;SavedBytes=0
        SourceIndex=$null;OutputIndex=$null;ImageName=$null;SHA256=(Get-FileHash -LiteralPath $BootWimPath -Algorithm SHA256).Hash
    }
}

$tempPath=$BootWimPath+'.rea-working.wim'
$backupPath=$BootWimPath+'.rea-original.wim'
foreach($path in @($tempPath,$backupPath)){
    if(Test-Path -LiteralPath $path){throw "Refusing to overwrite an existing boot-image work file: $path"}
}
try{
    Write-Host ("Compacting Windows Setup boot image: source index {0} ({1})" -f $setupImage.ImageIndex,$setupImage.ImageName) -ForegroundColor Cyan
    $args=@(
        '/Export-Image',
        ("/SourceImageFile:{0}" -f $BootWimPath),
        ("/SourceIndex:{0}" -f $setupImage.ImageIndex),
        ("/DestinationImageFile:{0}" -f $tempPath),
        '/Compress:max',
        '/Bootable',
        '/CheckIntegrity'
    )
    & dism.exe @args | Out-Host
    if($LASTEXITCODE -ne 0){throw "DISM boot.wim export failed with exit code $LASTEXITCODE."}
    if(-not (Test-Path -LiteralPath $tempPath -PathType Leaf)){throw 'DISM returned success but did not create the compact boot image.'}

    $newImages=@(Get-WindowsImage -ImagePath $tempPath -ErrorAction Stop)
    if($newImages.Count -ne 1){throw "Compact boot.wim must contain exactly one Setup image; found $($newImages.Count)."}
    $newMetadata=Get-REAImageMetadata -ImagePath $tempPath -Index 1
    if($newMetadata.ImageName -ne $setupImage.ImageName -or
       $newMetadata.Architecture -ne $setupImage.Architecture -or
       $newMetadata.Version -ne $setupImage.Version){
        throw 'Compact boot.wim metadata differs from the original Windows Setup index.'
    }

    $stream=[System.IO.File]::OpenRead($tempPath)
    try{
        $stream.Position=120
        $bootIndexBytes=New-Object byte[] 4
        $read=$stream.Read($bootIndexBytes,0,4)
    }finally{$stream.Dispose()}
    if($read -ne 4){throw 'Compact boot.wim header is incomplete.'}
    $bootIndex=[System.BitConverter]::ToUInt32($bootIndexBytes,0)
    if($bootIndex -ne 1){throw "Compact boot.wim is not marked bootable at index 1 (header index=$bootIndex)."}

    $newBytes=[int64](Get-Item -LiteralPath $tempPath).Length
    $newHash=(Get-FileHash -LiteralPath $tempPath -Algorithm SHA256).Hash
    if($newBytes -ge $sourceBytes){
        Write-Warning ("Compact boot image was not smaller ({0:N0} >= {1:N0} bytes); original kept." -f $newBytes,$sourceBytes)
        Remove-Item -LiteralPath $tempPath -Force
        return [pscustomobject]@{
            Shrunk=$false;Reason='The source Setup image was already as small or smaller.'
            BeforeBytes=$sourceBytes;AfterBytes=$sourceBytes;SavedBytes=0
            SourceIndex=[int]$setupImage.ImageIndex;OutputIndex=1;ImageName=$setupImage.ImageName
            CandidateBytes=$newBytes;SHA256=(Get-FileHash -LiteralPath $BootWimPath -Algorithm SHA256).Hash
        }
    }

    Move-Item -LiteralPath $BootWimPath -Destination $backupPath
    try{
        Move-Item -LiteralPath $tempPath -Destination $BootWimPath
        if([int64](Get-Item -LiteralPath $BootWimPath).Length -ne $newBytes){
            throw 'The replacement boot.wim size did not match the validated compact image.'
        }
        Remove-Item -LiteralPath $backupPath -Force
    }catch{
        if(Test-Path -LiteralPath $BootWimPath){Remove-Item -LiteralPath $BootWimPath -Force -ErrorAction SilentlyContinue}
        if(Test-Path -LiteralPath $backupPath){Move-Item -LiteralPath $backupPath -Destination $BootWimPath -Force}
        throw
    }

    Write-Host ("boot.wim reduced: {0:N0} -> {1:N0} bytes (saved {2:N0})." -f $sourceBytes,$newBytes,($sourceBytes-$newBytes)) -ForegroundColor Green
    [pscustomobject]@{
        Shrunk=$true;Reason='Exported a single bootable Windows Setup index with maximum compression.'
        BeforeBytes=$sourceBytes;AfterBytes=$newBytes;SavedBytes=[int64]($sourceBytes-$newBytes)
        SourceIndex=[int]$setupImage.ImageIndex;OutputIndex=1;ImageName=$setupImage.ImageName;SHA256=$newHash
    }
}catch{
    if(Test-Path -LiteralPath $tempPath){Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue}
    if((Test-Path -LiteralPath $backupPath) -and -not (Test-Path -LiteralPath $BootWimPath)){
        Move-Item -LiteralPath $backupPath -Destination $BootWimPath -Force
    }
    throw
}
