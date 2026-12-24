[CmdletBinding()]
param(
  [switch]$AnalyzeOnly,
  [switch]$EnableCompactOS,
  [switch]$EnableLzxProgramFiles,
  [switch]$EnableLzxCore
)
$ErrorActionPreference='Continue'
$drive=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$before=[math]::Round(($drive.Size-$drive.FreeSpace)/1GB,2)
Write-Host "C: used before: $before GB" -ForegroundColor Cyan
$compactState=& compact.exe /CompactOS:query 2>&1
Write-Host ($compactState | Out-String)
if(-not $AnalyzeOnly -and -not $EnableCompactOS -and -not $EnableLzxProgramFiles -and -not $EnableLzxCore){
  Write-Host 'No changes made. Choose -EnableCompactOS, -EnableLzxProgramFiles or -EnableLzxCore after saving a baseline.' -ForegroundColor Yellow
  Write-Host 'LZX may reduce disk use but increases CPU work when files are read. Benchmark games before accepting.'
  return
}
if($EnableCompactOS){
  Write-Warning 'CompactOS compresses Windows system files. Benchmark game frametime before and after.'
  & compact.exe /CompactOS:always
  if($LASTEXITCODE -ne 0){Write-Warning "CompactOS returned exit code $LASTEXITCODE"}
}
$roots=@()
if($EnableLzxProgramFiles){$roots+=@('C:\Program Files','C:\Program Files (x86)')}
if($EnableLzxCore){$roots+=@('C:\Windows','C:\Program Files','C:\Program Files (x86)','C:\ProgramData')}
$roots=$roots | Select-Object -Unique
if($roots.Count -gt 0){
  Write-Warning 'LZX core compression is experimental. It can increase CPU usage and worsen game loading or frametime. Do not apply while a game or installer is running.'
  $confirm=Read-Host 'Type APPLY LZX to compress the selected system directories'
  if($confirm -cne 'APPLY LZX'){throw 'LZX compression cancelled.'}
  foreach($root in $roots){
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
