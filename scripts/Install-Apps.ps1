[CmdletBinding()]
param([string[]]$Name)
$ErrorActionPreference='Continue'
$base=$PSScriptRoot
$appsPath=Join-Path $base 'apps.json'
$logDir=Join-Path $base 'Logs'
New-Item -ItemType Directory -Force -Path $logDir | Out-Null
$log=Join-Path $logDir 'app-installs.log'
if(-not (Test-Path $appsPath)){throw "apps.json not found at $appsPath"}
$apps=(Get-Content $appsPath -Raw | ConvertFrom-Json).Applications
if(-not $Name -or $Name.Count -eq 0){$apps | Format-Table Name,Category,Type,Id -AutoSize; return}
$winget=Get-Command winget.exe -ErrorAction SilentlyContinue
foreach($requested in $Name){
  $app=$apps | Where-Object { $_.Name -eq $requested -or ($_.Type -eq 'WinGet' -and $_.Id -eq $requested) } | Select-Object -First 1
  if(-not $app){Write-Warning "Unknown application: $requested"; continue}
  $stamp=Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
  Add-Content -LiteralPath $log -Value "[$stamp] START $($app.Name)"
  Write-Host "REA Installer: $($app.Name)" -ForegroundColor Cyan
  try {
    switch($app.Type){
      'WinGet' {
        if(-not $winget){Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1'; throw 'WinGet/App Installer is missing. Microsoft Store has been opened to its listing.'}
        & winget.exe install --id $app.Id --exact --source winget --accept-source-agreements --accept-package-agreements --silent --disable-interactivity
        $code=$LASTEXITCODE
        if($code -notin @(0,3010,-1978335189)){throw "WinGet exit code: $code"}
        Add-Content -LiteralPath $log -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] RESULT $($app.Name) exit=$code"
        Write-Host "Completed: $($app.Name) (exit $code)" -ForegroundColor Green
      }
      'StoreSearch' {
        $uri='ms-windows-store://search/?query='+[uri]::EscapeDataString($app.Query)
        Start-Process $uri
        Add-Content -LiteralPath $log -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] OPENED_STORE $($app.Query)"
        Write-Host "Microsoft Store search opened for $($app.Query)." -ForegroundColor Green
      }
      'OfficialPage' {
        Start-Process $app.Url
        Add-Content -LiteralPath $log -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] OPENED_OFFICIAL_PAGE $($app.Name) $($app.Url)"
        Write-Host "Official download page opened for $($app.Name)." -ForegroundColor Green
      }
      default {throw "Unsupported installer type: $($app.Type)"}
    }
  } catch {
    Add-Content -LiteralPath $log -Value "[$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')] ERROR $($app.Name): $($_.Exception.Message)"
    Write-Warning "$($app.Name): $($_.Exception.Message)"
  }
}
Write-Host "Installer log: $log" -ForegroundColor DarkCyan
