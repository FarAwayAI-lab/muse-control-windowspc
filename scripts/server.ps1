# Desktop Hand server (secure design) - PowerShell 5.1, built-in .NET only.
# Binds 127.0.0.1:8765. All endpoints except GET /ping require the
# X-Hand-Token header matching <install-dir>\token.txt.
# launch is whitelist-enforced (<install-dir>\whitelist.txt).
# key action blocks Windows-key combos and Ctrl+Esc (whitelist bypass guard).
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public class DesktopHand {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
}
"@
[DesktopHand]::SetProcessDPIAware() | Out-Null

$Root = $PSScriptRoot
$TokenPath = Join-Path $Root 'token.txt'
$WhitelistPath = Join-Path $Root 'whitelist.txt'
$LogPath = Join-Path $Root 'server.log'

function Write-Log($msg) {
  try {
    if ((Test-Path $LogPath) -and (Get-Item $LogPath).Length -gt 1048576) {
      Move-Item $LogPath ($LogPath + '.old') -Force
    }
    $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $msg
    [IO.File]::AppendAllText($LogPath, $line + "`r`n")
  } catch {}
}

function Get-Token {
  if (Test-Path $TokenPath) { return ([IO.File]::ReadAllText($TokenPath)).Trim() }
  return ''
}

function Get-Whitelist {
  $out = @()
  if (Test-Path $WhitelistPath) {
    foreach ($ln in [IO.File]::ReadAllLines($WhitelistPath)) {
      $t = $ln.Trim()
      if ($t -and -not $t.StartsWith('#')) { $out += $t }
    }
  }
  return $out
}

function Take-ShotBytes($width, $format, $quality) {
  $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
  $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
  $g.Dispose()
  $use = $bmp
  if ($width -gt 0 -and $width -lt $bmp.Width) {
    $h = [int]($bmp.Height * $width / $bmp.Width)
    $small = New-Object System.Drawing.Bitmap $width, $h
    $g2 = [System.Drawing.Graphics]::FromImage($small)
    $g2.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g2.DrawImage($bmp, 0, 0, $width, $h)
    $g2.Dispose()
    $use = $small
  }
  $ms = New-Object System.IO.MemoryStream
  if ($format -eq 'png') {
    $use.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
  } else {
    $codec = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
    $ep = New-Object System.Drawing.Imaging.EncoderParameters 1
    $ep.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality, [long]$quality)
    $use.Save($ms, $codec, $ep)
  }
  $bytes = $ms.ToArray()
  $ms.Dispose()
  if ($use -ne $bmp) { $use.Dispose() }
  $bmp.Dispose()
  return $bytes
}

function Do-Click($x, $y, $double) {
  [DesktopHand]::SetCursorPos([int]$x, [int]$y) | Out-Null
  Start-Sleep -Milliseconds 150
  [DesktopHand]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
  [DesktopHand]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
  if ($double) {
    Start-Sleep -Milliseconds 120
    [DesktopHand]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
    [DesktopHand]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
  }
}

function Test-KeyAllowed($keys) {
  # Block any Windows-key usage and Ctrl+Esc: they open system entry points
  # (Run dialog / Start) that would bypass the launch whitelist.
  if ($keys -match '(?i)lwin|rwin|\{win\}|\bwin\+') { return $false }
  if ($keys -match '^\^\{ESC\}$') { return $false }
  return $true
}

function Test-Whitelisted($path) {
  try { $full = [IO.Path]::GetFullPath($path) } catch { return $false }
  foreach ($w in (Get-Whitelist)) {
    try { if ($full -ieq ([IO.Path]::GetFullPath($w))) { return $true } } catch {}
  }
  return $false
}

function Get-TargetElement($procName, $foreground) {
  if ($foreground) {
    $h = [DesktopHand]::GetForegroundWindow()
    if ($h -eq [IntPtr]::Zero) { return $null }
    return [System.Windows.Automation.AutomationElement]::FromHandle($h)
  }
  $p = Get-Process -Name $procName -ErrorAction SilentlyContinue |
    Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
  if (-not $p) { return $null }
  return [System.Windows.Automation.AutomationElement]::FromHandle($p.MainWindowHandle)
}

