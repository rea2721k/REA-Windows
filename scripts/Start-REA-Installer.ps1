Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
$base=$PSScriptRoot
$apps=(Get-Content (Join-Path $base 'apps.json') -Raw | ConvertFrom-Json).Applications
$form=New-Object Windows.Forms.Form
$form.Text='REA Installer'; $form.Size=New-Object Drawing.Size(760,620)
$form.StartPosition='CenterScreen'; $form.BackColor=[Drawing.Color]::FromArgb(22,25,31)
$form.ForeColor=[Drawing.Color]::White; $form.Font=New-Object Drawing.Font('Segoe UI',10)
$title=New-Object Windows.Forms.Label
$title.Text='REA Installer | Apps & Drivers'; $title.Font=New-Object Drawing.Font('Segoe UI Semibold',18)
$title.Location=New-Object Drawing.Point(22,18); $title.Size=New-Object Drawing.Size(680,38)
$form.Controls.Add($title)
$subtitle=New-Object Windows.Forms.Label
$subtitle.Text='Select apps. Store apps open in Microsoft Store; FACEIT opens its official page.'
$subtitle.Location=New-Object Drawing.Point(24,58); $subtitle.Size=New-Object Drawing.Size(700,42)
$form.Controls.Add($subtitle)
$list=New-Object Windows.Forms.CheckedListBox
$list.Location=New-Object Drawing.Point(24,108); $list.Size=New-Object Drawing.Size(690,310)
$list.BackColor=[Drawing.Color]::FromArgb(31,36,44); $list.ForeColor=[Drawing.Color]::White
$list.BorderStyle='FixedSingle'; $list.CheckOnClick=$true
foreach($a in $apps){[void]$list.Items.Add($a.Name)}
$form.Controls.Add($list)
$install=New-Object Windows.Forms.Button
$install.Text='Install selected'; $install.Location=New-Object Drawing.Point(24,432); $install.Size=New-Object Drawing.Size(190,42)
$install.Add_Click({
  $names=@(); foreach($i in $list.CheckedItems){$names+= [string]$i}
  if($names.Count -eq 0){[Windows.Forms.MessageBox]::Show('Select at least one app.','REA Installer')|Out-Null;return}
  $script=Join-Path $base 'Install-Apps.ps1'
  foreach($n in $names){
    $escapedName=$n.Replace('"','\"')
    $argLine='-NoProfile -ExecutionPolicy Bypass -File "{0}" -Name "{1}"' -f $script,$escapedName
    Start-Process -FilePath powershell.exe -ArgumentList $argLine -Wait -NoNewWindow
  }
  [Windows.Forms.MessageBox]::Show('Install actions finished. Review package status.','REA Installer')|Out-Null
})
$form.Controls.Add($install)
$drivers=New-Object Windows.Forms.Button
$drivers.Text='Open Driver Center'; $drivers.Location=New-Object Drawing.Point(230,432); $drivers.Size=New-Object Drawing.Size(190,42)
$drivers.Add_Click({Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $base 'Install-Drivers.ps1'))})
$form.Controls.Add($drivers)
$audit=New-Object Windows.Forms.Button
$audit.Text='Run System Audit'; $audit.Location=New-Object Drawing.Point(436,432); $audit.Size=New-Object Drawing.Size(190,42)
$audit.Add_Click({Start-Process powershell.exe -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',(Join-Path $base 'Test-REA.ps1'))})
$form.Controls.Add($audit)
$note=New-Object Windows.Forms.Label
$note.Text='Defender, Firewall, SmartScreen, Windows Update, Store, App Installer and WebView2 are retained. UAC prompts are suppressed; LUA remains enabled.'
$note.Location=New-Object Drawing.Point(24,500); $note.Size=New-Object Drawing.Size(690,62); $note.ForeColor=[Drawing.Color]::LightGray
$form.Controls.Add($note)
[void]$form.ShowDialog()
