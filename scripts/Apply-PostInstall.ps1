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
        $webViewRuntime=@(
            Get-ChildItem 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe' -ErrorAction SilentlyContinue
            Get-ChildItem 'C:\Program Files\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe' -ErrorAction SilentlyContinue
        ) | Where-Object {$_}
        $edgeSetups=Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -ErrorAction SilentlyContinue |
            Sort-Object FullName -Descending
        if($edgeSetups -and $webViewRuntime){
            $edge=$edgeSetups | Select-Object -First 1
            Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden
            if(-not (Test-Path -LiteralPath $webViewRuntime[0].FullName)){
                Write-Warning 'The WebView2 runtime path changed or was removed; verify Store-dependent apps after restart.'
            }
        } elseif($edgeSetups) {
            Write-Warning 'Edge browser removal skipped because a separate WebView2 runtime could not be confirmed.'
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
