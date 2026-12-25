[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [ValidateSet('BeforeCleanup','AfterCleanup')][string]$Phase='AfterCleanup'
)

$ErrorActionPreference='Stop'
foreach($commandName in @(
    'Get-AppxProvisionedPackage',
    'Get-WindowsCapability',
    'Get-WindowsOptionalFeature',
    'Get-WindowsPackage',
    'Get-WindowsDriver'
)){
    if(-not (Get-Command $commandName -ErrorAction SilentlyContinue)){
        throw "Required DISM inventory cmdlet is unavailable: $commandName"
    }
}

function Get-REATopLevelPayloadInventory {
    param(
        [Parameter(Mandatory=$true)][string]$Name,
        [Parameter(Mandatory=$true)][string]$Path
    )

    $rootPath=$Path.TrimEnd([char[]]@([char]92,[char]47))
    $reportedPath=$rootPath
    if($rootPath.StartsWith($MountPath,[StringComparison]::OrdinalIgnoreCase)){
        $reportedPath=$rootPath.Substring($MountPath.Length).TrimStart([char[]]@([char]92,[char]47))
    }
    $exists=Test-Path -LiteralPath $rootPath -PathType Container
    $totalFiles=[int64]0
    $totalBytes=[int64]0
    $enumerationErrors=@()
    $folders=@{}

    if($exists){
        Get-ChildItem -LiteralPath $rootPath -File -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable +enumerationErrors |
            ForEach-Object {
                $totalFiles=[int64]($totalFiles+1)
                $totalBytes=[int64]($totalBytes+[int64]$_.Length)
                $relativePath=$_.FullName.Substring($rootPath.Length).TrimStart([char[]]@([char]92,[char]47))
                $topFolder=($relativePath -split '[\\/]')[0]
                if([string]::IsNullOrWhiteSpace($topFolder)){$topFolder='<root>'}
                if(-not $folders.ContainsKey($topFolder)){
                    $folders[$topFolder]=[pscustomobject]@{
                        Name=[string]$topFolder
                        FileCount=[int64]0
                        Bytes=[int64]0
                    }
                }
                $folderMeasure=$folders[$topFolder]
                $folderMeasure.FileCount=[int64]($folderMeasure.FileCount+1)
                $folderMeasure.Bytes=[int64]($folderMeasure.Bytes+[int64]$_.Length)
            }
    }

    $topFolders=@($folders.Values | Sort-Object Bytes -Descending)
    $errorDetails=@($enumerationErrors | ForEach-Object {
        $record=$_
        [pscustomobject]@{
            Path=[string]$record.TargetObject
            Category=[string]$record.CategoryInfo.Category
            ErrorId=[string]$record.FullyQualifiedErrorId
            ExceptionType=[string]$record.Exception.GetType().FullName
            Message=[string]$record.Exception.Message
        }
    })
    [pscustomobject]@{
        Measure=[pscustomobject]@{
            Name=$Name
            Path=$reportedPath
            Exists=[bool]$exists
            FileCount=[int64]$totalFiles
            Bytes=[int64]$totalBytes
        }
        InventoryComplete=([int]$enumerationErrors.Count -eq 0)
        EnumerationErrorCount=[int]$enumerationErrors.Count
        EnumerationErrors=$errorDetails
        TopLevelFolderCount=[int]$topFolders.Count
        TopFolders=$topFolders
    }
}

function Get-REAPathMeasure {
    param([Parameter(Mandatory=$true)][string]$Name,[Parameter(Mandatory=$true)][string]$Path)

    $reportedPath=$Path
    if($Path.StartsWith($MountPath,[StringComparison]::OrdinalIgnoreCase)){
        $reportedPath=$Path.Substring($MountPath.Length).TrimStart('\\')
    }
    $item=Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if(-not $item){
        return [pscustomobject]@{Name=$Name;Path=$reportedPath;Exists=$false;FileCount=[int64]0;Bytes=[int64]0}
    }
    if($item.PSIsContainer){
        $measure=Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue |
            Measure-Object -Property Length -Sum
        $fileCount=[int64]$measure.Count
        $bytes=[int64]0
        if($null -ne $measure.Sum){$bytes=[int64]$measure.Sum}
    }else{
        $fileCount=[int64]1
        $bytes=[int64]$item.Length
    }
    [pscustomobject]@{Name=$Name;Path=$reportedPath;Exists=$true;FileCount=$fileCount;Bytes=$bytes}
}

