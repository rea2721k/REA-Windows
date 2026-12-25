[CmdletBinding()]
param([switch]$FromSetup,[switch]$Force)

$ErrorActionPreference='Continue'
$root='C:\rea-installer'
$configPath=Join-Path $root 'Config\rea.json'
$logRoot=Join-Path $root 'Logs'
$completionMarker=Join-Path $logRoot 'postinstall-complete.flag'

if((Test-Path -LiteralPath $completionMarker) -and -not $Force){
    Write-Host 'REA post-install policies already applied.' -ForegroundColor Green
    return
}

New-Item -ItemType Directory -Force -Path $logRoot,(Join-Path $root 'Drivers\Incoming') | Out-Null
Start-Transcript -Path (Join-Path $logRoot 'postinstall.log') -Append | Out-Null

try {
    if(-not (Test-Path -LiteralPath $configPath)){
        throw "REA configuration was not found: $configPath"
    }
    try {
        $config=Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        throw "REA configuration JSON is invalid: $($_.Exception.Message)"
    }

    # Set the installed Windows device name to the project's configured name.
    $computerName=if($config.ComputerName){[string]$config.ComputerName}else{'rea'}
    if($env:COMPUTERNAME -ne $computerName){
        try {Rename-Computer -NewName $computerName -Force -ErrorAction Stop}
        catch {Write-Warning "Computer name will need to be set to '$computerName' manually: $($_.Exception.Message)"}
    }

    # Keep UAC/LUA enabled for Store and application compatibility, while
    # suppressing elevation prompts for the primary administrator account.
    $sys='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    New-Item -Path $sys -Force | Out-Null
    $uac=$config.UAC
    New-ItemProperty -Path $sys -Name EnableLUA -PropertyType DWord -Value ([int]$uac.EnableLUA) -Force | Out-Null
    New-ItemProperty -Path $sys -Name ConsentPromptBehaviorAdmin -PropertyType DWord -Value ([int]$uac.ConsentPromptBehaviorAdmin) -Force | Out-Null
    if($null -ne $uac.ConsentPromptBehaviorUser){
        New-ItemProperty -Path $sys -Name ConsentPromptBehaviorUser -PropertyType DWord -Value ([int]$uac.ConsentPromptBehaviorUser) -Force | Out-Null
    }

    # Windows Pro cannot use the Enterprise/Education "diagnostic data off"
    # setting. Keep Pro at Required diagnostic data; suppress optional logs,
    # full dumps, feedback prompts and diagnostic-data personalization.
    $dc='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
    New-Item -Path $dc -Force | Out-Null
    $editionName=''
    try {
        $manifestPath=Join-Path $root 'build-manifest.json'
        if(Test-Path -LiteralPath $manifestPath){
            $editionName=(Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json).ImageName
        }
    } catch {}

    $telemetry=$config.Telemetry
    if([string]$telemetry.AllowTelemetry -eq 'EditionAwareMinimum'){
        $telemetryLevel=if($editionName -match 'Enterprise|Education') {0} else {1}
    } else {
        $telemetryLevel=[int]$telemetry.AllowTelemetry
        if($telemetryLevel -notin @(0,1)){throw "Unsupported REA diagnostic-data level: $telemetryLevel"}
        if($telemetryLevel -eq 0 -and $editionName -notmatch 'Enterprise|Education'){
            $telemetryLevel=1
        }
    }
    New-ItemProperty -Path $dc -Name AllowTelemetry -PropertyType DWord -Value $telemetryLevel -Force | Out-Null
    if($telemetry.DisableFeedbackNotifications){
        New-ItemProperty -Path $dc -Name DoNotShowFeedbackNotifications -PropertyType DWord -Value 1 -Force | Out-Null
    }
    if($telemetry.LimitDiagnosticLogCollection){
        New-ItemProperty -Path $dc -Name LimitDiagnosticLogCollection -PropertyType DWord -Value 1 -Force | Out-Null
    }
    if($telemetry.LimitDumpCollection){
        New-ItemProperty -Path $dc -Name LimitDumpCollection -PropertyType DWord -Value 1 -Force | Out-Null
    }
    if($telemetry.DisableTailoredExperiences){
        New-ItemProperty -Path $dc -Name DisableTailoredExperiencesWithDiagnosticData -PropertyType DWord -Value 1 -Force | Out-Null
    }

    if($telemetry.DisableAdvertisingId){
        $advertising='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'
        New-Item -Path $advertising -Force | Out-Null
        New-ItemProperty -Path $advertising -Name DisabledByGroupPolicy -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Turn off consumer recommendations, Copilot and Widgets; do not touch
    # Windows Update, Defender, Store, WebView2 or core platform services.
    $cloud='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
    New-Item -Path $cloud -Force | Out-Null
    New-ItemProperty -Path $cloud -Name DisableWindowsConsumerFeatures -PropertyType DWord -Value 1 -Force | Out-Null
    $copilot='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'
    New-Item -Path $copilot -Force | Out-Null
    New-ItemProperty -Path $copilot -Name TurnOffWindowsCopilot -PropertyType DWord -Value 1 -Force | Out-Null
    $dsh='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'
    New-Item -Path $dsh -Force | Out-Null
    New-ItemProperty -Path $dsh -Name AllowNewsAndInterests -PropertyType DWord -Value 0 -Force | Out-Null

    if($config.DisableNotificationCenter){
        # Hide Notifications and Action Center from the taskbar; toast delivery remains a Windows feature.
        $notificationPolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
        New-Item -Path $notificationPolicy -Force | Out-Null
        New-ItemProperty -Path $notificationPolicy -Name DisableNotificationCenter -PropertyType DWord -Value 1 -Force | Out-Null
    }

    if($config.DisableBiometrics){
        # Disable biometric authentication without removing the camera stack or PIN sign-in.
        $biometricPolicy='HKLM:\SOFTWARE\Policies\Microsoft\Biometrics'
        New-Item -Path $biometricPolicy -Force | Out-Null
        New-ItemProperty -Path $biometricPolicy -Name Enabled -PropertyType DWord -Value 0 -Force | Out-Null
        $biometricCredentialPolicy=Join-Path $biometricPolicy 'Credential Provider'
        New-Item -Path $biometricCredentialPolicy -Force | Out-Null
        New-ItemProperty -Path $biometricCredentialPolicy -Name Enabled -PropertyType DWord -Value 0 -Force | Out-Null
        $helloBiometricPolicy='HKLM:\SOFTWARE\Policies\Microsoft\PassportForWork\Biometrics'
        New-Item -Path $helloBiometricPolicy -Force | Out-Null
        New-ItemProperty -Path $helloBiometricPolicy -Name UseBiometrics -PropertyType DWord -Value 0 -Force | Out-Null
        try {
            $biometricService=Get-Service -Name 'WbioSrvc' -ErrorAction SilentlyContinue
            if($biometricService){
                if($biometricService.Status -ne 'Stopped'){Stop-Service -Name 'WbioSrvc' -Force -ErrorAction Stop}
                Set-Service -Name 'WbioSrvc' -StartupType Disabled -ErrorAction Stop
            }
        } catch {
            Write-Warning "Windows Biometric Service could not be disabled: $($_.Exception.Message)"
        }
    }

    if($config.HideOptionalFeaturesUI){
        # Apply the documented user policy to the Default profile so new users
        # cannot open the Optional Features / Turn Windows Features on or off UI.
        $defaultUserHivePath='C:\Users\Default\NTUSER.DAT'
        if(Test-Path -LiteralPath $defaultUserHivePath -PathType Leaf){
            $defaultHiveName='REA_DEFAULT_POSTINSTALL'
            $defaultHiveLoaded=$false
            try {
                & reg.exe load "HKU\$defaultHiveName" $defaultUserHivePath | Out-Null
                if($LASTEXITCODE -ne 0){throw "Could not load Default profile hive (exit $LASTEXITCODE)."}
                $defaultHiveLoaded=$true
                $defaultProgramPolicy="Registry::HKEY_USERS\$defaultHiveName\Software\Microsoft\Windows\CurrentVersion\Policies\Programs"
                New-Item -Path $defaultProgramPolicy -Force | Out-Null
                New-ItemProperty -Path $defaultProgramPolicy -Name NoWindowsFeatures -PropertyType DWord -Value 1 -Force | Out-Null
            } finally {
                if($defaultHiveLoaded){
                    [GC]::Collect()
                    [GC]::WaitForPendingFinalizers()
                    & reg.exe unload "HKU\$defaultHiveName" | Out-Null
                    if($LASTEXITCODE -ne 0){Write-Warning 'Default profile registry hive did not unload cleanly.'}
                }
            }
        } else {
            Write-Warning 'Default user profile hive was not found; Hide Windows Features policy was not applied to future users.'
        }
    }


    if($config.HideOptionalFeaturesUI){
        # Computer policy blocks direct Settings URI access to ms-settings:optionalfeatures.
        $settingsPagePolicyPath='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer'
        New-Item -Path $settingsPagePolicyPath -Force | Out-Null
        $currentPageVisibility=(Get-ItemProperty -LiteralPath $settingsPagePolicyPath -Name SettingsPageVisibility -ErrorAction SilentlyContinue).SettingsPageVisibility
        $pageVisibilityStatus='Applied'
        if([string]::IsNullOrWhiteSpace([string]$currentPageVisibility)){
            $newPageVisibility='hide:optionalfeatures'
        } elseif([string]$currentPageVisibility -match '^(?i)hide:'){
            $hiddenPages=@(([string]$currentPageVisibility -replace '^(?i)hide:','') -split ';' | ForEach-Object {$_.Trim()} | Where-Object {$_})
            if($hiddenPages -contains 'optionalfeatures'){
                $newPageVisibility=[string]$currentPageVisibility
                $pageVisibilityStatus='AlreadyHidden'
            } else {
                $hiddenPages+= 'optionalfeatures'
                $newPageVisibility='hide:'+(($hiddenPages | Select-Object -Unique) -join ';')
            }
        } elseif([string]$currentPageVisibility -match '^(?i)showonly:'){
            $visiblePages=@(([string]$currentPageVisibility -replace '^(?i)showonly:','') -split ';' | ForEach-Object {$_.Trim()} | Where-Object {$_})
            if($visiblePages -contains 'optionalfeatures'){
                $visiblePages=@($visiblePages | Where-Object {$_ -ne 'optionalfeatures'})
                if($visiblePages.Count -gt 0){
                    $newPageVisibility='showonly:'+(($visiblePages | Select-Object -Unique) -join ';')
                } else {
                    $newPageVisibility=[string]$currentPageVisibility
                    $pageVisibilityStatus='ConflictPreserved'
                    Write-Warning 'SettingsPageVisibility show-only policy contains only Optional Features; existing custom policy was preserved.'
                }
            } else {
                $newPageVisibility=[string]$currentPageVisibility
                $pageVisibilityStatus='AlreadyHiddenByShowOnlyPolicy'
            }
        } else {
            $newPageVisibility=[string]$currentPageVisibility
            $pageVisibilityStatus='ConflictPreserved'
            Write-Warning 'Existing SettingsPageVisibility value is unrecognized; it was preserved.'
        }
        if($pageVisibilityStatus -notin @('AlreadyHidden','AlreadyHiddenByShowOnlyPolicy','ConflictPreserved')){
            New-ItemProperty -LiteralPath $settingsPagePolicyPath -Name SettingsPageVisibility -PropertyType String -Value $newPageVisibility -Force | Out-Null
        }
    }

    # Prevent future and retroactive installation of device classes intentionally
    # excluded from the REA gaming target. This policy does not remove inbox drivers.
    $blockedDeviceClasses=New-Object System.Collections.Generic.List[string]
    if($config.DisableBiometrics){$blockedDeviceClasses.Add('{53D29EF7-377C-4D14-864B-EB3A85769359}')}
    if($config.DisableWIAService){$blockedDeviceClasses.Add('{6BDD1FC6-810F-11D0-BEC7-08002BE2092F}')}
    if($config.DisableInfraredService){$blockedDeviceClasses.Add('{6BDD1FC5-810F-11D0-BEC7-08002BE2092F}')}
    if($config.DisableFloppyService){$blockedDeviceClasses.Add('{4D36E980-E325-11CE-BFC1-08002BE10318}')}
    if($config.DisableModemClass){$blockedDeviceClasses.Add('{4D36E96D-E325-11CE-BFC1-08002BE10318}')}
    $deviceClassRestrictionResults=New-Object System.Collections.Generic.List[object]
    if($blockedDeviceClasses.Count -gt 0){
        $deviceRestrictionPath='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeviceInstall\Restrictions'
        $denyClassesPath=Join-Path $deviceRestrictionPath 'DenyDeviceClasses'
        New-Item -Path $deviceRestrictionPath -Force | Out-Null
        New-Item -Path $denyClassesPath -Force | Out-Null
        $existingClassEntries=Get-ItemProperty -LiteralPath $denyClassesPath -ErrorAction SilentlyContinue
        $existingClassGuids=New-Object System.Collections.Generic.List[string]
        $nextClassValueIndex=1
        if($existingClassEntries){
            foreach($property in $existingClassEntries.PSObject.Properties){
                $numericValueName=($property.Name -match '^[0-9]+' -and $property.Name.Length -le 8)
                if($numericValueName){
                    $valueIndex=[int]$property.Name
                    if($valueIndex -ge $nextClassValueIndex){$nextClassValueIndex=$valueIndex+1}
                    $parsedGuid=[guid]::Empty
                    if([guid]::TryParse([string]$property.Value,[ref]$parsedGuid)){
                        $existingClassGuids.Add($parsedGuid.ToString('B').ToUpperInvariant())
                    }
                }
            }
        }
        foreach($classGuid in ($blockedDeviceClasses | Select-Object -Unique)){
            if($existingClassGuids -contains $classGuid){
                $deviceClassRestrictionResults.Add([pscustomobject]@{ClassGuid=$classGuid;Status='AlreadyBlocked'})
                continue
            }
            New-ItemProperty -LiteralPath $denyClassesPath -Name ([string]$nextClassValueIndex) -PropertyType String -Value $classGuid -Force | Out-Null
            $existingClassGuids.Add($classGuid)
            $deviceClassRestrictionResults.Add([pscustomobject]@{ClassGuid=$classGuid;Status='Blocked'})
            $nextClassValueIndex++
        }
        New-ItemProperty -LiteralPath $deviceRestrictionPath -Name DenyDeviceClasses -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -LiteralPath $deviceRestrictionPath -Name DenyDeviceClassesRetroactive -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Keep Connected User Experiences/Telemetry service and Windows Error
    # Reporting intact because Pro still needs Required diagnostics and updates.
    if($telemetry.DisableCustomerExperienceImprovementProgramTasks){
        $ceipTaskPath='\Microsoft\Windows\Customer Experience Improvement Program\'
        foreach($taskName in @('Consolidator','UsbCeip','KernelCeipTask')){
            try {
                $task=Get-ScheduledTask -TaskPath $ceipTaskPath -TaskName $taskName -ErrorAction SilentlyContinue
                if($task -and $task.State -ne 'Disabled'){
                    Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
                    Write-Host "Disabled optional CEIP task: $taskName" -ForegroundColor DarkGray
                }
            } catch {
                Write-Warning "Could not disable optional CEIP task '$taskName': $($_.Exception.Message)"
            }
        }
    }

    if($config.DisableHibernation){
        & powercfg.exe /h off | Out-Null
        if($LASTEXITCODE -ne 0){Write-Warning "Hibernation could not be disabled (exit $LASTEXITCODE)."}
    }

    # CompactOS is retained as a storage choice for this NVMe / 7800X3D system.
    # Microsoft notes that SSDs and modern CPUs generally handle it well, but
    # any latency-sensitive change should be measured on the target machine.
    if([string]$config.CompactOS -eq 'Always'){
        & compact.exe /CompactOS:always
        if($LASTEXITCODE -ne 0){Write-Warning "CompactOS could not be enabled (exit $LASTEXITCODE)."}
    }

    if($config.DisableSystemRestore){
        $sr='HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
        New-Item -Path $sr -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableSR -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableConfig -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Explicitly retain the security controls required by the project profile.
    if($config.KeepFirewall){
        & netsh.exe advfirewall set allprofiles state on | Out-Null
    }
    if($config.KeepDefender){
        try {Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop}
        catch {Write-Warning 'Defender real-time protection could not be changed by policy; verify its status after first boot.'}
    }
    if($config.KeepSmartScreen){
        $smartScreen='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
        New-Item -Path $smartScreen -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name EnableSmartScreen -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name ShellSmartScreenLevel -PropertyType String -Value 'Block' -Force | Out-Null
    }

    if($config.RemoveOneDrive){
        $oneDrivePolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
        New-Item -Path $oneDrivePolicy -Force | Out-Null
        New-ItemProperty -Path $oneDrivePolicy -Name DisableFileSyncNGSC -PropertyType DWord -Value 1 -Force | Out-Null

        $oneDriveClientPatterns=@(
            (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDrive.exe'),
            (Join-Path $env:SystemDrive 'Program Files (x86)\Microsoft OneDrive\OneDrive.exe')
        )
        $oneDriveSetupPaths=@(
            "$env:SystemRoot\SysWOW64\OneDriveSetup.exe",
            "$env:SystemRoot\System32\OneDriveSetup.exe"
        )
        $oneDriveClientBefore=@($oneDriveClientPatterns | Where-Object {Test-Path -LiteralPath $_})
        $oneDriveSetups=@($oneDriveSetupPaths | Where-Object {Test-Path -LiteralPath $_})
        $oneDriveStatus=[ordered]@{
            Requested=$true
            ClientPresentBefore=($oneDriveClientBefore.Count -gt 0)
            SetupPresentBefore=($oneDriveSetups.Count -gt 0)
            Attempted=$false
            ExitCode=$null
            Status='NotStarted'
            ClientPresentAfter=$null
            CompletedAt=$null
        }
        if($oneDriveClientBefore.Count -eq 0 -and $oneDriveSetups.Count -eq 0){
            $oneDriveStatus['Status']='ClientAndSetupNotPresent'
        } elseif($oneDriveSetups.Count -eq 0){
            $oneDriveStatus['Status']='ClientPresentWithoutSetup'
            Write-Warning 'OneDrive client files remain but the standalone setup bootstrapper is absent.'
        } else {
            $oneDriveSetup=$oneDriveSetups | Select-Object -First 1
            $oneDriveStatus['Attempted']=$true
            try {
                $oneDriveProcess=Start-Process -FilePath $oneDriveSetup -ArgumentList '/uninstall' -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
                $oneDriveStatus['ExitCode']=[int]$oneDriveProcess.ExitCode
            } catch {
                $oneDriveStatus['Status']='UninstallFailed'
                Write-Warning "OneDrive uninstall could not be started/completed: $($_.Exception.Message)"
            }
        }
        $oneDriveStatus['ClientPresentAfter']=([int]@($oneDriveClientPatterns | Where-Object {Test-Path -LiteralPath $_}).Count -gt 0)
        if($oneDriveStatus['Status'] -eq 'NotStarted'){
            if($oneDriveStatus['ExitCode'] -eq 0 -and -not $oneDriveStatus['ClientPresentAfter']){
                $oneDriveStatus['Status']='Removed'
            } elseif($oneDriveStatus['ClientPresentAfter']){
                $oneDriveStatus['Status']='UninstallNotConfirmed'
            } else {
                $oneDriveStatus['Status']='SetupExecutedClientAbsent'
            }
        }
        $oneDriveStatus['CompletedAt']=(Get-Date).ToString('o')
        $oneDriveStatus | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $logRoot 'onedrive-uninstall-status.json') -Encoding UTF8
    }

    if($config.RemoveEdgeBrowserBestEffort){
        $edgeBrowserPatterns=@(
            'C:\Program Files (x86)\Microsoft\Edge\Application\*\msedge.exe',
            'C:\Program Files\Microsoft\Edge\Application\*\msedge.exe'
        )
        $webViewPatterns=@(
            'C:\Program Files (x86)\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe',
            'C:\Program Files\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe'
        )
        $edgeBrowserBefore=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewBefore=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeSetups=@(
            Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
            Get-ChildItem 'C:\Program Files\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
        ) | Sort-Object FullName -Descending

        $edgeRemovalStatus=[ordered]@{
            Requested=$true
            Attempted=$false
            Status='NotStarted'
            InstallerPath=$null
            ExitCode=$null
            BrowserPresentBefore=($edgeBrowserBefore.Count -gt 0)
            BrowserPresentAfter=$null
            WebView2PresentBefore=($webViewBefore.Count -gt 0)
            WebView2PresentAfter=$null
            Error=$null
            CompletedAt=$null
        }

        if(-not $edgeBrowserBefore){
            $edgeRemovalStatus['Status']='BrowserNotFound'
        } elseif(-not $edgeSetups){
            $edgeRemovalStatus['Status']='InstallerNotFound'
        } elseif(-not $webViewBefore){
            $edgeRemovalStatus['Status']='SkippedWebView2NotConfirmed'
            Write-Warning 'Edge browser removal skipped because a separate WebView2 runtime could not be confirmed.'
        } else {
            $edge=$edgeSetups | Select-Object -First 1
            $edgeRemovalStatus['Attempted']=$true
            $edgeRemovalStatus['InstallerPath']=$edge.FullName
            try {
                $edgeProcess=Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
                $edgeRemovalStatus['ExitCode']=[int]$edgeProcess.ExitCode
            } catch {
                $edgeRemovalStatus['Status']='UninstallFailed'
                $edgeRemovalStatus['Error']=$_.Exception.Message
                Write-Warning "Edge browser uninstall could not be started/completed: $($_.Exception.Message)"
            }
        }

        $edgeBrowserAfter=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewAfter=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeRemovalStatus['BrowserPresentAfter']=($edgeBrowserAfter.Count -gt 0)
        $edgeRemovalStatus['WebView2PresentAfter']=($webViewAfter.Count -gt 0)
        if($edgeRemovalStatus['Status'] -eq 'NotStarted'){
            if($edgeRemovalStatus['ExitCode'] -eq 0 -and -not $edgeBrowserAfter -and $webViewAfter){
                $edgeRemovalStatus['Status']='Removed'
            } elseif(-not $webViewAfter){
                $edgeRemovalStatus['Status']='WebView2PreservationFailed'
                Write-Warning 'The separate WebView2 runtime was not found after Edge uninstall; verify Store-dependent apps before use.'
            } else {
                $edgeRemovalStatus['Status']='UninstallNotConfirmed'
                Write-Warning 'Edge uninstall was attempted, but browser removal was not confirmed. See edge-uninstall-status.json.'
            }
        } elseif($edgeRemovalStatus['Status'] -eq 'UninstallFailed' -and -not $webViewAfter){
            $edgeRemovalStatus['Status']='WebView2PreservationFailed'
            Write-Warning 'The separate WebView2 runtime is missing after the Edge uninstall attempt.'
        }

        $edgeRemovalStatus['CompletedAt']=(Get-Date).ToString('o')
        $edgeRemovalStatusPath=Join-Path $logRoot 'edge-uninstall-status.json'
        $edgeRemovalStatus | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $edgeRemovalStatusPath -Encoding UTF8
        Write-Host ("Edge removal result: {0}; attempted: {1}; exit code: {2}; browser present: {3}; WebView2 present: {4}" -f $edgeRemovalStatus['Status'],$edgeRemovalStatus['Attempted'],$edgeRemovalStatus['ExitCode'],$edgeRemovalStatus['BrowserPresentAfter'],$edgeRemovalStatus['WebView2PresentAfter']) -ForegroundColor Cyan
    }

    # These legacy device services are not needed on the REA gaming target.
    # Disable only if present; leave networking, VPN/RAS, USB, storage and audio services untouched.
    $legacyServices=@()
    if($config.DisableWIAService){$legacyServices+= 'stisvc'}
    if($config.DisableInfraredService){$legacyServices+= 'irmon'}
    if($config.DisableFloppyService){$legacyServices+= 'flpydisk'}
    foreach($serviceName in $legacyServices){
        try {
            $legacyService=Get-Service -Name $serviceName -ErrorAction SilentlyContinue
            if($legacyService){
                if($legacyService.Status -ne 'Stopped'){Stop-Service -Name $serviceName -Force -ErrorAction Stop}
                Set-Service -Name $serviceName -StartupType Disabled -ErrorAction Stop
                Write-Host "Disabled legacy device service: $serviceName" -ForegroundColor DarkGray
            }
        } catch {
            Write-Warning "Legacy device service '$serviceName' could not be disabled: $($_.Exception.Message)"
        }
    }

    # Create convenient desktop and Start Menu entries for the REA Installer.
    $launcher=Join-Path $root 'Start-REA-Installer.cmd'
    if(Test-Path -LiteralPath $launcher){
        $shell=New-Object -ComObject WScript.Shell
        foreach($shortcutPath in @(
            (Join-Path $env:PUBLIC 'Desktop\REA Installer.lnk'),
            (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\REA Installer.lnk')
        )){
            $shortcutDir=Split-Path $shortcutPath -Parent
            New-Item -ItemType Directory -Force -Path $shortcutDir | Out-Null
            $shortcut=$shell.CreateShortcut($shortcutPath)
            $shortcut.TargetPath=$launcher
            $shortcut.WorkingDirectory=$root
            $shortcut.Description='REA Application, Driver and System Center'
            $shortcut.IconLocation="$env:SystemRoot\System32\shell32.dll,21"
            $shortcut.Save()
        }
    } else {
        Write-Warning 'REA Installer launcher was not found; desktop shortcut was not created.'
    }

    Set-Content -LiteralPath $completionMarker -Value ("Completed: "+(Get-Date).ToString('o')) -Encoding ASCII
    Write-Host 'REA policies applied. Restart recommended.' -ForegroundColor Green
}
finally {
    Stop-Transcript | Out-Null
}
){
                    $valueIndex=[int]$property.Name
                    if($valueIndex -ge $nextClassValueIndex){$nextClassValueIndex=$valueIndex+1}
                    if([string]$property.Value -match '^\{[0-9A-Fa-f-]{36}\}
    # Keep Connected User Experiences/Telemetry service and Windows Error
    # Reporting intact because Pro still needs Required diagnostics and updates.
    if($telemetry.DisableCustomerExperienceImprovementProgramTasks){
        $ceipTaskPath='\Microsoft\Windows\Customer Experience Improvement Program\'
        foreach($taskName in @('Consolidator','UsbCeip','KernelCeipTask')){
            try {
                $task=Get-ScheduledTask -TaskPath $ceipTaskPath -TaskName $taskName -ErrorAction SilentlyContinue
                if($task -and $task.State -ne 'Disabled'){
                    Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
                    Write-Host "Disabled optional CEIP task: $taskName" -ForegroundColor DarkGray
                }
            } catch {
                Write-Warning "Could not disable optional CEIP task '$taskName': $($_.Exception.Message)"
            }
        }
    }

    if($config.DisableHibernation){
        & powercfg.exe /h off | Out-Null
        if($LASTEXITCODE -ne 0){Write-Warning "Hibernation could not be disabled (exit $LASTEXITCODE)."}
    }

    # CompactOS is retained as a storage choice for this NVMe / 7800X3D system.
    # Microsoft notes that SSDs and modern CPUs generally handle it well, but
    # any latency-sensitive change should be measured on the target machine.
    if([string]$config.CompactOS -eq 'Always'){
        & compact.exe /CompactOS:always
        if($LASTEXITCODE -ne 0){Write-Warning "CompactOS could not be enabled (exit $LASTEXITCODE)."}
    }

    if($config.DisableSystemRestore){
        $sr='HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
        New-Item -Path $sr -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableSR -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableConfig -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Explicitly retain the security controls required by the project profile.
    if($config.KeepFirewall){
        & netsh.exe advfirewall set allprofiles state on | Out-Null
    }
    if($config.KeepDefender){
        try {Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop}
        catch {Write-Warning 'Defender real-time protection could not be changed by policy; verify its status after first boot.'}
    }
    if($config.KeepSmartScreen){
        $smartScreen='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
        New-Item -Path $smartScreen -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name EnableSmartScreen -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name ShellSmartScreenLevel -PropertyType String -Value 'Block' -Force | Out-Null
    }

    if($config.RemoveOneDrive){
        $oneDrivePolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
        New-Item -Path $oneDrivePolicy -Force | Out-Null
        New-ItemProperty -Path $oneDrivePolicy -Name DisableFileSyncNGSC -PropertyType DWord -Value 1 -Force | Out-Null

        $oneDriveClientPatterns=@(
            (Join-Path $env:ProgramFiles 'Microsoft OneDrive\OneDrive.exe'),
            (Join-Path $env:SystemDrive 'Program Files (x86)\Microsoft OneDrive\OneDrive.exe')
        )
        $oneDriveSetupPaths=@(
            "$env:SystemRoot\SysWOW64\OneDriveSetup.exe",
            "$env:SystemRoot\System32\OneDriveSetup.exe"
        )
        $oneDriveClientBefore=@($oneDriveClientPatterns | Where-Object {Test-Path -LiteralPath $_})
        $oneDriveSetups=@($oneDriveSetupPaths | Where-Object {Test-Path -LiteralPath $_})
        $oneDriveStatus=[ordered]@{
            Requested=$true
            ClientPresentBefore=($oneDriveClientBefore.Count -gt 0)
            SetupPresentBefore=($oneDriveSetups.Count -gt 0)
            Attempted=$false
            ExitCode=$null
            Status='NotStarted'
            ClientPresentAfter=$null
            CompletedAt=$null
        }
        if($oneDriveClientBefore.Count -eq 0 -and $oneDriveSetups.Count -eq 0){
            $oneDriveStatus['Status']='ClientAndSetupNotPresent'
        } elseif($oneDriveSetups.Count -eq 0){
            $oneDriveStatus['Status']='ClientPresentWithoutSetup'
            Write-Warning 'OneDrive client files remain but the standalone setup bootstrapper is absent.'
        } else {
            $oneDriveSetup=$oneDriveSetups | Select-Object -First 1
            $oneDriveStatus['Attempted']=$true
            try {
                $oneDriveProcess=Start-Process -FilePath $oneDriveSetup -ArgumentList '/uninstall' -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
                $oneDriveStatus['ExitCode']=[int]$oneDriveProcess.ExitCode
            } catch {
                $oneDriveStatus['Status']='UninstallFailed'
                Write-Warning "OneDrive uninstall could not be started/completed: $($_.Exception.Message)"
            }
        }
        $clientAfterCount=@($oneDriveClientPatterns | Where-Object {Test-Path -LiteralPath $_}).Count
        $oneDriveStatus['ClientPresentAfter']=($clientAfterCount -gt 0)
        if($oneDriveStatus['Status'] -eq 'NotStarted'){
            if($oneDriveStatus['ExitCode'] -eq 0 -and -not $oneDriveStatus['ClientPresentAfter']){
                $oneDriveStatus['Status']='Removed'
            } elseif($oneDriveStatus['ClientPresentAfter']){
                $oneDriveStatus['Status']='UninstallNotConfirmed'
            } else {
                $oneDriveStatus['Status']='SetupExecutedClientAbsent'
            }
        }
        $oneDriveStatus['CompletedAt']=(Get-Date).ToString('o')
        $oneDriveStatus | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $logRoot 'onedrive-uninstall-status.json') -Encoding UTF8
    }

    if($config.RemoveEdgeBrowserBestEffort){
        $edgeBrowserPatterns=@(
            'C:\Program Files (x86)\Microsoft\Edge\Application\*\msedge.exe',
            'C:\Program Files\Microsoft\Edge\Application\*\msedge.exe'
        )
        $webViewPatterns=@(
            'C:\Program Files (x86)\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe',
            'C:\Program Files\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe'
        )
        $edgeBrowserBefore=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewBefore=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeSetups=@(
            Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
            Get-ChildItem 'C:\Program Files\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
        ) | Sort-Object FullName -Descending

        $edgeRemovalStatus=[ordered]@{
            Requested=$true
            Attempted=$false
            Status='NotStarted'
            InstallerPath=$null
            ExitCode=$null
            BrowserPresentBefore=($edgeBrowserBefore.Count -gt 0)
            BrowserPresentAfter=$null
            WebView2PresentBefore=($webViewBefore.Count -gt 0)
            WebView2PresentAfter=$null
            Error=$null
            CompletedAt=$null
        }

        if(-not $edgeBrowserBefore){
            $edgeRemovalStatus['Status']='BrowserNotFound'
        } elseif(-not $edgeSetups){
            $edgeRemovalStatus['Status']='InstallerNotFound'
        } elseif(-not $webViewBefore){
            $edgeRemovalStatus['Status']='SkippedWebView2NotConfirmed'
            Write-Warning 'Edge browser removal skipped because a separate WebView2 runtime could not be confirmed.'
        } else {
            $edge=$edgeSetups | Select-Object -First 1
            $edgeRemovalStatus['Attempted']=$true
            $edgeRemovalStatus['InstallerPath']=$edge.FullName
            try {
                $edgeProcess=Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
                $edgeRemovalStatus['ExitCode']=[int]$edgeProcess.ExitCode
            } catch {
                $edgeRemovalStatus['Status']='UninstallFailed'
                $edgeRemovalStatus['Error']=$_.Exception.Message
                Write-Warning "Edge browser uninstall could not be started/completed: $($_.Exception.Message)"
            }
        }

        $edgeBrowserAfter=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewAfter=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeRemovalStatus['BrowserPresentAfter']=($edgeBrowserAfter.Count -gt 0)
        $edgeRemovalStatus['WebView2PresentAfter']=($webViewAfter.Count -gt 0)
        if($edgeRemovalStatus['Status'] -eq 'NotStarted'){
            if($edgeRemovalStatus['ExitCode'] -eq 0 -and -not $edgeBrowserAfter -and $webViewAfter){
                $edgeRemovalStatus['Status']='Removed'
            } elseif(-not $webViewAfter){
                $edgeRemovalStatus['Status']='WebView2PreservationFailed'
                Write-Warning 'The separate WebView2 runtime was not found after Edge uninstall; verify Store-dependent apps before use.'
            } else {
                $edgeRemovalStatus['Status']='UninstallNotConfirmed'
                Write-Warning 'Edge uninstall was attempted, but browser removal was not confirmed. See edge-uninstall-status.json.'
            }
        } elseif($edgeRemovalStatus['Status'] -eq 'UninstallFailed' -and -not $webViewAfter){
            $edgeRemovalStatus['Status']='WebView2PreservationFailed'
            Write-Warning 'The separate WebView2 runtime is missing after the Edge uninstall attempt.'
        }

        $edgeRemovalStatus['CompletedAt']=(Get-Date).ToString('o')
        $edgeRemovalStatusPath=Join-Path $logRoot 'edge-uninstall-status.json'
        $edgeRemovalStatus | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $edgeRemovalStatusPath -Encoding UTF8
        Write-Host ("Edge removal result: {0}; attempted: {1}; exit code: {2}; browser present: {3}; WebView2 present: {4}" -f $edgeRemovalStatus['Status'],$edgeRemovalStatus['Attempted'],$edgeRemovalStatus['ExitCode'],$edgeRemovalStatus['BrowserPresentAfter'],$edgeRemovalStatus['WebView2PresentAfter']) -ForegroundColor Cyan
    }

    # These legacy device services are not needed on the REA gaming target.
    # Disable only if present; leave networking, VPN/RAS, USB, storage and audio services untouched.
    $legacyServices=@()
    if($config.DisableWIAService){$legacyServices+= 'stisvc'}
    if($config.DisableInfraredService){$legacyServices+= 'irmon'}
    if($config.DisableFloppyService){$legacyServices+= 'flpydisk'}
    foreach($serviceName in $legacyServices){
        try {
            $legacyService=Get-Service -Name $serviceName -ErrorAction SilentlyContinue
            if($legacyService){
                if($legacyService.Status -ne 'Stopped'){Stop-Service -Name $serviceName -Force -ErrorAction Stop}
                Set-Service -Name $serviceName -StartupType Disabled -ErrorAction Stop
                Write-Host "Disabled legacy device service: $serviceName" -ForegroundColor DarkGray
            }
        } catch {
            Write-Warning "Legacy device service '$serviceName' could not be disabled: $($_.Exception.Message)"
        }
    }

    # Create convenient desktop and Start Menu entries for the REA Installer.
    $launcher=Join-Path $root 'Start-REA-Installer.cmd'
    if(Test-Path -LiteralPath $launcher){
        $shell=New-Object -ComObject WScript.Shell
        foreach($shortcutPath in @(
            (Join-Path $env:PUBLIC 'Desktop\REA Installer.lnk'),
            (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\REA Installer.lnk')
        )){
            $shortcutDir=Split-Path $shortcutPath -Parent
            New-Item -ItemType Directory -Force -Path $shortcutDir | Out-Null
            $shortcut=$shell.CreateShortcut($shortcutPath)
            $shortcut.TargetPath=$launcher
            $shortcut.WorkingDirectory=$root
            $shortcut.Description='REA Application, Driver and System Center'
            $shortcut.IconLocation="$env:SystemRoot\System32\shell32.dll,21"
            $shortcut.Save()
        }
    } else {
        Write-Warning 'REA Installer launcher was not found; desktop shortcut was not created.'
    }

    Set-Content -LiteralPath $completionMarker -Value ("Completed: "+(Get-Date).ToString('o')) -Encoding ASCII
    Write-Host 'REA policies applied. Restart recommended.' -ForegroundColor Green
}
finally {
    Stop-Transcript | Out-Null
}
){
                        $existingClassGuids.Add(([string]$property.Value).ToUpperInvariant())
                    }
                }
            }
        }
        foreach($classGuid in ($blockedDeviceClasses | Select-Object -Unique)){
            if($existingClassGuids -contains $classGuid){
                $deviceClassRestrictionResults.Add([pscustomobject]@{ClassGuid=$classGuid;Status='AlreadyBlocked'})
                continue
            }
            New-ItemProperty -LiteralPath $denyClassesPath -Name ([string]$nextClassValueIndex) -PropertyType String -Value $classGuid -Force | Out-Null
            $existingClassGuids.Add($classGuid)
            $deviceClassRestrictionResults.Add([pscustomobject]@{ClassGuid=$classGuid;Status='Blocked'})
            $nextClassValueIndex++
        }
        New-ItemProperty -LiteralPath $deviceRestrictionPath -Name DenyDeviceClasses -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -LiteralPath $deviceRestrictionPath -Name DenyDeviceClassesRetroactive -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Disable only the actual customer-experience scheduled tasks when present.
    # Keep Connected User Experiences/Telemetry service and Windows Error
    # Reporting intact because Pro still needs Required diagnostics and updates.
    if($telemetry.DisableCustomerExperienceImprovementProgramTasks){
        $ceipTaskPath='\Microsoft\Windows\Customer Experience Improvement Program\'
        foreach($taskName in @('Consolidator','UsbCeip','KernelCeipTask')){
            try {
                $task=Get-ScheduledTask -TaskPath $ceipTaskPath -TaskName $taskName -ErrorAction SilentlyContinue
                if($task -and $task.State -ne 'Disabled'){
                    Disable-ScheduledTask -InputObject $task -ErrorAction Stop | Out-Null
                    Write-Host "Disabled optional CEIP task: $taskName" -ForegroundColor DarkGray
                }
            } catch {
                Write-Warning "Could not disable optional CEIP task '$taskName': $($_.Exception.Message)"
            }
        }
    }

    if($config.DisableHibernation){
        & powercfg.exe /h off | Out-Null
        if($LASTEXITCODE -ne 0){Write-Warning "Hibernation could not be disabled (exit $LASTEXITCODE)."}
    }

    # CompactOS is retained as a storage choice for this NVMe / 7800X3D system.
    # Microsoft notes that SSDs and modern CPUs generally handle it well, but
    # any latency-sensitive change should be measured on the target machine.
    if([string]$config.CompactOS -eq 'Always'){
        & compact.exe /CompactOS:always
        if($LASTEXITCODE -ne 0){Write-Warning "CompactOS could not be enabled (exit $LASTEXITCODE)."}
    }

    if($config.DisableSystemRestore){
        $sr='HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
        New-Item -Path $sr -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableSR -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $sr -Name DisableConfig -PropertyType DWord -Value 1 -Force | Out-Null
    }

    # Explicitly retain the security controls required by the project profile.
    if($config.KeepFirewall){
        & netsh.exe advfirewall set allprofiles state on | Out-Null
    }
    if($config.KeepDefender){
        try {Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop}
        catch {Write-Warning 'Defender real-time protection could not be changed by policy; verify its status after first boot.'}
    }
    if($config.KeepSmartScreen){
        $smartScreen='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
        New-Item -Path $smartScreen -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name EnableSmartScreen -PropertyType DWord -Value 1 -Force | Out-Null
        New-ItemProperty -Path $smartScreen -Name ShellSmartScreenLevel -PropertyType String -Value 'Block' -Force | Out-Null
    }

    if($config.RemoveOneDrive){
        $oneDrivePolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
        New-Item -Path $oneDrivePolicy -Force | Out-Null
        New-ItemProperty -Path $oneDrivePolicy -Name DisableFileSyncNGSC -PropertyType DWord -Value 1 -Force | Out-Null
        $oneDrive=@("$env:SystemRoot\SysWOW64\OneDriveSetup.exe","$env:SystemRoot\System32\OneDriveSetup.exe") |
            Where-Object {Test-Path -LiteralPath $_} | Select-Object -First 1
        if($oneDrive){Start-Process -FilePath $oneDrive -ArgumentList '/uninstall' -Wait -WindowStyle Hidden}
    }

    if($config.RemoveEdgeBrowserBestEffort){
        $edgeBrowserPatterns=@(
            'C:\Program Files (x86)\Microsoft\Edge\Application\*\msedge.exe',
            'C:\Program Files\Microsoft\Edge\Application\*\msedge.exe'
        )
        $webViewPatterns=@(
            'C:\Program Files (x86)\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe',
            'C:\Program Files\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe'
        )
        $edgeBrowserBefore=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewBefore=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeSetups=@(
            Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
            Get-ChildItem 'C:\Program Files\Microsoft\Edge\Application\*\Installer\setup.exe' -File -ErrorAction SilentlyContinue
        ) | Sort-Object FullName -Descending

        $edgeRemovalStatus=[ordered]@{
            Requested=$true
            Attempted=$false
            Status='NotStarted'
            InstallerPath=$null
            ExitCode=$null
            BrowserPresentBefore=($edgeBrowserBefore.Count -gt 0)
            BrowserPresentAfter=$null
            WebView2PresentBefore=($webViewBefore.Count -gt 0)
            WebView2PresentAfter=$null
            Error=$null
            CompletedAt=$null
        }

        if(-not $edgeBrowserBefore){
            $edgeRemovalStatus['Status']='BrowserNotFound'
        } elseif(-not $edgeSetups){
            $edgeRemovalStatus['Status']='InstallerNotFound'
        } elseif(-not $webViewBefore){
            $edgeRemovalStatus['Status']='SkippedWebView2NotConfirmed'
            Write-Warning 'Edge browser removal skipped because a separate WebView2 runtime could not be confirmed.'
        } else {
            $edge=$edgeSetups | Select-Object -First 1
            $edgeRemovalStatus['Attempted']=$true
            $edgeRemovalStatus['InstallerPath']=$edge.FullName
            try {
                $edgeProcess=Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden -PassThru -ErrorAction Stop
                $edgeRemovalStatus['ExitCode']=[int]$edgeProcess.ExitCode
            } catch {
                $edgeRemovalStatus['Status']='UninstallFailed'
                $edgeRemovalStatus['Error']=$_.Exception.Message
                Write-Warning "Edge browser uninstall could not be started/completed: $($_.Exception.Message)"
            }
        }

        $edgeBrowserAfter=@($edgeBrowserPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $webViewAfter=@($webViewPatterns | ForEach-Object {
            Get-ChildItem -Path $_ -File -ErrorAction SilentlyContinue
        })
        $edgeRemovalStatus['BrowserPresentAfter']=($edgeBrowserAfter.Count -gt 0)
        $edgeRemovalStatus['WebView2PresentAfter']=($webViewAfter.Count -gt 0)
        if($edgeRemovalStatus['Status'] -eq 'NotStarted'){
            if($edgeRemovalStatus['ExitCode'] -eq 0 -and -not $edgeBrowserAfter -and $webViewAfter){
                $edgeRemovalStatus['Status']='Removed'
            } elseif(-not $webViewAfter){
                $edgeRemovalStatus['Status']='WebView2PreservationFailed'
                Write-Warning 'The separate WebView2 runtime was not found after Edge uninstall; verify Store-dependent apps before use.'
            } else {
                $edgeRemovalStatus['Status']='UninstallNotConfirmed'
                Write-Warning 'Edge uninstall was attempted, but browser removal was not confirmed. See edge-uninstall-status.json.'
            }
        } elseif($edgeRemovalStatus['Status'] -eq 'UninstallFailed' -and -not $webViewAfter){
            $edgeRemovalStatus['Status']='WebView2PreservationFailed'
            Write-Warning 'The separate WebView2 runtime is missing after the Edge uninstall attempt.'
        }

        $edgeRemovalStatus['CompletedAt']=(Get-Date).ToString('o')
        $edgeRemovalStatusPath=Join-Path $logRoot 'edge-uninstall-status.json'
        $edgeRemovalStatus | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $edgeRemovalStatusPath -Encoding UTF8
        Write-Host ("Edge removal result: {0}; attempted: {1}; exit code: {2}; browser present: {3}; WebView2 present: {4}" -f $edgeRemovalStatus['Status'],$edgeRemovalStatus['Attempted'],$edgeRemovalStatus['ExitCode'],$edgeRemovalStatus['BrowserPresentAfter'],$edgeRemovalStatus['WebView2PresentAfter']) -ForegroundColor Cyan
    }

    # These legacy device services are not needed on the REA gaming target.
    # Disable only if present; leave networking, VPN/RAS, USB, storage and audio services untouched.
    $legacyServices=@()
    if($config.DisableWIAService){$legacyServices+= 'stisvc'}
    if($config.DisableInfraredService){$legacyServices+= 'irmon'}
    if($config.DisableFloppyService){$legacyServices+= 'flpydisk'}
    foreach($serviceName in $legacyServices){
        try {
            $legacyService=Get-Service -Name $serviceName -ErrorAction SilentlyContinue
            if($legacyService){
                if($legacyService.Status -ne 'Stopped'){Stop-Service -Name $serviceName -Force -ErrorAction Stop}
                Set-Service -Name $serviceName -StartupType Disabled -ErrorAction Stop
                Write-Host "Disabled legacy device service: $serviceName" -ForegroundColor DarkGray
            }
        } catch {
            Write-Warning "Legacy device service '$serviceName' could not be disabled: $($_.Exception.Message)"
        }
    }

    # Create convenient desktop and Start Menu entries for the REA Installer.
    $launcher=Join-Path $root 'Start-REA-Installer.cmd'
    if(Test-Path -LiteralPath $launcher){
        $shell=New-Object -ComObject WScript.Shell
        foreach($shortcutPath in @(
            (Join-Path $env:PUBLIC 'Desktop\REA Installer.lnk'),
            (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\REA Installer.lnk')
        )){
            $shortcutDir=Split-Path $shortcutPath -Parent
            New-Item -ItemType Directory -Force -Path $shortcutDir | Out-Null
            $shortcut=$shell.CreateShortcut($shortcutPath)
            $shortcut.TargetPath=$launcher
            $shortcut.WorkingDirectory=$root
            $shortcut.Description='REA Application, Driver and System Center'
            $shortcut.IconLocation="$env:SystemRoot\System32\shell32.dll,21"
            $shortcut.Save()
        }
    } else {
        Write-Warning 'REA Installer launcher was not found; desktop shortcut was not created.'
    }

    Set-Content -LiteralPath $completionMarker -Value ("Completed: "+(Get-Date).ToString('o')) -Encoding ASCII
    Write-Host 'REA policies applied. Restart recommended.' -ForegroundColor Green
}
finally {
    Stop-Transcript | Out-Null
}
