[CmdletBinding()]
param([string]$OutputDirectory='C:\rea-installer\Logs')
$ErrorActionPreference='Continue'
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$os=Get-CimInstance Win32_OperatingSystem
$cs=Get-CimInstance Win32_ComputerSystem
$cpu=Get-CimInstance Win32_Processor | Select-Object -First 1
$gpus=Get-CimInstance Win32_VideoController
$gpu=$gpus | Where-Object {$_.Name -match 'NVIDIA'} | Select-Object -First 1
if(-not $gpu){$gpu=$gpus | Select-Object -First 1}
$procs=Get-Process
$threadCount=0; foreach($p in $procs){try{$threadCount += $p.Threads.Count}catch{}}
$c=Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'"
$usedGB=[math]::Round(($c.Size-$c.FreeSpace)/1GB,2)
$totalGB=[math]::Round($cs.TotalPhysicalMemory/1GB,2)
$usedRamGB=[math]::Round(($os.TotalVisibleMemorySize-$os.FreePhysicalMemory)/1MB,2)
$availableGB=[math]::Round($os.FreePhysicalMemory/1MB,2)
$defender=$null
try {$defender=(Get-MpComputerStatus).RealTimeProtectionEnabled}catch{}
$firewall=$null
try {$firewall=(Get-NetFirewallProfile | ForEach-Object { "{0}={1}" -f $_.Name,$_.Enabled }) -join '; '}catch{}
$secureBoot=$null
try {$secureBoot=Confirm-SecureBootUEFI}catch{}
$tpm=$null
try {$tpm=(Get-Tpm).TpmPresent}catch{}
$compact=$null
try {$compact=(Get-CimInstance Win32_OperatingSystem).OperatingSystemSKU; $compactState=(fsutil.exe behavior query DisableCompression 2>$null | Out-String).Trim()}catch{$compactState='Unavailable'}
$store=$false
try {$store=[bool](Get-AppxPackage -AllUsers Microsoft.WindowsStore -ErrorAction Stop)}catch{}
$webView=$false
try {$webView=[bool](Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\EdgeUpdate\Clients\*' -ErrorAction SilentlyContinue | Where-Object {$_.name -match 'WebView2'})}catch{}
$winre=$null
try {$winre=(reagentc.exe /info 2>&1 | Out-String).Trim()}catch{}
$report=[ordered]@{
  Timestamp=(Get-Date).ToString('o'); Computer=$env:COMPUTERNAME; OS=$os.Caption; Version=$os.Version; Build=$os.BuildNumber
  CPU=$cpu.Name; GPU=$gpu.Name; GPUDriverVersion=$gpu.DriverVersion; BaseBoard=('{0} {1}' -f (Get-CimInstance Win32_BaseBoard | Select-Object -First 1).Manufacturer,(Get-CimInstance Win32_BaseBoard | Select-Object -First 1).Product)
  InstalledRAM_GB=$totalGB; InUseRAM_GB=$usedRamGB; AvailableRAM_GB=$availableGB
  ProcessCount=$procs.Count; ThreadCount=$threadCount; C_Used_GB=$usedGB; C_Free_GB=[math]::Round($c.FreeSpace/1GB,2)
  DefenderRealtime=$defender; FirewallProfiles=$firewall; SecureBoot=$secureBoot; TPM=$tpm
  MicrosoftStorePresent=$store; WebView2Present=$webView; WinREInfo=$winre
  Notes='Process count is not a latency metric. Use WPR/WPA for DPC/ISR and PresentMon for frame-time. Idle RAM is measured in-use physical memory; compare under identical warm-up conditions.'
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