$provisionedApps=@(Get-AppxProvisionedPackage -Path $MountPath -ErrorAction Stop)
$capabilities=@(Get-WindowsCapability -Path $MountPath -Name '*' -ErrorAction Stop)
$optionalFeatures=@(Get-WindowsOptionalFeature -Path $MountPath -FeatureName '*' -ErrorAction Stop)
$packages=@(Get-WindowsPackage -Path $MountPath -ErrorAction Stop)
$drivers=@(Get-WindowsDriver -Path $MountPath -All -ErrorAction Stop)

$legacyClassPattern='(?i)^(Modem|Image|Infrared|Floppy|FloppyDisk|Biometric)$'
$legacyDrivers=@($drivers | Where-Object { [string]$_.ClassName -match $legacyClassPattern })
$installedPackages=@($packages | Where-Object { [string]$_.PackageState -match 'Installed|Install Pending|Staged' })
$edgeRelatedPackages=@($installedPackages | Where-Object { [string]$_.PackageName -match '(?i)(MicrosoftEdge|EdgeUpdate|EdgeChromium|EdgeWebView|(?:^|[-_.])Edge(?:[-_.~]|$))' })
$edgeRelatedProvisionedApps=@($provisionedApps | Where-Object { [string]$_.DisplayName -match '(?i)MicrosoftEdge|EdgeBrowser|EdgeWebView' })
$installedCapabilities=@($capabilities | Where-Object State -eq 'Installed')
$enabledFeatures=@($optionalFeatures | Where-Object State -eq 'Enabled')

$winSxsInventory=Get-REATopLevelPayloadInventory -Name 'WinSxS' -Path (Join-Path $MountPath 'Windows\WinSxS')
$systemAppsInventory=Get-REATopLevelPayloadInventory -Name 'SystemApps' -Path (Join-Path $MountPath 'Windows\SystemApps')
$directoryCandidates=@(
    [pscustomobject]@{Name='WindowsApps';Path=(Join-Path $MountPath 'Program Files\WindowsApps')},
    [pscustomobject]@{Name='DriverStoreFileRepository';Path=(Join-Path $MountPath 'Windows\System32\DriverStore\FileRepository')},
    [pscustomobject]@{Name='WindowsFonts';Path=(Join-Path $MountPath 'Windows\Fonts')}
)
$directorySizes=@(foreach($candidate in $directoryCandidates){
    Get-REAPathMeasure -Name $candidate.Name -Path $candidate.Path
})
$directorySizes+= $winSxsInventory.Measure
$directorySizes+= $systemAppsInventory.Measure
$directorySizes=@($directorySizes | Sort-Object Name)

$targetCandidates=@(
    [pscustomobject]@{Name='EdgeBrowserX86';Path=(Join-Path $MountPath 'Program Files (x86)\Microsoft\Edge\Application')},
    [pscustomobject]@{Name='EdgeBrowserX64';Path=(Join-Path $MountPath 'Program Files\Microsoft\Edge\Application')},
    [pscustomobject]@{Name='EdgeWebView2X86';Path=(Join-Path $MountPath 'Program Files (x86)\Microsoft\EdgeWebView\Application')},
    [pscustomobject]@{Name='EdgeWebView2X64';Path=(Join-Path $MountPath 'Program Files\Microsoft\EdgeWebView\Application')},
    [pscustomobject]@{Name='OneDriveClientX86';Path=(Join-Path $MountPath 'Program Files (x86)\Microsoft OneDrive')},
    [pscustomobject]@{Name='OneDriveClientX64';Path=(Join-Path $MountPath 'Program Files\Microsoft OneDrive')},
    [pscustomobject]@{Name='OneDriveSetupSystem32';Path=(Join-Path $MountPath 'Windows\System32\OneDriveSetup.exe')},
    [pscustomobject]@{Name='OneDriveSetupSysWOW64';Path=(Join-Path $MountPath 'Windows\SysWOW64\OneDriveSetup.exe')}
)
$targetPayloads=@(foreach($candidate in $targetCandidates){
    Get-REAPathMeasure -Name $candidate.Name -Path $candidate.Path
})

