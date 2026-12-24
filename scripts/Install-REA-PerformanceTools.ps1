[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
function Test-Admin {
  $id=[Security.Principal.WindowsIdentity]::GetCurrent()
  $p=New-Object Security.Principal.WindowsPrincipal($id)
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if(-not (Test-Admin)){
  $argumentLine='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argumentLine
  exit 0
}
$installRoot='C:\Program Files (x86)\Windows Kits\10'
$wpa=Join-Path $installRoot 'Windows Performance Toolkit\wpa.exe'
if(Test-Path $wpa){
  Write-Host "Windows Performance Toolkit already installed: $wpa" -ForegroundColor Green
  Start-Process $wpa
  exit 0
}
$temp=Join-Path $env:TEMP 'REA-WPT'
New-Item -ItemType Directory -Force -Path $temp | Out-Null
$setup=Join-Path $temp 'adksetup.exe'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
$uri='https://go.microsoft.com/fwlink/?linkid=2289980'
Write-Host 'Downloading the official Microsoft ADK bootstrapper...' -ForegroundColor Cyan
Invoke-WebRequest -Uri $uri -OutFile $setup -UseBasicParsing
$sig=Get-AuthenticodeSignature -FilePath $setup
if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft Corporation'){
  Remove-Item $setup -Force -ErrorAction SilentlyContinue
  throw "ADK bootstrapper signature is not valid or not signed by Microsoft. Status: $($sig.Status)"
}
Write-Host 'Microsoft signature verified. Installing Windows Performance Toolkit only...' -ForegroundColor Green
$argumentLine='/quiet /norestart /installpath "{0}" /features OptionId.WindowsPerformanceToolkit' -f $installRoot
$p=Start-Process -FilePath $setup -ArgumentList $argumentLine -Wait -PassThru
if($p.ExitCode -notin @(0,3010)){throw "Windows Performance Toolkit setup failed with exit code $($p.ExitCode)."}
if(-not (Test-Path $wpa) -and $p.ExitCode -eq 3010){
  Write-Warning 'Windows requested a restart to finish the toolkit installation. Restart, then select Windows Performance Toolkit (WPA) again in REA Installer.'
  exit 0
}
if(-not (Test-Path $wpa)){throw "WPA did not appear at the expected path: $wpa. Open the Windows Kits installation folder and inspect the setup log."}
$startMenu=Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\REA'
New-Item -ItemType Directory -Force -Path $startMenu | Out-Null
$shell=New-Object -ComObject WScript.Shell
$shortcut=$shell.CreateShortcut((Join-Path $startMenu 'Windows Performance Analyzer.lnk'))
$shortcut.TargetPath=$wpa
$shortcut.WorkingDirectory=Split-Path $wpa -Parent
$shortcut.Description='Analyze REA Windows Performance Recorder ETL traces'
$shortcut.Save()
Write-Host "Windows Performance Analyzer installed: $wpa" -ForegroundColor Green
Start-Process $wpa
