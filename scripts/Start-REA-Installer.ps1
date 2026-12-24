Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$base=$PSScriptRoot
$apps=(Get-Content (Join-Path $base 'apps.json') -Raw | ConvertFrom-Json).Applications
$form=New-Object System.Windows.Forms.Form
$form.Text='REA Installer'
$form.Size=[System.Drawing.Size]::new(780,660)
$form.MinimumSize=[System.Drawing.Size]::new(780,660)
$form.StartPosition='CenterScreen'
$form.BackColor=[System.Drawing.Color]::FromArgb(18,22,29)
$form.ForeColor=[System.Drawing.Color]::White
$form.Font=[System.Drawing.Font]::new('Segoe UI',10)
$title=New-Object System.Windows.Forms.Label
$title.Text='REA Installer'
$title.Font=[System.Drawing.Font]::new('Segoe UI Semibold',22)
$title.Location=[System.Drawing.Point]::new(24,18)
$title.Size=[System.Drawing.Size]::new(700,38)
$form.Controls.Add($title)
$subtitle=New-Object System.Windows.Forms.Label
$subtitle.Text='Application Center  |  Driver Center  |  System Audit'
$subtitle.Location=[System.Drawing.Point]::new(27,58)
$subtitle.Size=[System.Drawing.Size]::new(700,28)
$subtitle.ForeColor=[System.Drawing.Color]::LightSteelBlue
$form.Controls.Add($subtitle)
$group=New-Object System.Windows.Forms.GroupBox
$group.Text='Choose applications to install'
$group.Location=[System.Drawing.Point]::new(24,100)
$group.Size=[System.Drawing.Size]::new(710,355)
$group.ForeColor=[System.Drawing.Color]::White
$form.Controls.Add($group)
$list=New-Object System.Windows.Forms.CheckedListBox
$list.Location=[System.Drawing.Point]::new(16,28)
$list.Size=[System.Drawing.Size]::new(675,285)
$list.BackColor=[System.Drawing.Color]::FromArgb(29,35,44)
$list.ForeColor=[System.Drawing.Color]::White
$list.BorderStyle='FixedSingle'
$list.CheckOnClick=$true
foreach($a in $apps){[void]$list.Items.Add($a.Name)}
$group.Controls.Add($list)
$gamingPack=New-Object System.Windows.Forms.Button
$gamingPack.Text='Select Gaming Pack'
$gamingPack.Location=[System.Drawing.Point]::new(16,320)
$gamingPack.Size=[System.Drawing.Size]::new(175,28)
$gamingPack.Add_Click({
  $gamingNames=@('Steam','Discord','EA app','SteelSeries GG','FACEIT Client / Anti-Cheat')
  for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$gamingNames -contains [string]$list.Items[$i])}
})
$group.Controls.Add($gamingPack)
$selectAll=New-Object System.Windows.Forms.Button
$selectAll.Text='Select All'
$selectAll.Location=[System.Drawing.Point]::new(202,320)
$selectAll.Size=[System.Drawing.Size]::new(105,28)
$selectAll.Add_Click({for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$true)}})
$group.Controls.Add($selectAll)
$clear=New-Object System.Windows.Forms.Button
$clear.Text='Clear'
$clear.Location=[System.Drawing.Point]::new(318,320)
$clear.Size=[System.Drawing.Size]::new(90,28)
$clear.Add_Click({for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$false)}})
$group.Controls.Add($clear)
$runtimes=New-Object System.Windows.Forms.Button
$runtimes.Text='Select Runtimes'
$runtimes.Location=[System.Drawing.Point]::new(418,320)
$runtimes.Size=[System.Drawing.Size]::new(130,28)
$runtimes.Add_Click({
  $runtimeNames=@('Microsoft Visual C++ Runtime (x64)','Microsoft Visual C++ Runtime (x86)','Microsoft Edge WebView2 Runtime','DirectX End-User Runtime (Legacy)')
  for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$runtimeNames -contains [string]$list.Items[$i])}
})
$group.Controls.Add($runtimes)
$diagnostics=New-Object System.Windows.Forms.Button
$diagnostics.Text='Select Diagnostics'
$diagnostics.Location=[System.Drawing.Point]::new(555,320)
$diagnostics.Size=[System.Drawing.Size]::new(130,28)
$diagnostics.Add_Click({
  $diagnosticNames=@('PresentMon (frame time / latency capture)','Windows Performance Toolkit (WPA)')
  for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$diagnosticNames -contains [string]$list.Items[$i])}
})
$group.Controls.Add($diagnostics)
$install=New-Object System.Windows.Forms.Button
$install.Text='Install selected'
$install.Location=[System.Drawing.Point]::new(24,470)
$install.Size=[System.Drawing.Size]::new(210,44)
$install.Add_Click({
  $names=@()
  foreach($i in $list.CheckedItems){$names += [string]$i}
  if($names.Count -eq 0){[System.Windows.Forms.MessageBox]::Show('Select at least one application.','REA Installer')|Out-Null;return}
  $install.Enabled=$false
  try {
    $appScript=Join-Path $base 'Install-Apps.ps1'
    & $appScript -Name $names
    [System.Windows.Forms.MessageBox]::Show('Install commands have completed. Check the installer log for each package result.','REA Installer')|Out-Null
  } catch {
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'REA Installer error')|Out-Null
  } finally {$install.Enabled=$true}
})
$form.Controls.Add($install)
$drivers=New-Object System.Windows.Forms.Button
$drivers.Text='Driver Center'
$drivers.Location=[System.Drawing.Point]::new(250,470)
$drivers.Size=[System.Drawing.Size]::new(150,44)
$drivers.Add_Click({
  $driverScript=Join-Path $base 'Install-Drivers.ps1'
  $driverArgs='-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $driverScript
  Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $driverArgs -Wait
})
$form.Controls.Add($drivers)
$audit=New-Object System.Windows.Forms.Button
$audit.Text='System Audit'
$audit.Location=[System.Drawing.Point]::new(416,470)
$audit.Size=[System.Drawing.Size]::new(150,44)
$audit.Add_Click({
  $auditScript=Join-Path $base 'Test-REA.ps1'
  & $auditScript
})
$form.Controls.Add($audit)
$trace=New-Object System.Windows.Forms.Button
$trace.Text='Latency Trace'
$trace.Location=[System.Drawing.Point]::new(580,470)
$trace.Size=[System.Drawing.Size]::new(150,44)
$trace.Add_Click({
  try {
    $traceScript=Join-Path $base 'Capture-Latency.ps1'
    $traceArgs='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Action Toggle' -f $traceScript
    Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $traceArgs -Wait
    [System.Windows.Forms.MessageBox]::Show('Latency trace toggled. Reproduce the workload, then click this button again to save the ETL.','REA Latency')|Out-Null
  } catch {
    [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'REA Latency error')|Out-Null
  }
})
$form.Controls.Add($trace)
$note=New-Object System.Windows.Forms.Label
$note.Text='Security and Store components remain enabled. App installs use WinGet, Microsoft Store search, or official vendor pages.'
$note.Location=[System.Drawing.Point]::new(26,535)
$note.Size=[System.Drawing.Size]::new(700,48)
$note.ForeColor=[System.Drawing.Color]::LightGray
$form.Controls.Add($note)
[void]$form.ShowDialog()