$driverClassSummary=@(
    $legacyDrivers |
        Group-Object -Property ClassName |
        Sort-Object Name |
        ForEach-Object {
            [pscustomobject]@{ClassName=[string]$_.Name;PackageCount=[int]$_.Count}
        }
)

[pscustomobject]@{
    Phase=$Phase
    SizeMeasurement='Logical file-length sum; hard-linked files may be counted more than once.'
    Summary=[pscustomobject]@{
        ProvisionedAppxCount=[int]$provisionedApps.Count
        InstalledCapabilityCount=[int]$installedCapabilities.Count
        EnabledOptionalFeatureCount=[int]$enabledFeatures.Count
        InstalledPackageCount=[int]$installedPackages.Count
        EdgeRelatedInstalledPackageCount=[int]$edgeRelatedPackages.Count
        EdgeRelatedProvisionedAppCount=[int]$edgeRelatedProvisionedApps.Count
        WinSxSTopLevelFolderCount=[int]$winSxsInventory.TopLevelFolderCount
        WinSxSInventoryComplete=[bool]$winSxsInventory.InventoryComplete
        SystemAppsTopLevelFolderCount=[int]$systemAppsInventory.TopLevelFolderCount
        SystemAppsInventoryComplete=[bool]$systemAppsInventory.InventoryComplete
        DriverPackageCount=[int]$drivers.Count
        TargetLegacyDriverPackageCount=[int]$legacyDrivers.Count
    }
    ProvisionedApps=@($provisionedApps | ForEach-Object {
        [pscustomobject]@{DisplayName=[string]$_.DisplayName;PackageName=[string]$_.PackageName;Version=[string]$_.Version}
    })
    InstalledCapabilities=@($installedCapabilities | ForEach-Object {
        [pscustomobject]@{Name=[string]$_.Name;State=[string]$_.State}
    })
    EnabledOptionalFeatures=@($enabledFeatures | ForEach-Object {
        [pscustomobject]@{FeatureName=[string]$_.FeatureName;State=[string]$_.State}
    })
    EdgeRelatedInstalledPackages=@($edgeRelatedPackages | ForEach-Object {
        [pscustomobject]@{PackageName=[string]$_.PackageName;PackageState=[string]$_.PackageState;ReleaseType=[string]$_.ReleaseType}
    })
    EdgeRelatedProvisionedApps=@($edgeRelatedProvisionedApps | ForEach-Object {
        [pscustomobject]@{DisplayName=[string]$_.DisplayName;PackageName=[string]$_.PackageName;Version=[string]$_.Version}
    })
    InstalledPackages=@($installedPackages | ForEach-Object {
        [pscustomobject]@{PackageName=[string]$_.PackageName;PackageState=[string]$_.PackageState;ReleaseType=[string]$_.ReleaseType}
    })
    TargetLegacyDrivers=@($legacyDrivers | ForEach-Object {
        [pscustomobject]@{
            Driver=[string]$_.Driver
            ClassName=[string]$_.ClassName
            ProviderName=[string]$_.ProviderName
            Inbox=[bool]$_.Inbox
            BootCritical=[bool]$_.BootCritical
        }
    })
    TargetLegacyDriverClasses=$driverClassSummary
    DirectorySizes=$directorySizes
    WinSxSInventoryComplete=[bool]$winSxsInventory.InventoryComplete
    WinSxSEnumerationErrorCount=[int]$winSxsInventory.EnumerationErrorCount
    WinSxSEnumerationErrors=@($winSxsInventory.EnumerationErrors)
    WinSxSTopFolders=@($winSxsInventory.TopFolders | Select-Object -First 100)
    SystemAppsInventoryComplete=[bool]$systemAppsInventory.InventoryComplete
    SystemAppsEnumerationErrorCount=[int]$systemAppsInventory.EnumerationErrorCount
    SystemAppsTopFolders=@($systemAppsInventory.TopFolders | Select-Object -First 100)
    TargetPayloads=$targetPayloads
}
