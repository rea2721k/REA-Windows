Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.System.Windows.Forms.Application]::EnableVisualStyles()
$base=$PSScriptRoot
$apps=(Get-Content (Join-Path $base 'apps.json') -Raw | ConvertFrom-Json).Applications
$form=New-Object System.Windows.Forms.Form
$form.Text='REA Installer'
$form.Size=New-Object System.Drawing.Size(780,660)
$form.MinimumSize=New-Object System.Drawing.Size(780,660)
$form.StartPosition='CenterScreen'
$form.BackColor=[System.Drawing.Color]::FromArgb(18,22,29)
$form.ForeColor=[System.Drawing.Color]::White
$form.Font=New-Object System.Drawing.Font('Segoe UI',10)
$title=New-Object System.Windows.Forms.Label
$title.Text='REA Installer'
$title.Font=New-Object System.Drawing.Font('Segoe UI Semibold',22)
$title.Location=New-Object System.Drawing.Point(24,18)
$title.Size=New-Object System.Drawing.Size(700,38)
$form.Controls.Add($title)
$subtitle=New-Object System.Windows.Forms.Label
$subtitle.Text='Application Center  |  Driver Center  |  System Audit'
$subtitle.Location=New-Object System.Drawing.Point(27,58)
$subtitle.Size=New-Object System.Drawing.Size(700,28)
$subtitle.ForeColor=[System.Drawing.Color]::LightSteelBlue
$form.Controls.Add($subtitle)
$group=New-Object System.Windows.Forms.GroupBox
$group.Text='Choose applications to install'
$group.Location=New-Object System.Drawing.Point(24,100)
$group.Size=New-Object System.Drawing.Size(710,355)
$group.ForeColor=[System.Drawing.Color]::White
$form.Controls.Add($group)
$list=New-Object System.Windows.Forms.CheckedListBox
$list.Location=New-Object System.Drawing.Point(16,28)
$list.Size=New-Object System.Drawing.Size(675,285)
$list.BackColor=[System.Drawing.Color]::FromArgb(29,35,44)
$list.ForeColor=[System.Drawing.Color]::White
$list.BorderStyle='FixedSingle'
$list.CheckOnClick=$true
foreach($a in $apps){[void]$list.Items.Add($a.Name)}
$group.Controls.Add($list)
$install=New-Object System.Windows.Forms.Button
$install.Text='Install selected'
$install.Location=New-Object System.Drawing.Point(24,470)
$install.Size=New-Object System.Drawing.Size(210,44)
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
$drivers.Location=New-Object System.Drawing.Point(250,470)
$drivers.Size=New-Object System.Drawing.Size(150,44)
$drivers.Add_Click({
  $driverScript=Join-Path $base 'Install-Drivers.ps1'
  & $driverScript
})
$form.Controls.Add($drivers)
$audit=New-Object System.Windows.Forms.Button
$audit.Text='System Audit'
$audit.Location=New-Object System.Drawing.Point(416,470)
$audit.Size=New-Object System.Drawing.Size(150,44)
$audit.Add_Click({
  $auditScript=Join-Path $base 'Test-REA.ps1'
  & $auditScript
})
$form.Controls.Add($audit)
$note=New-Object System.Windows.Forms.Label
$note.Text='Security and Store components remain enabled. App installs use WinGet, Microsoft Store search, or official vendor pages.'
$note.Location=New-Object System.Drawing.Point(26,535)
$note.Size=New-Object System.Drawing.Size(700,48)
$note.ForeColor=[System.Drawing.Color]::LightGray
$form.Controls.Add($note)
[void]$form.ShowDialog()
