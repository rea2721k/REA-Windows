[CmdletBinding()]
param([switch]$FromSetup)
$ErrorActionPreference='Continue'
$logRoot='C:\rea-installer\Logs'
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
Start-Transcript -Path (Join-Path $logRoot 'postinstall.log') -Append | Out-Null
try {
  $sys='HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
  New-Item -Path $sys -Force | Out-Null
  New-ItemProperty -Path $sys -Name EnableLUA -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $sys -Name ConsentPromptBehaviorAdmin -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $sys -Name PromptOnSecureDesktop -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $sys -Name ConsentPromptBehaviorUser -PropertyType DWord -Value 0 -Force | Out-Null
  $dc='HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
  New-Item -Path $dc -Force | Out-Null
  New-ItemProperty -Path $dc -Name AllowTelemetry -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $dc -Name DoNotShowFeedbackNotifications -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $dc -Name DisableTailoredExperiencesWithDiagnosticData -PropertyType DWord -Value 1 -Force | Out-Null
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
  $sr='HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'
  New-Item -Path $sr -Force | Out-Null
  New-ItemProperty -Path $sr -Name DisableSR -PropertyType DWord -Value 1 -Force | Out-Null
  New-ItemProperty -Path $sr -Name DisableConfig -PropertyType DWord -Value 1 -Force | Out-Null
  $gd='HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'
  New-Item -Path $gd -Force | Out-Null
  New-ItemProperty -Path $gd -Name AllowGameDVR -PropertyType DWord -Value 0 -Force | Out-Null
  $oneDrive=@("$env:SystemRoot\SysWOW64\OneDriveSetup.exe","$env:SystemRoot\System32\OneDriveSetup.exe") | Where-Object {Test-Path $_} | Select-Object -First 1
  if($oneDrive){Start-Process -FilePath $oneDrive -ArgumentList '/uninstall' -Wait -WindowStyle Hidden}
  $edgeSetups=Get-ChildItem 'C:\Program Files (x86)\Microsoft\Edge\Application\*\Installer\setup.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending
  if($edgeSetups){
    $edge=$edgeSetups | Select-Object -First 1
    Start-Process -FilePath $edge.FullName -ArgumentList '--uninstall --system-level --force-uninstall --verbose-logging' -Wait -WindowStyle Hidden
  }
  Write-Host 'REA policies applied. Restart recommended.' -ForegroundColor Green
}
finally {Stop-Transcript | Out-Null}
