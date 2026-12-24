[CmdletBinding()]
param(
  [switch]$AnalyzeOnly,
  [switch]$EnableCompactOS,
  [switch]$EnableLzxProgramFiles
)
$ErrorActionPreference='Continue'
$drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$before=[math]::Round(($drive.Size-$drive.FreeSpace)/1GB,2)
Write-Host "C: used before: $before GB" -ForegroundColor Cyan
$compactState=& compact.exe /CompactOS:query 2>&1
Write-Host ($compactState | Out-String)
if(-not $AnalyzeOnly -and -not $EnableCompactOS -and -not $EnableLzxProgramFiles){
  Write-Host 'No changes made. Choose -EnableCompactOS or -EnableLzxProgramFiles after saving a baseline.' -ForegroundColor Yellow
  Write-Host 'CompactOS compresses Windows system files. LZX mode compresses Program Files directories and may increase CPU decompression work.'
  return
}
if($EnableCompactOS){
  Write-Warning 'CompactOS can change CPU usage during file access. Benchmark game frametime before and after.'
  & compact.exe /CompactOS:always
  if($LASTEXITCODE -ne 0){Write-Warning "CompactOS returned exit code $LASTEXITCODE"}
}
if($EnableLzxProgramFiles){
  Write-Warning 'LZX is experimental. Do not keep it if frametime, loading or CPU overhead regresses.'
  foreach($root in @('C:\Program Files','C:\Program Files (x86)')){
    if(Test-Path $root){
      Write-Host "Applying LZX compression to $root" -ForegroundColor Yellow
      & compact.exe /C /S:"$root" /A /I /F /EXE:LZX
      if($LASTEXITCODE -ne 0){Write-Warning "compact.exe returned $LASTEXITCODE for $root"}
    }
  }
}
$drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$after=[math]::Round(($drive.Size-$drive.FreeSpace)/1GB,2)
Write-Host "C: used after: $after GB (change: $([math]::Round($before-$after,2)) GB)" -ForegroundColor Green
Write-Host 'Reboot, run the same game benchmark at least five times, and compare median/p95 frame time, 1% lows and CPU load.' -ForegroundColor Yellow