$script:UiaCount = 0
function Export-Element($el, $depth) {
  if ($null -eq $el -or $script:UiaCount -ge 400) { return $null }
  $script:UiaCount++
  $r = $el.Current.BoundingRectangle
  $node = [ordered]@{
    name = $el.Current.Name
    type = ($el.Current.ControlType.ProgrammaticName -replace '^ControlType\.', '')
    rect = @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height)
    enabled = $el.Current.IsEnabled
    offscreen = $el.Current.IsOffscreen
    children = @()
  }
  if ($depth -lt 6) {
    $kids = $el.FindAll([System.Windows.Automation.TreeScope]::Children,
      [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($k in $kids) {
      $c = Export-Element $k ($depth + 1)
      if ($c) { $node.children += $c }
    }
  }
  return $node
}

function Find-ByName($el, $name, $depth) {
  if ($null -eq $el -or $depth -gt 8) { return $null }
  $cur = $el.Current
  if ($cur.Name -and $cur.Name.Contains($name) -and $cur.IsEnabled -and -not $cur.IsOffscreen) {
    return $el
  }
  $kids = $el.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($k in $kids) {
    $hit = Find-ByName $k $name ($depth + 1)
    if ($hit) { return $hit }
  }
  return $null
}

function Invoke-Action($a, $idx, $resp) {
  # Returns $null on success (details appended to $resp.log), or an error string.
  $type = [string]$a.type
  switch ($type) {
    'screenshot' {
      $w = 1280; $f = 'jpg'; $q = 70
      if ($a.width -ne $null) { $w = [int]$a.width }
      if ($a.format) { $f = [string]$a.format }
      if ($a.quality -ne $null) { $q = [int]$a.quality }
      $bytes = Take-ShotBytes $w $f $q
      $resp.shot_b64 = [Convert]::ToBase64String($bytes)
      $resp.shot_size = $bytes.Length
      $resp.log += "action $idx screenshot ${w}px $f q$q $($bytes.Length)B"
    }
    'move' {
      if ($a.x -eq $null -or $a.y -eq $null) { return "action $idx (move): missing x/y" }
      [DesktopHand]::SetCursorPos([int]$a.x, [int]$a.y) | Out-Null
      $resp.log += "action $idx move $($a.x),$($a.y)"
    }
    'click' {
      if ($a.x -eq $null -or $a.y -eq $null) { return "action $idx (click): missing x/y" }
      Do-Click $a.x $a.y $false
      $resp.log += "action $idx click $($a.x),$($a.y)"
    }
    'doubleclick' {
      if ($a.x -eq $null -or $a.y -eq $null) { return "action $idx (doubleclick): missing x/y" }
      Do-Click $a.x $a.y $true
      $resp.log += "action $idx doubleclick $($a.x),$($a.y)"
    }
    'key' {
      if (-not $a.keys) { return "action $idx (key): missing keys" }
      if (-not (Test-KeyAllowed ([string]$a.keys))) {
        return "action $idx (key): Windows-key combos and Ctrl+Esc are blocked"
      }
      [System.Windows.Forms.SendKeys]::SendWait([string]$a.keys)
      $resp.log += "action $idx key sent"
    }
    'type' {
      if ($a.text -eq $null) { return "action $idx (type): missing text" }
      Set-Clipboard -Value ([string]$a.text)
      Start-Sleep -Milliseconds 120
      [System.Windows.Forms.SendKeys]::SendWait('^v')
      $resp.log += "action $idx type $($a.text.Length) chars"
    }
    'launch' {
      if (-not $a.path) { return "action $idx (launch): missing path" }
      $path = [string]$a.path
      if (-not (Test-Path $path)) { return "action $idx (launch): not found: $path" }
      if (-not (Test-Whitelisted $path)) { return "action $idx (launch): not in whitelist: $path" }
      if ($a.args) { Start-Process $path -ArgumentList ([string]$a.args) }
      else { Start-Process $path }
      $resp.log += "action $idx launch $path"
    }
    'wait' {
      if ($a.ms -eq $null) { return "action $idx (wait): missing ms" }
      Start-Sleep -Milliseconds ([int]$a.ms)
      $resp.log += "action $idx wait $($a.ms)ms"
    }
    'activate' {
      $p = $null
      if ($a.title) {
        $t = [string]$a.title
        $p = Get-Process | Where-Object { $_.MainWindowHandle -ne 0 -and $_.MainWindowTitle -like "*$t*" } | Select-Object -First 1
      } elseif ($a.process) {
        $p = Get-Process -Name ([string]$a.process) -ErrorAction SilentlyContinue |
          Where-Object { $_.MainWindowHandle -ne 0 } | Select-Object -First 1
      } else { return "action $idx (activate): missing process/title" }
      if (-not $p) { return "action $idx (activate): no window found" }
      [DesktopHand]::ShowWindow($p.MainWindowHandle, 9) | Out-Null
      [DesktopHand]::SetForegroundWindow($p.MainWindowHandle) | Out-Null
      $resp.log += "action $idx activate pid $($p.Id)"
    }
    'click_name' {
      if (-not $a.name) { return "action $idx (click_name): missing name" }
      $root = $null
      if ($a.process) { $root = Get-TargetElement ([string]$a.process) $false }
      else { $root = Get-TargetElement $null $true }
      if (-not $root) { return "action $idx (click_name): no target window" }
      $hit = Find-ByName $root ([string]$a.name) 0
      if (-not $hit) { return "action $idx (click_name): no element matching '$($a.name)'" }
      $r = $hit.Current.BoundingRectangle
      $cx = [int]($r.X + $r.Width / 2); $cy = [int]($r.Y + $r.Height / 2)
      Do-Click $cx $cy $false
      $resp.log += "action $idx click_name '$($a.name)' at $cx,$cy"
    }
    default { return "action $idx : unknown type '$type'" }
  }
  return $null
}

function Send-Response($stream, $code, $contentType, $bodyBytes) {
  $reason = @{ 200 = 'OK'; 400 = 'Bad Request'; 401 = 'Unauthorized'; 404 = 'Not Found'; 500 = 'Internal Server Error' }[$code]
  $head = "HTTP/1.1 $code $reason`r`nContent-Type: $contentType`r`nContent-Length: $($bodyBytes.Length)`r`nConnection: close`r`n`r`n"
  $hb = [Text.Encoding]::ASCII.GetBytes($head)
  $stream.Write($hb, 0, $hb.Length)
  if ($bodyBytes.Length -gt 0) { $stream.Write($bodyBytes, 0, $bodyBytes.Length) }
  $stream.Flush()
}

function Send-Json($stream, $code, $obj) {
  $json = ConvertTo-Json -InputObject $obj -Compress -Depth 20
  Send-Response $stream $code 'application/json; charset=utf-8' ([Text.Encoding]::UTF8.GetBytes($json))
}

function Handle-Client($client) {
  $stream = $client.GetStream()
  $stream.ReadTimeout = 30000
  $stream.WriteTimeout = 30000
  # Read header block until CRLFCRLF.
  $buf = New-Object System.Collections.Generic.List[byte]
  $one = New-Object byte[] 1
  $state = 0
  while ($buf.Count -lt 65536) {
    $n = $stream.Read($one, 0, 1)
    if ($n -le 0) { return }
    $b = $one[0]
    $buf.Add($b)
    if ($state -eq 0 -and $b -eq 13) { $state = 1 }
    elseif ($state -eq 1 -and $b -eq 10) { $state = 2 }
    elseif ($state -eq 2 -and $b -eq 13) { $state = 3 }
    elseif ($state -eq 3 -and $b -eq 10) { break }
    else { $state = 0 }
  }
  $headText = [Text.Encoding]::ASCII.GetString($buf.ToArray())
  $lines = $headText -split "`r`n"
  $parts = $lines[0] -split ' '
  if ($parts.Count -lt 2) { return }
  $method = $parts[0]; $target = $parts[1]
  $headers = @{}
  $contentLength = 0
  foreach ($ln in $lines[1..($lines.Count - 1)]) {
    $ci = $ln.IndexOf(':')
    if ($ci -gt 0) {
      $k = $ln.Substring(0, $ci).Trim().ToLower()
      $v = $ln.Substring($ci + 1).Trim()
      $headers[$k] = $v
      if ($k -eq 'content-length') { $contentLength = [int]$v }
    }
  }
  $bodyText = ''
  if ($contentLength -gt 0) {
    $bb = New-Object byte[] $contentLength
    $got = 0
    while ($got -lt $contentLength) {
      $n = $stream.Read($bb, $got, $contentLength - $got)
      if ($n -le 0) { break }
      $got += $n
    }
    $bodyText = [Text.Encoding]::UTF8.GetString($bb, 0, $got)
  }
  $path = $target
  $query = @{}
  $qi = $target.IndexOf('?')
  if ($qi -ge 0) {
    $path = $target.Substring(0, $qi)
    foreach ($pair in ($target.Substring($qi + 1) -split '&')) {
      $kv = $pair -split '=', 2
      if ($kv.Count -eq 2) { $query[$kv[0]] = [Uri]::UnescapeDataString($kv[1]) }
    }
  }

  if ($method -eq 'GET' -and $path -eq '/ping') {
    Send-Json $stream 200 ([ordered]@{ ok = $true; version = '2.0' })
    return
  }
  # Everything below requires auth.
  $tok = Get-Token
  $given = $headers['x-hand-token']
  if (-not $tok -or $given -ne $tok) {
    Write-Log "AUTH FAIL $method $path from $($client.Client.RemoteEndPoint)"
    Send-Json $stream 401 ([ordered]@{ ok = $false; error = 'unauthorized' })
    return
  }

  if ($method -eq 'GET' -and $path -eq '/shot') {
    $w = 1280; $f = 'jpg'; $q = 70
    if ($query['width'] -ne $null) { $w = [int]$query['width'] }
    if ($query['format']) { $f = $query['format'] }
    if ($query['quality'] -ne $null) { $q = [int]$query['quality'] }
    $bytes = Take-ShotBytes $w $f $q
    $ct = 'image/jpeg'; if ($f -eq 'png') { $ct = 'image/png' }
    Send-Response $stream 200 $ct $bytes
    return
  }

  if ($method -eq 'POST' -and $path -eq '/act') {
    $req = $null
    try { $req = ConvertFrom-Json -InputObject $bodyText } catch {
      Send-Json $stream 400 ([ordered]@{ ok = $false; error = 'bad json' }); return
    }
    if ($null -eq $req.actions) {
      Send-Json $stream 400 ([ordered]@{ ok = $false; error = 'missing actions' }); return
    }
    $resp = [ordered]@{ ok = $true; log = @(); errors = @() }
    $actions = @($req.actions)
    for ($i = 0; $i -lt $actions.Count; $i++) {
      try {
        $err = Invoke-Action $actions[$i] $i $resp
      } catch {
        $err = "action $i : exception: $($_.Exception.Message)"
      }
      if ($err) {
        $resp.ok = $false
        $resp.errors += $err
        break
      }
      Start-Sleep -Milliseconds 80
    }
    Send-Json $stream 200 $resp
    return
  }

  if ($method -eq 'POST' -and $path -eq '/uia') {
    $req = $null
    try { $req = ConvertFrom-Json -InputObject $bodyText } catch {
      Send-Json $stream 400 ([ordered]@{ ok = $false; error = 'bad json' }); return
    }
    $root = $null
    if ($req.foreground) { $root = Get-TargetElement $null $true }
    elseif ($req.process) { $root = Get-TargetElement ([string]$req.process) $false }
    else {
      Send-Json $stream 400 ([ordered]@{ ok = $false; error = 'missing process/foreground' }); return
    }
    if (-not $root) {
      Send-Json $stream 404 ([ordered]@{ ok = $false; error = 'window not found' }); return
    }
    $script:UiaCount = 0
    $tree = Export-Element $root 0
    Send-Json $stream 200 ([ordered]@{ ok = $true; count = $script:UiaCount; tree = $tree })
    return
  }

  Send-Json $stream 404 ([ordered]@{ ok = $false; error = 'not found' })
}

Write-Log 'server starting on 127.0.0.1:8765'
$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 8765)
try {
  $listener.Start()
} catch {
  Write-Log "LISTEN FAIL: $($_.Exception.Message)"
  exit 1
}
Write-Log 'listening'
while ($true) {
  try {
    $client = $listener.AcceptTcpClient()
    try { Handle-Client $client } catch { Write-Log "conn error: $($_.Exception.Message)" }
    $client.Close()
  } catch {
    Write-Log "accept error: $($_.Exception.Message)"
    Start-Sleep -Milliseconds 500
  }
}
