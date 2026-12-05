# Desktop Hand installer (secure design). Idempotent: preserves an existing
# token.txt and whitelist.txt. Run once from the install folder, in the
# user's own session. Registers a logon task that starts the server
# (hidden) plus the always-on-top status indicator.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$user = $env:USERNAME

$tokenPath = Join-Path $root 'token.txt'
if (-not (Test-Path $tokenPath)) {
  $rng = New-Object System.Security.Cryptography.RNGCryptoServiceProvider
  $bytes = New-Object byte[] 32
  $rng.GetBytes($bytes)
  $hex = -join ($bytes | ForEach-Object { $_.ToString('x2') })
  [IO.File]::WriteAllText($tokenPath, $hex)
  'token generated'
} else { 'token kept' }

$wlPath = Join-Path $root 'whitelist.txt'
if (-not (Test-Path $wlPath)) {
  $seed = @(
    '# Desktop Hand launch whitelist - one full path per line.',
    '# Edit this list: the hand may launch ONLY these programs.',
    'C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe',
    'C:\Windows\explorer.exe',
    'C:\Windows\System32\notepad.exe'
    '# Example: add your own apps below',
    '# C:\Users\you\AppData\Local\Programs\YourApp\YourApp.exe'
  )
  [IO.File]::WriteAllLines($wlPath, $seed)
  'whitelist seeded'
} else { 'whitelist kept' }

$act1 = New-ScheduledTaskAction -Execute 'wscript.exe' -Argument (Join-Path $root 'run-hidden.vbs')
$act2 = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument ('-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File ' + (Join-Path $root 'indicator.ps1'))
$trigger = New-ScheduledTaskTrigger -AtLogOn -User $user
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
Register-ScheduledTask -TaskName 'DesktopHand' -Action @($act1, $act2) -Trigger $trigger -Settings $settings -Principal $principal -Force | Out-Null
'task DesktopHand registered'
Start-ScheduledTask -TaskName 'DesktopHand'
Start-Sleep -Seconds 3
'started'
