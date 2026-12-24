[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
function Test-Admin {
  $id=[Security.Principal.WindowsIdentity]::GetCurrent()
  $p=New-Object Security.Principal.WindowsPrincipal($id)
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}
if(-not (Test-Admin)){
  $argsLine='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argsLine
  exit 0
}
$ErrorActionPreference='Stop'
$installRoot='C:\Program Files (x86)\Windows Kits\10'
$oscDir=Join-Path $installRoot 'Assessment and Deployment Kit\Deployment Tools\amd64\Oscdimg'
$osc=Join-Path $oscDir 'oscdimg.exe'
if(Test-Path $osc){
  Write-Host "Windows ADK Deployment Tools already installed: $osc" -ForegroundColor Green
  exit 0
}
$temp=Join-Path $env:TEMP 'REA-ADK'
New-Item -ItemType Directory -Force -Path $temp | Out-Null
$setup=Join-Path $temp 'adksetup.exe'
$uri='https://go.microsoft.com/fwlink/?linkid=2289980'
[Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
Write-Host 'Downloading the Microsoft Windows ADK 10.1.26100.9457 bootstrapper...' -ForegroundColor Cyan
Invoke-WebRequest -Uri $uri -OutFile $setup -UseBasicParsing
$sig=Get-AuthenticodeSignature -FilePath $setup
if($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch 'Microsoft Corporation'){
  Remove-Item $setup -Force -ErrorAction SilentlyContinue
  throw "ADK bootstrapper signature is not valid or not signed by Microsoft. Status: $($sig.Status)"
}
Write-Host 'Microsoft signature verified. Installing Deployment Tools only...' -ForegroundColor Green
$argumentLine='/quiet /installpath "{0}" /features OptionId.DeploymentTools' -f $installRoot
$p=Start-Process -FilePath $setup -ArgumentList $argumentLine -Wait -PassThru
if($p.ExitCode -notin @(0,3010)){throw "Windows ADK setup failed with exit code $($p.ExitCode)."}
if(-not (Test-Path $osc)){throw "ADK setup completed but oscdimg.exe was not found at $osc"}
$env:Path=$oscDir+';'+$env:Path
Write-Host "REA build tools installed: $osc" -ForegroundColor Green
Write-Host 'Only the ADK Deployment Tools feature was installed. Windows PE add-on is not required for this REA ISO builder.' -ForegroundColor Green
