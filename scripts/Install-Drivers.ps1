[CmdletBinding()]
param([string]$InfFolder)
$ErrorActionPreference='Continue'
$base=$PSScriptRoot
$cfg=Get-Content (Join-Path $base 'drivers.json') -Raw | ConvertFrom-Json
$incoming=Join-Path $base 'Drivers\Incoming'
if(-not $InfFolder -and (Test-Path $incoming)){
  if(Get-ChildItem $incoming -Filter *.inf -Recurse -ErrorAction SilentlyContinue){$InfFolder=$incoming}
}
$logDir=Join-Path $base 'Logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log=Join-Path $logDir 'driver-installs.log'
Write-Host 'REA Driver Center' -ForegroundColor Cyan
$cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
$board=Get-CimInstance Win32_BaseBoard | Select-Object -First 1
$gpus=Get-CimInstance Win32_VideoController
$nics=Get-CimInstance Win32_NetworkAdapter | Where-Object {$_.PhysicalAdapter -and $_.NetEnabled}
Write-Host "CPU: $($cpu.Name)"
Write-Host "Board: $($board.Manufacturer) $($board.Product)"
$gpus | Format-Table Name,DriverVersion -AutoSize
$nics | Format-Table Name,MACAddress,Speed -AutoSize
if($InfFolder){
  if(-not (Test-Path $InfFolder -PathType Container)){throw "INF folder not found: $InfFolder"}
  $infs=Get-ChildItem $InfFolder -Filter *.inf -Recurse
  if(-not $infs){throw 'No INF files were found.'}
  Write-Warning 'Only use official driver packages. PnPUtil and Windows validate catalog/package trust during driver staging.'
  foreach($inf in $infs){
    Add-Content -LiteralPath $log -Value "[$(Get-Date -Format o)] INSTALL $($inf.FullName)"
    & pnputil.exe /add-driver $inf.FullName /install
    if($LASTEXITCODE -ne 0){
      Add-Content -LiteralPath $log -Value "[$(Get-Date -Format o)] FAILED exit=$LASTEXITCODE $($inf.FullName)"
      Write-Warning "PnPUtil failed for $($inf.Name): $LASTEXITCODE"
    } else {
      Add-Content -LiteralPath $log -Value "[$(Get-Date -Format o)] OK $($inf.FullName)"
    }
  }
  & pnputil.exe /scan-devices
  Write-Host 'Driver INF pass completed. Restart if Windows requests it.' -ForegroundColor Green
  return
}
Write-Host ''
Write-Host 'Official driver sources:' -ForegroundColor Cyan
foreach($v in $cfg.Vendors){Write-Host (" - {0}: {1}" -f $v.Name,$v.Url)}
Write-Host ''
Write-Host 'Opening official support pages. Download only packages for this exact board/GPU.' -ForegroundColor Yellow
foreach($v in ($cfg.Vendors | Where-Object {$_.Name -notmatch 'BIOS'})){Start-Process $v.Url}
$biosEntry=$cfg.Vendors | Where-Object {$_.Name -match 'BIOS'} | Select-Object -First 1
if($biosEntry){Write-Host ("BIOS update is separate and manual (M-FLASH only): {0}" -f $biosEntry.Url) -ForegroundColor Yellow}
Write-Host ''
Write-Host 'After downloading and extracting driver packages, place their INF folders under C:\rea-installer\Drivers\Incoming and run:' -ForegroundColor Cyan
Write-Host "  .\Install-Drivers.ps1 -InfFolder 'C:\rea-installer\Drivers\Incoming'"
Write-Host 'Optional Windows driver updates can be reviewed in Settings > Windows Update > Advanced options > Optional updates.' -ForegroundColor Gray
Start-Process 'ms-settings:windowsupdate-optionalupdates'
