[CmdletBinding()]
param([string]$OutputDirectory='C:\rea-installer\Logs')
$ErrorActionPreference='Continue'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$os=Get-CimInstance Win32_OperatingSystem
$cs=Get-CimInstance Win32_ComputerSystem
$cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
$gpu=Get-CimInstance Win32_VideoController | Select-Object -First 1
$procs=Get-Process
$threadCount=0; foreach($p in $procs){try{$threadCount += $p.Threads.Count}catch{}}
$c=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$usedGB=[math]::Round(($c.Size-$c.FreeSpace)/1GB,2)
$totalGB=[math]::Round($cs.TotalPhysicalMemory/1GB,2)
$usedRamGB=[math]::Round(($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1MB,2)
$availableGB=[math]::Round($os.FreePhysicalMemory/1MB,2)
$report=[ordered]@{
  Timestamp=(Get-Date).ToString('o'); Computer=$env:COMPUTERNAME; OS=$os.Caption; Version=$os.Version; Build=$os.BuildNumber
  CPU=$cpu.Name; GPU=$gpu.Name; InstalledRAM_GB=$totalGB; InUseRAM_GB=$usedRamGB; AvailableRAM_GB=$availableGB
  ProcessCount=$procs.Count; ThreadCount=$threadCount; C_Used_GB=$usedGB; C_Free_GB=[math]::Round($c.FreeSpace/1GB,2)
  Notes='Process count is not a latency metric. Use WPR/WPA for DPC/ISR and PresentMon for frame-time.'
}
$stamp=Get-Date -Format 'yyyyMMdd-HHmmss'
$json=Join-Path $OutputDirectory "REA-Audit-$stamp.json"
$html=Join-Path $OutputDirectory "REA-Audit-$stamp.html"
$report | ConvertTo-Json -Depth 5 | Set-Content -Encoding UTF8 $json
$body=$report.GetEnumerator() | ForEach-Object { '<tr><th>'+[System.Net.WebUtility]::HtmlEncode([string]$_.Key)+'</th><td>'+[System.Net.WebUtility]::HtmlEncode([string]$_.Value)+'</td></tr>' }
@('<html><head><meta charset="utf-8"><title>REA System Audit</title><style>body{font:15px Segoe UI;background:#111827;color:#e5e7eb;margin:32px}table{border-collapse:collapse;min-width:650px}td,th{padding:9px 14px;border-bottom:1px solid #374151;text-align:left}th{color:#93c5fd}</style></head><body><h1>REA System Audit</h1><table>') + $body + @('</table></body></html>') | Set-Content -Encoding UTF8 $html
Write-Host "RAM in use: $usedRamGB GB / $totalGB GB" -ForegroundColor Cyan
Write-Host "Processes: $($procs.Count) | Threads: $threadCount | C: used: $usedGB GB" -ForegroundColor Cyan
Write-Host "Reports: $json and $html" -ForegroundColor Green
Start-Process $html
