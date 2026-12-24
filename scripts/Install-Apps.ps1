[CmdletBinding()]
param([string[]]$Name)
$ErrorActionPreference='Stop'
$base=$PSScriptRoot
$appsPath=Join-Path $base 'apps.json'
if(-not (Test-Path $appsPath)){throw "apps.json not found at $appsPath"}
$apps=(Get-Content $appsPath -Raw | ConvertFrom-Json).Applications
if(-not $Name -or $Name.Count -eq 0){$apps | Format-Table Name,Category,Type,Id -AutoSize; return}
$winget=Get-Command winget.exe -ErrorAction SilentlyContinue
foreach($requested in $Name){
  $app=$apps | Where-Object { $_.Name -eq $requested -or ($_.Type -eq 'WinGet' -and $_.Id -eq $requested) } | Select-Object -First 1
  if(-not $app){Write-Warning "Unknown application: $requested"; continue}
  switch($app.Type){
    'WinGet' {
      if(-not $winget){throw 'WinGet/App Installer is missing.'}
      & winget.exe install --id $app.Id --exact --source winget --accept-source-agreements --accept-package-agreements --silent
      if($LASTEXITCODE -ne 0){Write-Warning "$($app.Name) returned exit code $LASTEXITCODE."}
    }
    'StoreSearch' { Start-Process ('ms-windows-store://search/?query='+[uri]::EscapeDataString($app.Query)) }
    'OfficialPage' { Start-Process $app.Url }
  }
}
