[CmdletBinding()]
param([switch]$AnalyzeOnly)
$ErrorActionPreference='Continue'
$roots=@('C:\Windows','C:\Program Files','C:\Program Files (x86)','C:\ProgramData') | Where-Object {Test-Path $_}
$drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$before=[math]::Round(($drive.Size-$drive.FreeSpace)/1GB,2)
Write-Host "C: used before: $before GB" -ForegroundColor Cyan
if($AnalyzeOnly){
  foreach($root in $roots){Write-Host "Compression inventory: $root"; & compact.exe /Q /S:"$root"}
  Write-Host 'Analysis only; no files were changed.' -ForegroundColor Green
  return
}
Write-Warning 'LZX compression may reduce disk use but can change CPU and storage latency. Benchmark before and after.'
$confirm=Read-Host 'Type APPLY LZX to compress Windows and installed application files'
if($confirm -cne 'APPLY LZX'){throw 'Cancelled.'}
foreach($root in $roots){
  Write-Host "Applying LZX compression to $root" -ForegroundColor Yellow
  & compact.exe /C /S:"$root" /A /I /F /EXE:LZX
  if($LASTEXITCODE -ne 0){Write-Warning "compact.exe reported exit code $LASTEXITCODE for $root"}
}
$drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$after=[math]::Round(($drive.Size-$drive.FreeSpace)/1GB,2)
Write-Host "C: used after: $after GB (change: $([math]::Round($before-$after,2)) GB)" -ForegroundColor Green
Write-Host 'Reboot and compare identical game benchmarks before retaining LZX.' -ForegroundColor Yellow
