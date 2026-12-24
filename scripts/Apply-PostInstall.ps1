[CmdletBinding()]
param([switch]$FromSetup,[switch]$Force)
$ErrorActionPreference='Continue'
$logRoot='C:\rea-installer\Logs'
$completionMarker=Join-Path $logRoot 'postinstall-complete.flag'
if((Test-Path $completionMarker) -and -not $Force){Write-Host 'REA post-install policies already applied.' -ForegroundColor Green;exit 0}
New-Item -ItemType Directory -Force -Path $logRoot,(Join-Path 'C:\rea-installer' 'Drivers\Incoming') | Out-Null
Start-Transcript -Path (Join-Path $logRoot 'postinstall.log') -Append | Out-Null
try {
  # Set the installed Windows device name to the project name.
  if($env:COMPUTERNAME -ne 'rea'){
    try {Rename-Computer -NewName 'rea' -Force -ErrorAction Stop}catch{Write-Warning "Computer name will need to be set to 'rea' manually: $($_.Exception.Message)"}
  }
  $sys='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
  New-Item -Path $sys -Force | Out-Null
  New-ItemProperty -Path $sys -Name EnableLUA -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $sys -Name ConsentPromptBehaviorAdmin -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $sys -Name PromptOnSecureDesktop -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $sys -Name ConsentPromptBehaviorUser -PropertyType DWord -Value 0 -Force | Out-Null
  $dc='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
  New-Item -Path $dc -Force | Out-Null
  $editionName=''
  try {
    $manifestPath='C:\rea-installer\build-manifest.json'
    if(Test-Path $manifestPath){$editionName=(Get-Content $manifestPath -Raw | ConvertFrom-Json).ImageName}
  } catch {}
  # Enterprise/Education can use Security-only diagnostic data. Pro/Home are limited to Required diagnostic data.
  $telemetryLevel=if($editionName -match 'Enterprise|Education') {0} else {1}
  New-ItemProperty -Path $dc -Name AllowTelemetry -PropertyType DWord -Value $telemetryLevel -Force | Out-Null
  New-ItemProperty -Path $dc -Name DoNotShowFeedbackNotifications -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $dc -Name DisableTailoredExperiencesWithDiagnosticData -PropertyType DWord -Value 1 -Force | Out-Null
  $advertising='HKLM:\SOFTWARE\Policies\Microsoft\Windows\AdvertisingInfo'
  New-Item -Path $advertising -Force | Out-Null
  New-ItemProperty -Path $advertising -Name DisabledByGroupPolicy -PropertyType DWord -Value 1 -Force | Out-Null
  $cloud='HKLM:\SOFTWARE\Policies\Microsoft\Windows\CloudContent'
  New-Item -Path $cloud -Force | Out-Null
  New-ItemProperty -Path $cloud -Name DisableWindowsConsumerFeatures -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $cloud -Name DisableConsumerAccountStateContent -PropertyType DWord -Value 1 -Force | Out-Null
  $copilot='HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsCopilot'
  New-Item -Path $copilot -Force | Out-Null
  New-ItemProperty -Path $copilot -Name TurnOffWindowsCopilot -PropertyType DWord -Value 1 -Force | Out-Null
  $dsh='HKLM:\SOFTWARE\Policies\Microsoft\Dsh'
  New-Item -Path $dsh -Force | Out-Null
  New-ItemProperty -Path $dsh -Name AllowNewsAndInterests -PropertyType DWord -Value 0 -Force | Out-Null
  & powercfg.exe /h off | Out-Null
  # Compact the Windows OS files to reduce the installed C: footprint. Full LZX compression stays opt-in.
  & compact.exe /CompactOS:always
  if($LASTEXITCODE -ne 0){Write-Warning "CompactOS could not be enabled (exit $LASTEXITCODE)."}
  $sr='HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
  New-Item -Path $sr -Force | Out-Null
  New-ItemProperty -Path $sr -Name DisableSR -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $sr -Name DisableConfig -PropertyType DWord -Value 1 -Force | Out-Null
  # Enforce the core security controls retained by REA.
  & netsh.exe advfirewall set allprofiles state on | Out-Null
  try {Set-MpPreference -DisableRealtimeMonitoring $false -ErrorAction Stop}catch{Write-Warning 'Defender real-time protection could not be changed by policy; verify Microsoft Defender status after first boot.'}
  $smartScreen='HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
  New-Item -Path $smartScreen -Force | Out-Null
  New-ItemProperty -Path $smartScreen -Name EnableSmartScreen -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $smartScreen -Name ShellSmartScreenLevel -PropertyType String -Value 'Block' -Force | Out-Null
  $gd='HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'
  New-Item -Path $gd -Force | Out-Null
  New-ItemProperty -Path $gd -Name AllowGameDVR -PropertyType DWord -Value 0 -Force | Out-Null
  $oneDrivePolicy='HKLM:\SOFTWARE\Policies\Microsoft\Windows\OneDrive'
  New-Item -Path $oneDrivePolicy -Force | Out-Null
  New-ItemProperty -Path $oneDrivePolicy -Name DisableFileSyncNGSC -PropertyType DWord -Value 1 -Force | Out-Null
  $oneDrive=@("$env:SystemRoot\SysWOW64\OneDriveSetup.exe","$env:SystemRoot\System32\OneDriveSetup.exe") | Where-Object {Test-Path $_} | Select-Object -First 1
  if($oneDrive){Start-Process -FilePath $oneDrive -ArgumentList '/uninstall' -Wait -WindowStyle Hidden}
  $webViewRuntime=@(
    Get-ChildItem 'C:\Program Files (x86)\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe' -ErrorAction SilentlyContinue
    Get-ChildItem 'C:\Program Files\Microsoft\EdgeWebView\Application\*\msedgewebview2.exe' -ErrorAction SilentlyContinue
  ) | Where-Object {$_}
  $edgeSetups=Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending
  if($edgeSetups -and $webViewRuntime){
    $edge=$edgeSetups | Select-Object -First 1
    Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden
    if(-not (Test-Path $webViewRuntime[0].FullName)){Write-Warning 'WebView2 runtime path changed or was removed; verify Store-dependent apps after restart.'}
  } elseif($edgeSetups) {
    Write-Warning 'Edge browser removal skipped because a separate WebView2 runtime could not be confirmed.'
  }
  # Create convenient desktop and Start Menu entry for the REA Installer.
  $launcher='C:\rea-installer\Start-REA-Installer.cmd'
  if(Test-Path $launcher){
    $shell=New-Object -ComObject WScript.Shell
    foreach($shortcutPath in @(
      (Join-Path $env:PUBLIC 'Desktop\REA Installer.lnk'),
      (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\REA Installer.lnk')
    )){
      $shortcutDir=Split-Path $shortcutPath -Parent
      New-Item -ItemType Directory -Force -Path $shortcutDir | Out-Null
      $shortcut=$shell.CreateShortcut($shortcutPath)
      $shortcut.TargetPath=$launcher
      $shortcut.WorkingDirectory='C:\rea-installer'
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
finally {Stop-Transcript | Out-Null}
