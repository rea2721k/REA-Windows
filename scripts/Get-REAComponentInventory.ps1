[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Container})][string]$MountPath,
    [ValidateSet('BeforeCleanup','AfterCleanup')][string]$Phase='AfterCleanup'
)

$ErrorActionPreference='Stop'
$reparseInfoScript=Join-Path $PSScriptRoot 'Get-REAReparseInfo.ps1'
if(-not (Test-Path -LiteralPath $reparseInfoScript -PathType Leaf)){throw "Reparse-point helper is missing: $reparseInfoScript"}
. $reparseInfoScript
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

function Get-REAWebView2RuntimeInventory {
    # Microsoft documents the Evergreen runtime as Application\\<version>\\msedgewebview2.exe.
    # Probe only that exact layout instead of recursively walking every runtime payload file.
    $roots=@(
        'Program Files (x86)\\Microsoft\\EdgeWebView\\Application',
        'Program Files\\Microsoft\\EdgeWebView\\Application'
    )
    $probes=New-Object System.Collections.Generic.List[object]
    $executables=New-Object System.Collections.Generic.List[object]

    foreach($relativeRoot in $roots){
        $root=Join-Path $MountPath $relativeRoot
        $probeErrors=New-Object System.Collections.Generic.List[object]
        $reparsePaths=New-Object System.Collections.Generic.List[object]
        $runtimePaths=New-Object System.Collections.Generic.List[object]
        $directoriesSeen=[int64]0
        $rootExists=$false
        $rootIsReparse=$false
        $status='NotPresent'
        $rootAttributes=$null
        try {
            $rootAttributes=[IO.File]::GetAttributes($root)
            $rootExists=$true
        } catch [System.IO.FileNotFoundException] {
            $status='NotPresent'
        } catch [System.IO.DirectoryNotFoundException] {
            $status='NotPresent'
        } catch {
            $status='RootProbeError'
            $probeErrors.Add([pscustomobject]@{Path=$root;Message=$_.Exception.Message})
        }

        if($rootExists){
            $rootIsReparse=(($rootAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
            $rootIsDirectory=(($rootAttributes -band [IO.FileAttributes]::Directory) -ne 0)
            if($rootIsReparse){
                $status='RootIsReparsePoint'
                $reparsePaths.Add($root)
            } elseif(-not $rootIsDirectory){
                $status='RootIsNotDirectory'
            } else {
                $status='RuntimeExecutableNotFound'
                $versionEntries=$null
                try {
                    $versionEntries=[IO.Directory]::GetFileSystemEntries($root)
                } catch {
                    $probeErrors.Add([pscustomobject]@{Path=$root;Message=$_.Exception.Message})
                    $versionEntries=@()
                }

                foreach($entry in $versionEntries){
                    $attributes=$null
                    try {
                        $attributes=[IO.File]::GetAttributes($entry)
                    } catch {
                        $probeErrors.Add([pscustomobject]@{Path=$entry;Message=$_.Exception.Message})
                        continue
                    }
                    $isDirectory=(($attributes -band [IO.FileAttributes]::Directory) -ne 0)
                    $isReparse=(($attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
                    if($isReparse){
                        try {
                            $reparseInfo=Get-REAReparseInfo -Path $entry
                        } catch {
                            $probeErrors.Add([pscustomobject]@{Path=$entry;Message=$_.Exception.Message})
                            continue
                        }
                        if($isDirectory -or -not $reparseInfo.TreatAsFile){
                            $reparsePaths.Add($reparseInfo)
                            continue
                        }
                    }
                    if(-not $isDirectory){continue}
                    $directoriesSeen++

                    $runtimePath=Join-Path $entry 'msedgewebview2.exe'
                    $runtimeAttributes=$null
                    try {
                        $runtimeAttributes=[IO.File]::GetAttributes($runtimePath)
                    } catch [System.IO.FileNotFoundException] {
                        continue
                    } catch [System.IO.DirectoryNotFoundException] {
                        continue
                    } catch {
                        $probeErrors.Add([pscustomobject]@{Path=$runtimePath;Message=$_.Exception.Message})
                        continue
                    }
                    $runtimeIsDirectory=(($runtimeAttributes -band [IO.FileAttributes]::Directory) -ne 0)
                    $runtimeIsReparse=(($runtimeAttributes -band [IO.FileAttributes]::ReparsePoint) -ne 0)
                    if($runtimeIsDirectory){continue}
                    if($runtimeIsReparse){
                        try {
                            $runtimeReparseInfo=Get-REAReparseInfo -Path $runtimePath
                        } catch {
                            $probeErrors.Add([pscustomobject]@{Path=$runtimePath;Message=$_.Exception.Message})
                            continue
                        }
                        if(-not $runtimeReparseInfo.TreatAsFile){
                            $reparsePaths.Add($runtimeReparseInfo)
                            continue
                        }
                    }

                    try {
                        $length=[int64]([IO.FileInfo]::new($runtimePath).Length)
                        if($length -le 0){throw 'Runtime executable has zero length.'}
                    } catch {
                        $probeErrors.Add([pscustomobject]@{Path=$runtimePath;Message=$_.Exception.Message})
                        continue
                    }
                    $fileVersion=''
                    $productVersion=''
                    try {
                        $versionInfo=[Diagnostics.FileVersionInfo]::GetVersionInfo($runtimePath)
                        $fileVersion=[string]$versionInfo.FileVersion
                        $productVersion=[string]$versionInfo.ProductVersion
                    } catch {
                        $probeErrors.Add([pscustomobject]@{Path=$runtimePath;Message=$_.Exception.Message})
                    }
                    $relativeExecutablePath=$runtimePath.Substring($MountPath.Length).TrimStart([char[]]@([char]92,[char]47))
                    $record=[pscustomobject]@{
                        RelativePath=$relativeExecutablePath
                        Bytes=$length
                        FileVersion=$fileVersion
                        ProductVersion=$productVersion
                    }
                    $runtimePaths.Add($record)
                    $executables.Add($record)
                }
                if($runtimePaths.Count -gt 0){$status='RuntimeExecutableConfirmed'}
                elseif($probeErrors.Count -gt 0){$status='EnumerationIncomplete'}
            }
        }

        $probes.Add([pscustomobject]@{
            RelativePath=$relativeRoot
            Exists=[bool]$rootExists
            RootIsReparsePoint=[bool]$rootIsReparse
            Status=$status
            FilesSeen=[int64]$runtimePaths.Count
            DirectoriesSeen=[int64]$directoriesSeen
            RuntimeExecutables=@($runtimePaths.ToArray())
            ReparsePointPaths=@($reparsePaths.ToArray())
            Errors=@($probeErrors.ToArray())
        })
    }

    # Some Windows components use an OS-serviced WebView2 binary from System32.
    # Treat it as a separate exact probe; never recurse through System32.
    $system32Runtime=Join-Path $MountPath 'Windows\\System32\\msedgewebview2.exe'
    try {
        $system32Attributes=[IO.File]::GetAttributes($system32Runtime)
        if(($system32Attributes -band [IO.FileAttributes]::Directory) -eq 0){
            $system32Length=[int64]([IO.FileInfo]::new($system32Runtime).Length)
            if($system32Length -gt 0){
                $system32Version=[Diagnostics.FileVersionInfo]::GetVersionInfo($system32Runtime)
                $system32Record=[pscustomobject]@{
                    RelativePath='Windows\\System32\\msedgewebview2.exe'
                    Bytes=$system32Length
                    FileVersion=[string]$system32Version.FileVersion
                    ProductVersion=[string]$system32Version.ProductVersion
                }
                if(-not @($executables | Where-Object RelativePath -eq $system32Record.RelativePath).Count){
                    $executables.Add($system32Record)
                }
            }
        }
    } catch [System.IO.FileNotFoundException] {
    } catch [System.IO.DirectoryNotFoundException] {
    } catch {
        $probes.Add([pscustomobject]@{
            RelativePath='Windows\\System32\\msedgewebview2.exe'
            Exists=$false
            RootIsReparsePoint=$false
            Status='System32ProbeError'
            FilesSeen=[int64]0
            DirectoriesSeen=[int64]0
            RuntimeExecutables=@()
            ReparsePointPaths=@()
            Errors=@([pscustomobject]@{Path=$system32Runtime;Message=$_.Exception.Message})
        })
    }

    [pscustomobject]@{
        RuntimeExecutables=@($executables.ToArray())
        RootProbes=@($probes.ToArray())
        Confirmed=([int]$executables.Count -gt 0)
    }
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
$webView2Capabilities=@($capabilities | Where-Object { [string]$_.Name -match '(?i)^Edge\.Webview2\.Platform' })
$webView2RelatedPackages=@($installedPackages | Where-Object { [string]$_.PackageName -match '(?i)(WebView|EdgeWebView|MicrosoftEdge|EdgeChromium)' })
$webView2RuntimeInventory=Get-REAWebView2RuntimeInventory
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
        WebView2RuntimeExecutableCount=[int]$webView2RuntimeInventory.RuntimeExecutables.Count
        WebView2RuntimeConfirmed=[bool]$webView2RuntimeInventory.Confirmed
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
    WebView2RelatedInstalledPackages=@($webView2RelatedPackages | ForEach-Object {
        [pscustomobject]@{PackageName=[string]$_.PackageName;PackageState=[string]$_.PackageState;ReleaseType=[string]$_.ReleaseType}
    })
    WebView2Capabilities=@($webView2Capabilities | ForEach-Object {
        [pscustomobject]@{Name=[string]$_.Name;State=[string]$_.State}
    })
    WebView2RuntimeInventory=$webView2RuntimeInventory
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
