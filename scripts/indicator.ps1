# Install dir = this script's folder.
# Desktop Hand session indicator: small always-on-top window showing server
# status with Start/Stop buttons. ASCII-only strings.
$ErrorActionPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$form = New-Object System.Windows.Forms.Form
$form.Text = 'Desktop Hand'
$form.Size = New-Object System.Drawing.Size(240, 120)
$form.StartPosition = 'Manual'
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
$form.Location = New-Object System.Drawing.Point(($scr.Width - 250), 10)
$form.TopMost = $true
$form.FormBorderStyle = 'FixedToolWindow'
$form.MaximizeBox = $false
$form.MinimizeBox = $false

$label = New-Object System.Windows.Forms.Label
$label.Location = New-Object System.Drawing.Point(12, 12)
$label.Size = New-Object System.Drawing.Size(210, 24)
$label.Font = New-Object System.Drawing.Font('Segoe UI', 11, [System.Drawing.FontStyle]::Bold)
$label.Text = 'Desktop Hand: ...'
$form.Controls.Add($label)

$btnStop = New-Object System.Windows.Forms.Button
$btnStop.Location = New-Object System.Drawing.Point(12, 48)
$btnStop.Size = New-Object System.Drawing.Size(95, 28)
$btnStop.Text = 'Stop'
$form.Controls.Add($btnStop)

$btnStart = New-Object System.Windows.Forms.Button
$btnStart.Location = New-Object System.Drawing.Point(117, 48)
$btnStart.Size = New-Object System.Drawing.Size(95, 28)
$btnStart.Text = 'Start'
$form.Controls.Add($btnStart)

function Test-ServerUp {
  try {
    $req = [System.Net.HttpWebRequest]::Create('http://127.0.0.1:8765/ping')
    $req.Timeout = 1500
    $resp = $req.GetResponse()
    $resp.Close()
    return $true
  } catch { return $false }
}

function Refresh-Status {
  if (Test-ServerUp) {
    $label.Text = 'Desktop Hand: RUNNING'
    $label.ForeColor = [System.Drawing.Color]::Green
  } else {
    $label.Text = 'Desktop Hand: STOPPED'
    $label.ForeColor = [System.Drawing.Color]::Red
  }
}

$btnStop.Add_Click({
  $c = Get-NetTCPConnection -LocalPort 8765 -State Listen -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($c) { Stop-Process -Id $c.OwningProcess -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 400
  Refresh-Status
})
$btnStart.Add_Click({
  if (-not (Test-ServerUp)) {
    Start-Process wscript.exe -ArgumentList (Join-Path $PSScriptRoot 'run-hidden.vbs')
    Start-Sleep -Milliseconds 800
  }
  Refresh-Status
})

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 2000
$timer.Add_Tick({ Refresh-Status })
$timer.Start()
Refresh-Status
[System.Windows.Forms.Application]::Run($form)
