[CmdletBinding()]
param([ValidateSet('Toggle','Start','Stop')][string]$Action='Toggle')
$ErrorActionPreference='Stop'
$root='C:\rea-installer'
$logRoot=Join-Path $root 'Logs'
New-Item -ItemType Directory -Force -Path $logRoot | Out-Null
$state=Join-Path $logRoot 'wpr-active.json'
$wpr=(Get-Command wpr.exe -ErrorAction SilentlyContinue).Source
if(-not $wpr){throw 'Windows Performance Recorder (wpr.exe) was not found. Install Windows Performance Toolkit from the Windows ADK.'}
function Stop-Trace {
  if(-not (Test-Path $state)){Write-Host 'No REA trace is marked as active.' -ForegroundColor Yellow;return}
  $info=Get-Content $state -Raw | ConvertFrom-Json
  $path=$info.Output
  & $wpr -stop $path
  if($LASTEXITCODE -ne 0){throw "WPR stop failed: $LASTEXITCODE"}
  Remove-Item $state -Force
  Write-Host "Trace saved: $path" -ForegroundColor Green
}
function Start-Trace {
  if(Test-Path $state){throw 'A REA trace is already marked active. Use -Action Stop after the test.'}
  $stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
  $path=Join-Path $logRoot "REA-Latency-$stamp.etl"
  & $wpr -start GeneralProfile -filemode
  if($LASTEXITCODE -ne 0){throw "WPR start failed: $LASTEXITCODE"}
  [ordered]@{Started=(Get-Date).ToString('o');Output=$path;Profile='GeneralProfile';Mode='file'} | ConvertTo-Json | Set-Content -Encoding UTF8 $state
  Write-Host 'Latency trace started. Reproduce the game workload, then run this tool again to stop and save the trace.' -ForegroundColor Cyan
}
switch($Action){
  'Start' {Start-Trace}
  'Stop' {Stop-Trace}
  'Toggle' {if(Test-Path $state){Stop-Trace}else{Start-Trace}}
}
