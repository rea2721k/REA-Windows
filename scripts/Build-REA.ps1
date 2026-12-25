[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path $_ -PathType Leaf})][string]$SourceIso,
    [Parameter(Mandatory=$true)][ValidateRange(1,50)][int]$ImageIndex,
    [Parameter(Mandatory=$true)][string]$OutputIso,
    [string]$SourceMediaPath,
    [string]$WorkRoot = (Join-Path $PSScriptRoot '..\work')
)
$ErrorActionPreference = 'Stop'

# Resolve and protect every build output before extracting media or servicing the image.
$sourceIsoFullPath=[IO.Path]::GetFullPath($SourceIso)
$outputIsoFullPath=[IO.Path]::GetFullPath($OutputIso)
if([string]::Equals($sourceIsoFullPath,$outputIsoFullPath,[StringComparison]::OrdinalIgnoreCase)){
    throw 'The output ISO path cannot be the same as the source ISO path.'
}
$OutputIso=$outputIsoFullPath
$reportDirectory=Split-Path -Parent $OutputIso
$reportBaseName=[IO.Path]::GetFileNameWithoutExtension($OutputIso)
if([string]::IsNullOrWhiteSpace($reportBaseName)){throw 'The output ISO must have a valid filename.'}
$reportPath=Join-Path $reportDirectory ($reportBaseName+'.BuildReport.json')
if(Test-Path -LiteralPath $OutputIso){
    throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
}
if(Test-Path -LiteralPath $reportPath){
    throw "Refusing to overwrite an existing build report. Choose a new output filename: $reportPath"
}
$reaConfigPath=Join-Path $PSScriptRoot '..\config\rea.json'
if(-not (Test-Path -LiteralPath $reaConfigPath)){throw "REA build configuration is missing: $reaConfigPath"}
try{$reaConfig=Get-Content -LiteralPath $reaConfigPath -Raw | ConvertFrom-Json -ErrorAction Stop}catch{throw "REA build configuration is invalid: $($_.Exception.Message)"}
foreach($requiredConfigName in @('RemoveWinRE','RemoveConsumerProvisionedApps','ResetBaseDefault','RemoveLanguageCompanionCapabilities','RemoveNetFx3SetupPayloadDefault','ShrinkBootImageDefault')){
    if($null -eq $reaConfig.$requiredConfigName){throw "REA build configuration is missing required setting: $requiredConfigName"}
}
$keepWinRE=-not [bool]$reaConfig.RemoveWinRE
$skipAppCleanup=-not [bool]$reaConfig.RemoveConsumerProvisionedApps
$ResetBase=[bool]$reaConfig.ResetBaseDefault
$removeLanguageCompanionCapabilities=[bool]$reaConfig.RemoveLanguageCompanionCapabilities
$omitNetFx3SetupPayload=[bool]$reaConfig.RemoveNetFx3SetupPayloadDefault
$shrinkBootImage=[bool]$reaConfig.ShrinkBootImageDefault
function Assert-Admin {
    $p=[Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Run from an elevated PowerShell session.'}
}
Assert-Admin
Import-Module Dism -ErrorAction Stop
$imageMetadataScript=Join-Path $PSScriptRoot 'Get-REAImageMetadata.ps1'
if(-not (Test-Path -LiteralPath $imageMetadataScript)){throw "REA image metadata helper is missing: $imageMetadataScript"}
. $imageMetadataScript
$enablementScript=Join-Path $PSScriptRoot 'Install-REA-26H2Enablement.ps1'
if(-not (Test-Path -LiteralPath $enablementScript)){throw "REA 26H2 enablement helper missing: $enablementScript"}
. $enablementScript
$oscdimg=(Get-Command oscdimg.exe -ErrorAction SilentlyContinue).Source
if(-not $oscdimg){
    $adkKey='HKLM:\SOFTWARE\Microsoft\Windows Kits\Installed Roots'
    $adk=Get-ItemProperty $adkKey -ErrorAction SilentlyContinue
    $kitsRoot=if($adk.KitsRoot10){$adk.KitsRoot10}else{'C:\Program Files (x86)\Windows Kits\10\'}
    $candidate=Join-Path $kitsRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg\oscdimg.exe'
    if(Test-Path $candidate){$oscdimg=$candidate;$env:Path=(Split-Path $candidate -Parent)+';'+$env:Path}
}
if(-not $oscdimg){throw 'oscdimg.exe not found. Run scripts\Install-REA-BuildHost.ps1 first.'}
$sourceHash=(Get-FileHash -LiteralPath $SourceIso -Algorithm SHA256).Hash
$sourceIsoBytes=[int64](Get-Item -LiteralPath $SourceIso).Length
$null=New-Item -ItemType Directory -Force -Path $WorkRoot
$work=(Resolve-Path $WorkRoot).Path
if(-not $SourceMediaPath){
    $SourceMediaPath=Join-Path $work 'SourceMedia'
    $sourceHelper=Join-Path $PSScriptRoot 'Prepare-REA-SourceMedia.ps1'
    if(-not (Test-Path -LiteralPath $sourceHelper)){throw "ISO extraction helper missing: $sourceHelper"}
    & $sourceHelper -SourceIso $SourceIso -DestinationPath $SourceMediaPath | Out-Null
}
$SourceMediaPath=[IO.Path]::GetFullPath($SourceMediaPath)
if(-not (Test-Path -LiteralPath $SourceMediaPath -PathType Container)){throw "Extracted source media path not found: $SourceMediaPath"}
$mountDir=Join-Path $work 'Mount'; $stage=Join-Path $work 'ISO'
$wim=Join-Path $work 'install.wim'; $esd=Join-Path $stage 'sources\install.esd'
# Remove only generated staging outputs from a previous build; never touch the source ISO or output ISO.
if(Test-Path $mountDir){
    try {
        $mountedState=Get-WindowsImage -Mounted -ErrorAction SilentlyContinue | Where-Object MountPath -eq $mountDir
        if($mountedState){Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}
    } catch {}
    Remove-Item -LiteralPath $mountDir -Recurse -Force
}
if(Test-Path $stage){Remove-Item -LiteralPath $stage -Recurse -Force}
if(Test-Path $wim){Remove-Item -LiteralPath $wim -Force}
New-Item -ItemType Directory -Force -Path $mountDir,$stage | Out-Null
$mounted=$false
try {
    Write-Host "Copying extracted Windows media into build staging: $SourceMediaPath" -ForegroundColor Cyan
    robocopy $SourceMediaPath $stage /E /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS | Out-Null
    if($LASTEXITCODE -ge 8){throw "Robocopy failed: $LASTEXITCODE"}
    # Remove only recognized .NET Framework 3.5 on-demand CABs.
    # Preserve unrelated SxS payloads; the optional NetFx3 feature remains online-installable.
    $netFx3PayloadPath=Join-Path $stage 'sources\sxs'
    $netFx3PayloadBytes=[int64]0
    $netFx3PayloadFiles=0
    $netFx3PayloadOmitted=$false
    $netFx3OtherFilesPreserved=0
    if($omitNetFx3SetupPayload -and (Test-Path -LiteralPath $netFx3PayloadPath -PathType Container)){
        $netFx3Files=@(Get-ChildItem -LiteralPath $netFx3PayloadPath -File -Recurse -Force)
        $netFx3Candidates=@($netFx3Files | Where-Object { $_.Name -match '^microsoft-windows-netfx3-ondemand-package.*\.cab
    $installSource=Join-Path $stage 'sources\install.wim'
    if(-not (Test-Path $installSource)){$installSource=Join-Path $stage 'sources\install.esd'}
    if(-not (Test-Path $installSource)){throw 'Extracted source has no install.wim or install.esd.'}
    $sourceInstallImageBytes=[int64](Get-Item -LiteralPath $installSource).Length
    $sourceInstallImageName=Split-Path -Leaf $installSource
    $images=@(Get-WindowsImage -ImagePath $installSource -ErrorAction Stop)
    $imageEntry=$images | Where-Object ImageIndex -eq $ImageIndex | Select-Object -First 1
    if(-not $imageEntry){throw "Image index not found. Available: $($images.ImageIndex -join ', ')"}
    $imageMetadata=Get-REAImageMetadata -ImagePath $installSource -Index $ImageIndex
    if($imageMetadata.ImageName -notmatch '^Windows 11' -or $imageMetadata.Architecture -notmatch 'x64'){
        throw ("Expected a Windows 11 x64 client image; found {0}, architecture={1}." -f $imageMetadata.ImageName,$imageMetadata.Architecture)
    }
    $sourceBaseState=Get-REA26H2BaseState -Version $imageMetadata.Version
    Write-Host ("Selected image base state: {0}" -f $sourceBaseState) -ForegroundColor Cyan
    $image=[pscustomobject]@{
        ImageIndex=$imageMetadata.ImageIndex
        ImageName=$imageMetadata.ImageName
        Architecture=$imageMetadata.Architecture
        Version=$imageMetadata.Version
        Edition=$imageMetadata.Edition
    }
    # Convert the selected source WIM/ESD image to a single-index working WIM.
    # Use DISM CLI because the PowerShell wrapper does not support Recovery/ESD export compression.
    $workingExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $installSource),
      ("/SourceIndex:{0}" -f $ImageIndex),
      ("/DestinationImageFile:{0}" -f $wim),
      '/Compress:max',
      '/CheckIntegrity'
    )
    & dism.exe @workingExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM working WIM export failed: $LASTEXITCODE"}
    $workingMetadata=Get-REAImageMetadata -ImagePath $wim -Index 1
    if($workingMetadata.ImageName -notmatch '^Windows 11' -or $workingMetadata.Architecture -notmatch 'x64'){
        throw ("Exported working WIM is not a Windows 11 x64 client image: {0}, {1}." -f $workingMetadata.ImageName,$workingMetadata.Architecture)
    }
    $workingBaseState=Get-REA26H2BaseState -Version $workingMetadata.Version
    if($workingBaseState -ne $sourceBaseState){
        throw ("Working WIM base state changed unexpectedly: source={0}, working={1}." -f $sourceBaseState,$workingBaseState)
    }
    $workingImage=[pscustomobject]@{
        ImageIndex=1;ImageName=$workingMetadata.ImageName
        Architecture=$workingMetadata.Architecture;Version=$workingMetadata.Version
        Edition=$workingMetadata.Edition
    }
    Remove-Item $installSource -Force
    $image=$workingImage
    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
    $mounted=$true
    $ekbApplied=$false
    $ekbPackageInfo=$null
    if($sourceBaseState -eq '24H2-Requires-KB5121794'){
        Write-Host '24H2 source meets the KB5124010 prerequisite. Converting the selected image to 26H2 with KB5121794...' -ForegroundColor Cyan
        $ekbCache=Join-Path $work 'Packages'
        $ekbLog=Join-Path $work 'KB5121794-DISM.log'
        $ekbPackageInfo=Add-REA26H2EnablementPackage -MountPath $mountDir -CachePath $ekbCache -LogPath $ekbLog
        $ekbApplied=$true
        Write-Host 'KB5121794 was accepted by offline DISM servicing.' -ForegroundColor Green
    }
    $optimizerScript=Join-Path $PSScriptRoot 'Optimize-REA-Image.ps1'
    if(-not (Test-Path -LiteralPath $optimizerScript)){throw "REA offline image optimizer is missing: $optimizerScript"}
    Write-Host 'Applying the configured REA MAX LEAN offline image profile...' -ForegroundColor Cyan
    $optimizationResult=& $optimizerScript -MountPath $mountDir -KeepWinRE:$keepWinRE -SkipAppCleanup:$skipAppCleanup -RemoveLanguageCompanionCapabilities:$removeLanguageCompanionCapabilities -ResetBase:$ResetBase
    if(-not $optimizationResult){throw 'REA image optimization did not return a completion report.'}
    Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
    $mounted=$false
    if(Test-Path $esd){Remove-Item -LiteralPath $esd -Force}
    $esdExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $wim),
      '/SourceIndex:1',
      ("/DestinationImageFile:{0}" -f $esd),
      '/Compress:recovery',
      '/CheckIntegrity'
    )
    & dism.exe @esdExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM Recovery-compressed ESD export failed: $LASTEXITCODE"}
    & dism.exe /Get-WimInfo ("/WimFile:{0}" -f $esd) /Index:1 | Out-Null
    if($LASTEXITCODE -ne 0){throw 'The generated ESD failed DISM image validation.'}
    $finalImages=@(Get-WindowsImage -ImagePath $esd -ErrorAction Stop)
    if($finalImages.Count -ne 1){throw "REA ISO must contain exactly one Windows image; found $($finalImages.Count)."}
    $finalMetadata=Get-REAImageMetadata -ImagePath $esd -Index 1
    if($finalMetadata.ImageName -ne $image.ImageName){throw "Final ESD image '$($finalMetadata.ImageName)' does not match the selected edition '$($image.ImageName)'."}
    if($finalMetadata.Architecture -notmatch 'x64'){
        throw ("Final ESD metadata is not x64: {0}, {1}." -f $finalMetadata.ImageName,$finalMetadata.Architecture)
    }
    $finalBaseState=Get-REA26H2BaseState -Version $finalMetadata.Version
    if($finalBaseState -eq '24H2-Requires-KB5121794' -and -not $ekbApplied){
        throw 'Final ESD still has a 24H2 base and no KB5121794 enablement package was applied. Refusing to label this image as 26H2.'
    }
    Remove-Item $wim -Force
    $oemRoot=Join-Path $stage 'sources\$OEM$'
    $target=Join-Path $oemRoot '$1\rea-installer'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach($name in @('Install-Apps.ps1','Install-Drivers.ps1','Apply-PostInstall.ps1','Test-REA.ps1','Compact-REA.ps1','Start-REA-Installer.ps1','Start-REA-Installer.cmd','Capture-Latency.ps1')){
      Copy-Item (Join-Path $PSScriptRoot $name) $target -Force
    }
    foreach($folder in @('Apps','Drivers\Incoming','Tools','Config','Logs','Backups')){
      New-Item -ItemType Directory -Force -Path (Join-Path $target $folder) | Out-Null
    }
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'Config\apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'Config\drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\rea.json') (Join-Path $target 'Config\rea.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'Tools\REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Tools\Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Capture-Latency.ps1') (Join-Path $target 'Tools\Capture-Latency.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Install-REA-PerformanceTools.ps1') (Join-Path $target 'Tools\Install-REA-PerformanceTools.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $stage 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $stage 'Prepare-REA-Disk.cmd') -Force
    $setupScripts=Join-Path $oemRoot '$$\Setup\Scripts'
    New-Item -ItemType Directory -Force -Path $setupScripts | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'SetupComplete.cmd') $setupScripts -Force
    # Ensure REA policies also run in specialize for OEM Home/Pro installs where SetupComplete may be skipped.
    $unattendPath=Join-Path $stage 'autounattend.xml'
    $unattend=@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Apply REA MAX LEAN policies</Description>
          <Path>powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\rea-installer\Apply-PostInstall.ps1 -FromSetup</Path>
          <WillReboot>Never</WillReboot>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@
    Set-Content -LiteralPath $unattendPath -Value $unattend -Encoding UTF8
    $manifest=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceIso=(Split-Path $SourceIso -Leaf);SourceSha256=$sourceHash
      ImageIndex=$ImageIndex;ImageName=$image.ImageName;BaseImageVersion=$image.Version
      TargetRelease='Windows 11 26H2'
      EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageSha256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      RemoveWinRE=[bool]$reaConfig.RemoveWinRE
      SkipAppCleanup=[bool]$skipAppCleanup
      ResetBase=[bool]$ResetBase
      RemoveLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      ShrinkBootImage=[bool]$shrinkBootImage
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $target 'build-manifest.json') -Encoding UTF8
    $bootWimPath=Join-Path $stage 'sources\boot.wim'
    $bootOptimizer=Join-Path $PSScriptRoot 'Optimize-REA-BootImage.ps1'
    if($shrinkBootImage){
        if(-not (Test-Path -LiteralPath $bootOptimizer)){throw "REA boot-image optimizer is missing: $bootOptimizer"}
        $bootOptimization=@(& $bootOptimizer -BootWimPath $bootWimPath)
        if(-not $bootOptimization){throw 'Boot image optimization returned no result.'}
        $bootOptimization=$bootOptimization | Select-Object -Last 1
        if(-not $bootOptimization.PSObject.Properties['AfterBytes']){throw 'Boot image optimization result is incomplete.'}
    }else{
        $currentBootBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
        $currentBootHash=(Get-FileHash -LiteralPath $bootWimPath -Algorithm SHA256).Hash
        $bootOptimization=[pscustomobject]@{
            Shrunk=$false;Reason='Disabled by config/rea.json.'
            BeforeBytes=$currentBootBytes;AfterBytes=$currentBootBytes;SavedBytes=0
            SourceIndex=$null;OutputIndex=$null;ImageName=$null;SHA256=$currentBootHash
        }
    }
    Write-Host ("boot.wim: {0:N0} -> {1:N0} bytes; saved {2:N0} bytes." -f $bootOptimization.BeforeBytes,$bootOptimization.AfterBytes,$bootOptimization.SavedBytes) -ForegroundColor Cyan
    $boot=Join-Path $stage 'boot\etfsboot.com'; $efi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
    if(-not (Test-Path $boot) -or -not (Test-Path $efi)){throw 'ISO boot files are missing.'}
    $outDir=Split-Path $OutputIso -Parent
    if($outDir){New-Item -ItemType Directory -Force -Path $outDir | Out-Null}
    if(Test-Path -LiteralPath $OutputIso){
        throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
    }
    $bootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $boot,$efi)
    $oscdimgArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$bootArg,$stage,$OutputIso)
    & $oscdimg @oscdimgArgs
    if($LASTEXITCODE -ne 0){throw "oscdimg failed: $LASTEXITCODE"}
    $out=Get-Item $OutputIso
    $outHash=(Get-FileHash -LiteralPath $out.FullName -Algorithm SHA256).Hash
    $stageFiles=@(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
    $stagedMediaBytes=[int64](($stageFiles | Measure-Object -Property Length -Sum).Sum)
    $installEsdBytes=[int64](Get-Item -LiteralPath $esd).Length
    $bootWimBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
    $otherSetupFilesBytes=[int64]($stagedMediaBytes-$installEsdBytes-$bootWimBytes)
    $largestSetupFiles=@($stageFiles | Sort-Object Length -Descending | Select-Object -First 25 | ForEach-Object {
        [pscustomobject]@{Path=$_.FullName.Substring($stage.Length).TrimStart('\');Bytes=[int64]$_.Length}
    })
    $topLevelDirectories=@(Get-ChildItem -LiteralPath $stage -Directory -Force | ForEach-Object {
        $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force)
        [pscustomobject]@{Directory=$_.Name;Bytes=[int64](($directoryFiles | Measure-Object Length -Sum).Sum);Files=$directoryFiles.Count}
    } | Sort-Object Bytes -Descending)
    $buildReport=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceISO=(Split-Path $SourceIso -Leaf);SourceSHA256=$sourceHash;SourceISOBytes=$sourceIsoBytes
      SourceInstallImage=$sourceInstallImageName;SourceInstallImageBytes=$sourceInstallImageBytes
      Edition=$image.ImageName;BaseImageVersion=$image.Version;FinalServicedImageVersion=$finalMetadata.Version
      TargetRelease='Windows 11 26H2';EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageApplied=[bool]$ekbApplied;EnablementPackageState=$(if($ekbPackageInfo){$ekbPackageInfo.PackageState}else{'Native 26H2 image'})
      EnablementPackageSHA256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      ResetBaseApplied=[bool]$ResetBase
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
      SkippedOptionalFeatures=@($optimizationResult.SkippedOptionalFeatures)
      InstalledCapabilitiesBeforeCleanup=@($optimizationResult.InstalledCapabilitiesBeforeCleanup)
      RemovedLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      InstallESDBytes=$installEsdBytes;BootWimBytes=$bootWimBytes
      BootWimBeforeBytes=[int64]$bootOptimization.BeforeBytes;BootWimAfterBytes=[int64]$bootOptimization.AfterBytes
      BootWimSavedBytes=[int64]$bootOptimization.SavedBytes;BootWimShrunk=[bool]$bootOptimization.Shrunk
      BootWimOptimizationEnabled=[bool]$shrinkBootImage;BootWimShrinkReason=[string]$bootOptimization.Reason
      OtherSetupFilesBytes=$otherSetupFilesBytes;StagedMediaBytes=$stagedMediaBytes
      LargestSetupFiles=$largestSetupFiles;TopLevelDirectorySizes=$topLevelDirectories
      SourceInstallImageReductionBytes=[int64]($sourceInstallImageBytes-$installEsdBytes)
      ISOSizeReductionBytes=[int64]($sourceIsoBytes-$out.Length)
      ISOSizeReductionPercent=$(if($sourceIsoBytes -gt 0){[math]::Round((($sourceIsoBytes-$out.Length)/$sourceIsoBytes)*100,2)}else{0})
      OutputISO=$out.FullName;OutputBytes=$out.Length;OutputGB=[math]::Round($out.Length/1GB,3);OutputSHA256=$outHash
      RecoveryImageRemoved=[bool]$reaConfig.RemoveWinRE
    }
    if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite an existing build report: $reportPath"}
    $buildReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host "REA ISO created: $($out.FullName) | $([math]::Round($out.Length/1GB,2)) GB" -ForegroundColor Green
    Write-Host "SHA256: $outHash" -ForegroundColor Green
    Write-Host "Build report: $reportPath" -ForegroundColor Green
}
finally {
    if($mounted){try{Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}catch{}}
}
 })
        $netFx3OtherFiles=@($netFx3Files | Where-Object { $_.Name -notmatch '^microsoft-windows-netfx3-ondemand-package.*\.cab
    $installSource=Join-Path $stage 'sources\install.wim'
    if(-not (Test-Path $installSource)){$installSource=Join-Path $stage 'sources\install.esd'}
    if(-not (Test-Path $installSource)){throw 'Extracted source has no install.wim or install.esd.'}
    $sourceInstallImageBytes=[int64](Get-Item -LiteralPath $installSource).Length
    $sourceInstallImageName=Split-Path -Leaf $installSource
    $images=@(Get-WindowsImage -ImagePath $installSource -ErrorAction Stop)
    $imageEntry=$images | Where-Object ImageIndex -eq $ImageIndex | Select-Object -First 1
    if(-not $imageEntry){throw "Image index not found. Available: $($images.ImageIndex -join ', ')"}
    $imageMetadata=Get-REAImageMetadata -ImagePath $installSource -Index $ImageIndex
    if($imageMetadata.ImageName -notmatch '^Windows 11' -or $imageMetadata.Architecture -notmatch 'x64'){
        throw ("Expected a Windows 11 x64 client image; found {0}, architecture={1}." -f $imageMetadata.ImageName,$imageMetadata.Architecture)
    }
    $sourceBaseState=Get-REA26H2BaseState -Version $imageMetadata.Version
    Write-Host ("Selected image base state: {0}" -f $sourceBaseState) -ForegroundColor Cyan
    $image=[pscustomobject]@{
        ImageIndex=$imageMetadata.ImageIndex
        ImageName=$imageMetadata.ImageName
        Architecture=$imageMetadata.Architecture
        Version=$imageMetadata.Version
        Edition=$imageMetadata.Edition
    }
    # Convert the selected source WIM/ESD image to a single-index working WIM.
    # Use DISM CLI because the PowerShell wrapper does not support Recovery/ESD export compression.
    $workingExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $installSource),
      ("/SourceIndex:{0}" -f $ImageIndex),
      ("/DestinationImageFile:{0}" -f $wim),
      '/Compress:max',
      '/CheckIntegrity'
    )
    & dism.exe @workingExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM working WIM export failed: $LASTEXITCODE"}
    $workingMetadata=Get-REAImageMetadata -ImagePath $wim -Index 1
    if($workingMetadata.ImageName -notmatch '^Windows 11' -or $workingMetadata.Architecture -notmatch 'x64'){
        throw ("Exported working WIM is not a Windows 11 x64 client image: {0}, {1}." -f $workingMetadata.ImageName,$workingMetadata.Architecture)
    }
    $workingBaseState=Get-REA26H2BaseState -Version $workingMetadata.Version
    if($workingBaseState -ne $sourceBaseState){
        throw ("Working WIM base state changed unexpectedly: source={0}, working={1}." -f $sourceBaseState,$workingBaseState)
    }
    $workingImage=[pscustomobject]@{
        ImageIndex=1;ImageName=$workingMetadata.ImageName
        Architecture=$workingMetadata.Architecture;Version=$workingMetadata.Version
        Edition=$workingMetadata.Edition
    }
    Remove-Item $installSource -Force
    $image=$workingImage
    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
    $mounted=$true
    $ekbApplied=$false
    $ekbPackageInfo=$null
    if($sourceBaseState -eq '24H2-Requires-KB5121794'){
        Write-Host '24H2 source meets the KB5124010 prerequisite. Converting the selected image to 26H2 with KB5121794...' -ForegroundColor Cyan
        $ekbCache=Join-Path $work 'Packages'
        $ekbLog=Join-Path $work 'KB5121794-DISM.log'
        $ekbPackageInfo=Add-REA26H2EnablementPackage -MountPath $mountDir -CachePath $ekbCache -LogPath $ekbLog
        $ekbApplied=$true
        Write-Host 'KB5121794 was accepted by offline DISM servicing.' -ForegroundColor Green
    }
    $optimizerScript=Join-Path $PSScriptRoot 'Optimize-REA-Image.ps1'
    if(-not (Test-Path -LiteralPath $optimizerScript)){throw "REA offline image optimizer is missing: $optimizerScript"}
    Write-Host 'Applying the configured REA MAX LEAN offline image profile...' -ForegroundColor Cyan
    $optimizationResult=& $optimizerScript -MountPath $mountDir -KeepWinRE:$keepWinRE -SkipAppCleanup:$skipAppCleanup -RemoveLanguageCompanionCapabilities:$removeLanguageCompanionCapabilities -ResetBase:$ResetBase
    if(-not $optimizationResult){throw 'REA image optimization did not return a completion report.'}
    Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
    $mounted=$false
    if(Test-Path $esd){Remove-Item -LiteralPath $esd -Force}
    $esdExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $wim),
      '/SourceIndex:1',
      ("/DestinationImageFile:{0}" -f $esd),
      '/Compress:recovery',
      '/CheckIntegrity'
    )
    & dism.exe @esdExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM Recovery-compressed ESD export failed: $LASTEXITCODE"}
    & dism.exe /Get-WimInfo ("/WimFile:{0}" -f $esd) /Index:1 | Out-Null
    if($LASTEXITCODE -ne 0){throw 'The generated ESD failed DISM image validation.'}
    $finalImages=@(Get-WindowsImage -ImagePath $esd -ErrorAction Stop)
    if($finalImages.Count -ne 1){throw "REA ISO must contain exactly one Windows image; found $($finalImages.Count)."}
    $finalMetadata=Get-REAImageMetadata -ImagePath $esd -Index 1
    if($finalMetadata.ImageName -ne $image.ImageName){throw "Final ESD image '$($finalMetadata.ImageName)' does not match the selected edition '$($image.ImageName)'."}
    if($finalMetadata.Architecture -notmatch 'x64'){
        throw ("Final ESD metadata is not x64: {0}, {1}." -f $finalMetadata.ImageName,$finalMetadata.Architecture)
    }
    $finalBaseState=Get-REA26H2BaseState -Version $finalMetadata.Version
    if($finalBaseState -eq '24H2-Requires-KB5121794' -and -not $ekbApplied){
        throw 'Final ESD still has a 24H2 base and no KB5121794 enablement package was applied. Refusing to label this image as 26H2.'
    }
    Remove-Item $wim -Force
    $oemRoot=Join-Path $stage 'sources\$OEM$'
    $target=Join-Path $oemRoot '$1\rea-installer'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach($name in @('Install-Apps.ps1','Install-Drivers.ps1','Apply-PostInstall.ps1','Test-REA.ps1','Compact-REA.ps1','Start-REA-Installer.ps1','Start-REA-Installer.cmd','Capture-Latency.ps1')){
      Copy-Item (Join-Path $PSScriptRoot $name) $target -Force
    }
    foreach($folder in @('Apps','Drivers\Incoming','Tools','Config','Logs','Backups')){
      New-Item -ItemType Directory -Force -Path (Join-Path $target $folder) | Out-Null
    }
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'Config\apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'Config\drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\rea.json') (Join-Path $target 'Config\rea.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'Tools\REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Tools\Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Capture-Latency.ps1') (Join-Path $target 'Tools\Capture-Latency.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Install-REA-PerformanceTools.ps1') (Join-Path $target 'Tools\Install-REA-PerformanceTools.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $stage 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $stage 'Prepare-REA-Disk.cmd') -Force
    $setupScripts=Join-Path $oemRoot '$$\Setup\Scripts'
    New-Item -ItemType Directory -Force -Path $setupScripts | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'SetupComplete.cmd') $setupScripts -Force
    # Ensure REA policies also run in specialize for OEM Home/Pro installs where SetupComplete may be skipped.
    $unattendPath=Join-Path $stage 'autounattend.xml'
    $unattend=@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Apply REA MAX LEAN policies</Description>
          <Path>powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\rea-installer\Apply-PostInstall.ps1 -FromSetup</Path>
          <WillReboot>Never</WillReboot>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@
    Set-Content -LiteralPath $unattendPath -Value $unattend -Encoding UTF8
    $manifest=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceIso=(Split-Path $SourceIso -Leaf);SourceSha256=$sourceHash
      ImageIndex=$ImageIndex;ImageName=$image.ImageName;BaseImageVersion=$image.Version
      TargetRelease='Windows 11 26H2'
      EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageSha256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      RemoveWinRE=[bool]$reaConfig.RemoveWinRE
      SkipAppCleanup=[bool]$skipAppCleanup
      ResetBase=[bool]$ResetBase
      RemoveLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      ShrinkBootImage=[bool]$shrinkBootImage
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $target 'build-manifest.json') -Encoding UTF8
    $bootWimPath=Join-Path $stage 'sources\boot.wim'
    $bootOptimizer=Join-Path $PSScriptRoot 'Optimize-REA-BootImage.ps1'
    if($shrinkBootImage){
        if(-not (Test-Path -LiteralPath $bootOptimizer)){throw "REA boot-image optimizer is missing: $bootOptimizer"}
        $bootOptimization=@(& $bootOptimizer -BootWimPath $bootWimPath)
        if(-not $bootOptimization){throw 'Boot image optimization returned no result.'}
        $bootOptimization=$bootOptimization | Select-Object -Last 1
        if(-not $bootOptimization.PSObject.Properties['AfterBytes']){throw 'Boot image optimization result is incomplete.'}
    }else{
        $currentBootBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
        $currentBootHash=(Get-FileHash -LiteralPath $bootWimPath -Algorithm SHA256).Hash
        $bootOptimization=[pscustomobject]@{
            Shrunk=$false;Reason='Disabled by config/rea.json.'
            BeforeBytes=$currentBootBytes;AfterBytes=$currentBootBytes;SavedBytes=0
            SourceIndex=$null;OutputIndex=$null;ImageName=$null;SHA256=$currentBootHash
        }
    }
    Write-Host ("boot.wim: {0:N0} -> {1:N0} bytes; saved {2:N0} bytes." -f $bootOptimization.BeforeBytes,$bootOptimization.AfterBytes,$bootOptimization.SavedBytes) -ForegroundColor Cyan
    $boot=Join-Path $stage 'boot\etfsboot.com'; $efi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
    if(-not (Test-Path $boot) -or -not (Test-Path $efi)){throw 'ISO boot files are missing.'}
    $outDir=Split-Path $OutputIso -Parent
    if($outDir){New-Item -ItemType Directory -Force -Path $outDir | Out-Null}
    if(Test-Path -LiteralPath $OutputIso){
        throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
    }
    $bootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $boot,$efi)
    $oscdimgArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$bootArg,$stage,$OutputIso)
    & $oscdimg @oscdimgArgs
    if($LASTEXITCODE -ne 0){throw "oscdimg failed: $LASTEXITCODE"}
    $out=Get-Item $OutputIso
    $outHash=(Get-FileHash -LiteralPath $out.FullName -Algorithm SHA256).Hash
    $stageFiles=@(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
    $stagedMediaBytes=[int64](($stageFiles | Measure-Object -Property Length -Sum).Sum)
    $installEsdBytes=[int64](Get-Item -LiteralPath $esd).Length
    $bootWimBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
    $otherSetupFilesBytes=[int64]($stagedMediaBytes-$installEsdBytes-$bootWimBytes)
    $largestSetupFiles=@($stageFiles | Sort-Object Length -Descending | Select-Object -First 25 | ForEach-Object {
        [pscustomobject]@{Path=$_.FullName.Substring($stage.Length).TrimStart('\');Bytes=[int64]$_.Length}
    })
    $topLevelDirectories=@(Get-ChildItem -LiteralPath $stage -Directory -Force | ForEach-Object {
        $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force)
        [pscustomobject]@{Directory=$_.Name;Bytes=[int64](($directoryFiles | Measure-Object Length -Sum).Sum);Files=$directoryFiles.Count}
    } | Sort-Object Bytes -Descending)
    $buildReport=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceISO=(Split-Path $SourceIso -Leaf);SourceSHA256=$sourceHash;SourceISOBytes=$sourceIsoBytes
      SourceInstallImage=$sourceInstallImageName;SourceInstallImageBytes=$sourceInstallImageBytes
      Edition=$image.ImageName;BaseImageVersion=$image.Version;FinalServicedImageVersion=$finalMetadata.Version
      TargetRelease='Windows 11 26H2';EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageApplied=[bool]$ekbApplied;EnablementPackageState=$(if($ekbPackageInfo){$ekbPackageInfo.PackageState}else{'Native 26H2 image'})
      EnablementPackageSHA256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      ResetBaseApplied=[bool]$ResetBase
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
      SkippedOptionalFeatures=@($optimizationResult.SkippedOptionalFeatures)
      InstalledCapabilitiesBeforeCleanup=@($optimizationResult.InstalledCapabilitiesBeforeCleanup)
      RemovedLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      InstallESDBytes=$installEsdBytes;BootWimBytes=$bootWimBytes
      BootWimBeforeBytes=[int64]$bootOptimization.BeforeBytes;BootWimAfterBytes=[int64]$bootOptimization.AfterBytes
      BootWimSavedBytes=[int64]$bootOptimization.SavedBytes;BootWimShrunk=[bool]$bootOptimization.Shrunk
      BootWimOptimizationEnabled=[bool]$shrinkBootImage;BootWimShrinkReason=[string]$bootOptimization.Reason
      OtherSetupFilesBytes=$otherSetupFilesBytes;StagedMediaBytes=$stagedMediaBytes
      LargestSetupFiles=$largestSetupFiles;TopLevelDirectorySizes=$topLevelDirectories
      SourceInstallImageReductionBytes=[int64]($sourceInstallImageBytes-$installEsdBytes)
      ISOSizeReductionBytes=[int64]($sourceIsoBytes-$out.Length)
      ISOSizeReductionPercent=$(if($sourceIsoBytes -gt 0){[math]::Round((($sourceIsoBytes-$out.Length)/$sourceIsoBytes)*100,2)}else{0})
      OutputISO=$out.FullName;OutputBytes=$out.Length;OutputGB=[math]::Round($out.Length/1GB,3);OutputSHA256=$outHash
      RecoveryImageRemoved=[bool]$reaConfig.RemoveWinRE
    }
    if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite an existing build report: $reportPath"}
    $buildReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host "REA ISO created: $($out.FullName) | $([math]::Round($out.Length/1GB,2)) GB" -ForegroundColor Green
    Write-Host "SHA256: $outHash" -ForegroundColor Green
    Write-Host "Build report: $reportPath" -ForegroundColor Green
}
finally {
    if($mounted){try{Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}catch{}}
}
 })
        $netFx3OtherFilesPreserved=$netFx3OtherFiles.Count
        if($netFx3Candidates.Count -gt 0){
            $netFx3PayloadBytes=[int64](($netFx3Candidates | Measure-Object -Property Length -Sum).Sum)
            $netFx3PayloadFiles=$netFx3Candidates.Count
            foreach($netFx3File in $netFx3Candidates){
                Remove-Item -LiteralPath $netFx3File.FullName -Force
            }
            $netFx3PayloadOmitted=$true
            $remainingSxsFiles=@(Get-ChildItem -LiteralPath $netFx3PayloadPath -File -Recurse -Force)
            if($remainingSxsFiles.Count -eq 0){
                Remove-Item -LiteralPath $netFx3PayloadPath -Recurse -Force
            }
            Write-Host ("Omitted local .NET 3.5 setup source: {0} files, {1:N0} bytes. Preserved {2} unrelated SxS files. The optional feature can be installed later through Windows Update." -f $netFx3PayloadFiles,$netFx3PayloadBytes,$netFx3OtherFilesPreserved) -ForegroundColor Yellow
        }elseif($netFx3Files.Count -gt 0){
            Write-Warning 'No recognized NetFx3 CAB files were found in sources\sxs; preserving all SxS payloads.'
        }
    }
    $installSource=Join-Path $stage 'sources\install.wim'
    if(-not (Test-Path $installSource)){$installSource=Join-Path $stage 'sources\install.esd'}
    if(-not (Test-Path $installSource)){throw 'Extracted source has no install.wim or install.esd.'}
    $sourceInstallImageBytes=[int64](Get-Item -LiteralPath $installSource).Length
    $sourceInstallImageName=Split-Path -Leaf $installSource
    $images=@(Get-WindowsImage -ImagePath $installSource -ErrorAction Stop)
    $imageEntry=$images | Where-Object ImageIndex -eq $ImageIndex | Select-Object -First 1
    if(-not $imageEntry){throw "Image index not found. Available: $($images.ImageIndex -join ', ')"}
    $imageMetadata=Get-REAImageMetadata -ImagePath $installSource -Index $ImageIndex
    if($imageMetadata.ImageName -notmatch '^Windows 11' -or $imageMetadata.Architecture -notmatch 'x64'){
        throw ("Expected a Windows 11 x64 client image; found {0}, architecture={1}." -f $imageMetadata.ImageName,$imageMetadata.Architecture)
    }
    $sourceBaseState=Get-REA26H2BaseState -Version $imageMetadata.Version
    Write-Host ("Selected image base state: {0}" -f $sourceBaseState) -ForegroundColor Cyan
    $image=[pscustomobject]@{
        ImageIndex=$imageMetadata.ImageIndex
        ImageName=$imageMetadata.ImageName
        Architecture=$imageMetadata.Architecture
        Version=$imageMetadata.Version
        Edition=$imageMetadata.Edition
    }
    # Convert the selected source WIM/ESD image to a single-index working WIM.
    # Use DISM CLI because the PowerShell wrapper does not support Recovery/ESD export compression.
    $workingExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $installSource),
      ("/SourceIndex:{0}" -f $ImageIndex),
      ("/DestinationImageFile:{0}" -f $wim),
      '/Compress:max',
      '/CheckIntegrity'
    )
    & dism.exe @workingExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM working WIM export failed: $LASTEXITCODE"}
    $workingMetadata=Get-REAImageMetadata -ImagePath $wim -Index 1
    if($workingMetadata.ImageName -notmatch '^Windows 11' -or $workingMetadata.Architecture -notmatch 'x64'){
        throw ("Exported working WIM is not a Windows 11 x64 client image: {0}, {1}." -f $workingMetadata.ImageName,$workingMetadata.Architecture)
    }
    $workingBaseState=Get-REA26H2BaseState -Version $workingMetadata.Version
    if($workingBaseState -ne $sourceBaseState){
        throw ("Working WIM base state changed unexpectedly: source={0}, working={1}." -f $sourceBaseState,$workingBaseState)
    }
    $workingImage=[pscustomobject]@{
        ImageIndex=1;ImageName=$workingMetadata.ImageName
        Architecture=$workingMetadata.Architecture;Version=$workingMetadata.Version
        Edition=$workingMetadata.Edition
    }
    Remove-Item $installSource -Force
    $image=$workingImage
    Mount-WindowsImage -ImagePath $wim -Index 1 -Path $mountDir -CheckIntegrity | Out-Null
    $mounted=$true
    $ekbApplied=$false
    $ekbPackageInfo=$null
    if($sourceBaseState -eq '24H2-Requires-KB5121794'){
        Write-Host '24H2 source meets the KB5124010 prerequisite. Converting the selected image to 26H2 with KB5121794...' -ForegroundColor Cyan
        $ekbCache=Join-Path $work 'Packages'
        $ekbLog=Join-Path $work 'KB5121794-DISM.log'
        $ekbPackageInfo=Add-REA26H2EnablementPackage -MountPath $mountDir -CachePath $ekbCache -LogPath $ekbLog
        $ekbApplied=$true
        Write-Host 'KB5121794 was accepted by offline DISM servicing.' -ForegroundColor Green
    }
    $optimizerScript=Join-Path $PSScriptRoot 'Optimize-REA-Image.ps1'
    if(-not (Test-Path -LiteralPath $optimizerScript)){throw "REA offline image optimizer is missing: $optimizerScript"}
    Write-Host 'Applying the configured REA MAX LEAN offline image profile...' -ForegroundColor Cyan
    $optimizationResult=& $optimizerScript -MountPath $mountDir -KeepWinRE:$keepWinRE -SkipAppCleanup:$skipAppCleanup -RemoveLanguageCompanionCapabilities:$removeLanguageCompanionCapabilities -ResetBase:$ResetBase
    if(-not $optimizationResult){throw 'REA image optimization did not return a completion report.'}
    Dismount-WindowsImage -Path $mountDir -Save -CheckIntegrity | Out-Null
    $mounted=$false
    if(Test-Path $esd){Remove-Item -LiteralPath $esd -Force}
    $esdExportArgs=@(
      '/Export-Image',
      ("/SourceImageFile:{0}" -f $wim),
      '/SourceIndex:1',
      ("/DestinationImageFile:{0}" -f $esd),
      '/Compress:recovery',
      '/CheckIntegrity'
    )
    & dism.exe @esdExportArgs
    if($LASTEXITCODE -ne 0){throw "DISM Recovery-compressed ESD export failed: $LASTEXITCODE"}
    & dism.exe /Get-WimInfo ("/WimFile:{0}" -f $esd) /Index:1 | Out-Null
    if($LASTEXITCODE -ne 0){throw 'The generated ESD failed DISM image validation.'}
    $finalImages=@(Get-WindowsImage -ImagePath $esd -ErrorAction Stop)
    if($finalImages.Count -ne 1){throw "REA ISO must contain exactly one Windows image; found $($finalImages.Count)."}
    $finalMetadata=Get-REAImageMetadata -ImagePath $esd -Index 1
    if($finalMetadata.ImageName -ne $image.ImageName){throw "Final ESD image '$($finalMetadata.ImageName)' does not match the selected edition '$($image.ImageName)'."}
    if($finalMetadata.Architecture -notmatch 'x64'){
        throw ("Final ESD metadata is not x64: {0}, {1}." -f $finalMetadata.ImageName,$finalMetadata.Architecture)
    }
    $finalBaseState=Get-REA26H2BaseState -Version $finalMetadata.Version
    if($finalBaseState -eq '24H2-Requires-KB5121794' -and -not $ekbApplied){
        throw 'Final ESD still has a 24H2 base and no KB5121794 enablement package was applied. Refusing to label this image as 26H2.'
    }
    Remove-Item $wim -Force
    $oemRoot=Join-Path $stage 'sources\$OEM$'
    $target=Join-Path $oemRoot '$1\rea-installer'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach($name in @('Install-Apps.ps1','Install-Drivers.ps1','Apply-PostInstall.ps1','Test-REA.ps1','Compact-REA.ps1','Start-REA-Installer.ps1','Start-REA-Installer.cmd','Capture-Latency.ps1')){
      Copy-Item (Join-Path $PSScriptRoot $name) $target -Force
    }
    foreach($folder in @('Apps','Drivers\Incoming','Tools','Config','Logs','Backups')){
      New-Item -ItemType Directory -Force -Path (Join-Path $target $folder) | Out-Null
    }
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\apps.json') (Join-Path $target 'Config\apps.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\drivers.json') (Join-Path $target 'Config\drivers.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\config\rea.json') (Join-Path $target 'Config\rea.json') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $target 'Tools\REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $target 'Tools\Prepare-REA-Disk.cmd') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Capture-Latency.ps1') (Join-Path $target 'Tools\Capture-Latency.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot 'Install-REA-PerformanceTools.ps1') (Join-Path $target 'Tools\Install-REA-PerformanceTools.ps1') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\REA-NoRecoveryLayout.txt') (Join-Path $stage 'REA-NoRecoveryLayout.txt') -Force
    Copy-Item (Join-Path $PSScriptRoot '..\tools\Prepare-REA-Disk.cmd') (Join-Path $stage 'Prepare-REA-Disk.cmd') -Force
    $setupScripts=Join-Path $oemRoot '$$\Setup\Scripts'
    New-Item -ItemType Directory -Force -Path $setupScripts | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'SetupComplete.cmd') $setupScripts -Force
    # Ensure REA policies also run in specialize for OEM Home/Pro installs where SetupComplete may be skipped.
    $unattendPath=Join-Path $stage 'autounattend.xml'
    $unattend=@'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend" xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand wcm:action="add">
          <Order>1</Order>
          <Description>Apply REA MAX LEAN policies</Description>
          <Path>powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\rea-installer\Apply-PostInstall.ps1 -FromSetup</Path>
          <WillReboot>Never</WillReboot>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@
    Set-Content -LiteralPath $unattendPath -Value $unattend -Encoding UTF8
    $manifest=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceIso=(Split-Path $SourceIso -Leaf);SourceSha256=$sourceHash
      ImageIndex=$ImageIndex;ImageName=$image.ImageName;BaseImageVersion=$image.Version
      TargetRelease='Windows 11 26H2'
      EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageSha256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      RemoveWinRE=[bool]$reaConfig.RemoveWinRE
      SkipAppCleanup=[bool]$skipAppCleanup
      ResetBase=[bool]$ResetBase
      RemoveLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      ShrinkBootImage=[bool]$shrinkBootImage
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $target 'build-manifest.json') -Encoding UTF8
    $bootWimPath=Join-Path $stage 'sources\boot.wim'
    $bootOptimizer=Join-Path $PSScriptRoot 'Optimize-REA-BootImage.ps1'
    if($shrinkBootImage){
        if(-not (Test-Path -LiteralPath $bootOptimizer)){throw "REA boot-image optimizer is missing: $bootOptimizer"}
        $bootOptimization=@(& $bootOptimizer -BootWimPath $bootWimPath)
        if(-not $bootOptimization){throw 'Boot image optimization returned no result.'}
        $bootOptimization=$bootOptimization | Select-Object -Last 1
        if(-not $bootOptimization.PSObject.Properties['AfterBytes']){throw 'Boot image optimization result is incomplete.'}
    }else{
        $currentBootBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
        $currentBootHash=(Get-FileHash -LiteralPath $bootWimPath -Algorithm SHA256).Hash
        $bootOptimization=[pscustomobject]@{
            Shrunk=$false;Reason='Disabled by config/rea.json.'
            BeforeBytes=$currentBootBytes;AfterBytes=$currentBootBytes;SavedBytes=0
            SourceIndex=$null;OutputIndex=$null;ImageName=$null;SHA256=$currentBootHash
        }
    }
    Write-Host ("boot.wim: {0:N0} -> {1:N0} bytes; saved {2:N0} bytes." -f $bootOptimization.BeforeBytes,$bootOptimization.AfterBytes,$bootOptimization.SavedBytes) -ForegroundColor Cyan
    $boot=Join-Path $stage 'boot\etfsboot.com'; $efi=Join-Path $stage 'efi\microsoft\boot\efisys.bin'
    if(-not (Test-Path $boot) -or -not (Test-Path $efi)){throw 'ISO boot files are missing.'}
    $outDir=Split-Path $OutputIso -Parent
    if($outDir){New-Item -ItemType Directory -Force -Path $outDir | Out-Null}
    if(Test-Path -LiteralPath $OutputIso){
        throw "Refusing to overwrite an existing ISO. Choose a new output filename: $OutputIso"
    }
    $bootArg=('-bootdata:2#p0,e,b"{0}"#pEF,e,b"{1}"' -f $boot,$efi)
    $oscdimgArgs=@('-m','-o','-u2','-udfver102','-lREAMAXLEAN',$bootArg,$stage,$OutputIso)
    & $oscdimg @oscdimgArgs
    if($LASTEXITCODE -ne 0){throw "oscdimg failed: $LASTEXITCODE"}
    $out=Get-Item $OutputIso
    $outHash=(Get-FileHash -LiteralPath $out.FullName -Algorithm SHA256).Hash
    $stageFiles=@(Get-ChildItem -LiteralPath $stage -File -Recurse -Force)
    $stagedMediaBytes=[int64](($stageFiles | Measure-Object -Property Length -Sum).Sum)
    $installEsdBytes=[int64](Get-Item -LiteralPath $esd).Length
    $bootWimBytes=[int64](Get-Item -LiteralPath $bootWimPath).Length
    $otherSetupFilesBytes=[int64]($stagedMediaBytes-$installEsdBytes-$bootWimBytes)
    $largestSetupFiles=@($stageFiles | Sort-Object Length -Descending | Select-Object -First 25 | ForEach-Object {
        [pscustomobject]@{Path=$_.FullName.Substring($stage.Length).TrimStart('\');Bytes=[int64]$_.Length}
    })
    $topLevelDirectories=@(Get-ChildItem -LiteralPath $stage -Directory -Force | ForEach-Object {
        $directoryFiles=@(Get-ChildItem -LiteralPath $_.FullName -File -Recurse -Force)
        [pscustomobject]@{Directory=$_.Name;Bytes=[int64](($directoryFiles | Measure-Object Length -Sum).Sum);Files=$directoryFiles.Count}
    } | Sort-Object Bytes -Descending)
    $buildReport=[ordered]@{
      Project='REA';Version='0.4.1-prebuild';BuildDate=(Get-Date).ToString('o')
      SourceISO=(Split-Path $SourceIso -Leaf);SourceSHA256=$sourceHash;SourceISOBytes=$sourceIsoBytes
      SourceInstallImage=$sourceInstallImageName;SourceInstallImageBytes=$sourceInstallImageBytes
      Edition=$image.ImageName;BaseImageVersion=$image.Version;FinalServicedImageVersion=$finalMetadata.Version
      TargetRelease='Windows 11 26H2';EnablementPackage=$(if($ekbApplied){'KB5121794'}else{'Already 26H2'})
      EnablementPackageApplied=[bool]$ekbApplied;EnablementPackageState=$(if($ekbPackageInfo){$ekbPackageInfo.PackageState}else{'Native 26H2 image'})
      EnablementPackageSHA256=$(if($ekbPackageInfo){$ekbPackageInfo.SHA256}else{$null})
      ResetBaseApplied=[bool]$ResetBase
      RemovedProvisionedApps=@($optimizationResult.RemovedProvisionedApps)
      RemovedCapabilities=@($optimizationResult.RemovedCapabilities)
      RemovedOptionalFeatures=@($optimizationResult.RemovedOptionalFeatures)
      SkippedOptionalFeatures=@($optimizationResult.SkippedOptionalFeatures)
      InstalledCapabilitiesBeforeCleanup=@($optimizationResult.InstalledCapabilitiesBeforeCleanup)
      RemovedLanguageCompanionCapabilities=[bool]$removeLanguageCompanionCapabilities
      NetFx3SetupPayloadOmitted=[bool]$netFx3PayloadOmitted
      NetFx3SetupPayloadFilesOmitted=[int]$netFx3PayloadFiles
      NetFx3SetupPayloadBytesOmitted=[int64]$netFx3PayloadBytes
      InstallESDBytes=$installEsdBytes;BootWimBytes=$bootWimBytes
      BootWimBeforeBytes=[int64]$bootOptimization.BeforeBytes;BootWimAfterBytes=[int64]$bootOptimization.AfterBytes
      BootWimSavedBytes=[int64]$bootOptimization.SavedBytes;BootWimShrunk=[bool]$bootOptimization.Shrunk
      BootWimOptimizationEnabled=[bool]$shrinkBootImage;BootWimShrinkReason=[string]$bootOptimization.Reason
      OtherSetupFilesBytes=$otherSetupFilesBytes;StagedMediaBytes=$stagedMediaBytes
      LargestSetupFiles=$largestSetupFiles;TopLevelDirectorySizes=$topLevelDirectories
      SourceInstallImageReductionBytes=[int64]($sourceInstallImageBytes-$installEsdBytes)
      ISOSizeReductionBytes=[int64]($sourceIsoBytes-$out.Length)
      ISOSizeReductionPercent=$(if($sourceIsoBytes -gt 0){[math]::Round((($sourceIsoBytes-$out.Length)/$sourceIsoBytes)*100,2)}else{0})
      OutputISO=$out.FullName;OutputBytes=$out.Length;OutputGB=[math]::Round($out.Length/1GB,3);OutputSHA256=$outHash
      RecoveryImageRemoved=[bool]$reaConfig.RemoveWinRE
    }
    if(Test-Path -LiteralPath $reportPath){throw "Refusing to overwrite an existing build report: $reportPath"}
    $buildReport | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $reportPath -Encoding UTF8
    Write-Host "REA ISO created: $($out.FullName) | $([math]::Round($out.Length/1GB,2)) GB" -ForegroundColor Green
    Write-Host "SHA256: $outHash" -ForegroundColor Green
    Write-Host "Build report: $reportPath" -ForegroundColor Green
}
finally {
    if($mounted){try{Dismount-WindowsImage -Path $mountDir -Discard | Out-Null}catch{}}
}
