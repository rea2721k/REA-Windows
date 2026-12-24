[CmdletBinding()]
param([string]$InfFolder)
$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$cfg=Get-Content (Join-Path $base 'drivers.json') -Raw | ConvertFrom-Json
Write-Host 'Detected hardware:' -ForegroundColor Cyan
Get-CimInstance Win32_Processor | Select-Object -First 1 Name | Format-List
Get-CimInstance Win32_VideoController | Select-Object Name,DriverVersion | Format-Table -AutoSize
Get-CimInstance Win32_BaseBoard | Select-Object Manufacturer,Product | Format-List
Write-Host 'Official driver support pages:' -ForegroundColor Cyan
foreach($v in $cfg.Vendors){Write-Host (" - {0}: {1}" -f $v.Name,$v.Url)}
if($InfFolder){
  if(-not (Test-Path $InfFolder -PathType Container)){throw "INF folder not found: $InfFolder"}
  $infs=Get-ChildItem $InfFolder -Filter *.inf -Recurse
  if(-not $infs){throw 'No INF files were found.'}
  Write-Warning 'Only use driver packages downloaded from the hardware vendor. PnPUtil/Windows will validate package catalog trust during staging.'
  foreach($inf in $infs){
    & pnputil.exe /add-driver $inf.FullName /install
    if($LASTEXITCODE -ne 0){Write-Warning "pnputil failed for $($inf.Name): $LASTEXITCODE"}
  }
} else {
  foreach($v in $cfg.Vendors){Start-Process $v.Url}
  Write-Host 'Driver download pages opened. Select packages matching this hardware. BIOS updates remain manual via MSI M-FLASH.' -ForegroundColor Yellow
}
