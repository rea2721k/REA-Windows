Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$base=$PSScriptRoot
$apps=(Get-Content (Join-Path $base 'apps.json') -Raw | ConvertFrom-Json).Applications
$form=New-Object Windows.Forms.Form
$form.Text='REA Installer'
$form.Size=New-Object Drawing.Size(780,660)
$form.MinimumSize=New-Object Drawing.Size(780,660)
$form.StartPosition='CenterScreen'
$form.BackColor=[Drawing.Color]::FromArgb(18,22,29)
$form.ForeColor=[Drawing.Color]::White
$form.Font=New-Object Drawing.Font('Segoe UI',10)
$title=New-Object Windows.Forms.Label
$title.Text='REA Installer'
$title.Font=New-Object Drawing.Font('Segoe UI Semibold',22)
$title.Location=New-Object Drawing.Point(24,18)
$title.Size=New-Object Drawing.Size(700,38)
$form.Controls.Add($title)
$subtitle=New-Object Windows.Forms.Label
$subtitle.Text='Application Center  |  Driver Center  |  System Audit'
$subtitle.Location=New-Object Drawing.Point(27,58)
$subtitle.Size=New-Object Drawing.Size(700,28)
$subtitle.ForeColor=[Drawing.Color]::LightSteelBlue
$form.Controls.Add($subtitle)
$group=New-Object Windows.Forms.GroupBox
$group.Text='Choose applications to install'
$group.Location=New-Object Drawing.Point(24,100)
$group.Size=New-Object Drawing.Size(710,355)
$group.ForeColor=[Drawing.Color]::White
$form.Controls.Add($group)
$list=New-Object Windows.Forms.CheckedListBox
$list.Location=New-Object Drawing.Point(16,28)
$list.Size=New-Object Drawing.Size(675,285)
$list.BackColor=[Drawing.Color]::FromArgb(29,35,44)
$list.ForeColor=[Drawing.Color]::White
$list.BorderStyle='FixedSingle'
$list.CheckOnClick=$true
foreach($a in $apps){[void]$list.Items.Add($a.Name)}
$group.Controls.Add($list)
$install=New-Object Windows.Forms.Button
$install.Text='Install selected'
$install.Location=New-Object Drawing.Point(24,470)
$install.Size=New-Object Drawing.Size(210,44)
$install.Add_Click({
  $names=@()
  foreach($i in $list.CheckedItems){$names += [string]$i}
  if($names.Count -eq 0){[Windows.Forms.MessageBox]::Show('Select at least one application.','REA Installer')|Out-Null;return}
  $install.Enabled=$false
  try {
    $appScript=Join-Path $base 'Install-Apps.ps1'
    & $appScript -Name $names
    [Windows.Forms.MessageBox]::Show('Install commands have completed. Check the installer log for each package result.','REA Installer')|Out-Null
  } catch {
    [Windows.Forms.MessageBox]::Show($_.Exception.Message,'REA Installer error')|Out-Null
  } finally {$install.Enabled=$true}
})
$form.Controls.Add($install)
$drivers=New-Object Windows.Forms.Button
$drivers.Text='Driver Center'
$drivers.Location=New-Object Drawing.Point(250,470)
$drivers.Size=New-Object Drawing.Size(150,44)
$drivers.Add_Click({
  $driverScript=Join-Path $base 'Install-Drivers.ps1'
  & $driverScript
})
$form.Controls.Add($drivers)
$audit=New-Object Windows.Forms.Button
$audit.Text='System Audit'
$audit.Location=New-Object Drawing.Point(416,470)
$audit.Size=New-Object Drawing.Size(150,44)
$audit.Add_Click({
  $auditScript=Join-Path $base 'Test-REA.ps1'
  & $auditScript
})
$form.Controls.Add($audit)
$note=New-Object Windows.Forms.Label
$note.Text='Security and Store components remain enabled. App installs use WinGet, Microsoft Store search, or official vendor pages.'
$note.Location=New-Object Drawing.Point(26,535)
$note.Size=New-Object Drawing.Size(700,48)
$note.ForeColor=[Drawing.Color]::LightGray
$form.Controls.Add($note)
[void]$form.ShowDialog()
