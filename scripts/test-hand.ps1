# Desktop Hand self-test (secure design). Prints PASS/FAIL per check.
$ErrorActionPreference = 'Continue'
Add-Type -AssemblyName System.Drawing
$base = 'http://127.0.0.1:8765'
$token = ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'token.txt'))).Trim()
$fails = 0

function Report($name, $ok, $extra) {
  if ($ok) { "PASS $name $extra" } else { "FAIL $name $extra"; $script:fails++ }
}

function Call($method, $path, $bodyObj, $tok) {
  $req = [System.Net.HttpWebRequest]::Create($base + $path)
  $req.Method = $method
  $req.Timeout = 60000
  if ($tok -ne $null) { $req.Headers.Add('X-Hand-Token', $tok) }
  $bodyBytes = $null
  if ($bodyObj -ne $null) {
    $json = ConvertTo-Json -InputObject $bodyObj -Compress -Depth 10
    $bodyBytes = [Text.Encoding]::UTF8.GetBytes($json)
    $req.ContentType = 'application/json'
    $req.ContentLength = $bodyBytes.Length
  }
  try {
    if ($bodyBytes) {
      $s = $req.GetRequestStream()
      $s.Write($bodyBytes, 0, $bodyBytes.Length)
      $s.Close()
    }
    $resp = $req.GetResponse()
    $code = [int]$resp.StatusCode
    $ms = New-Object System.IO.MemoryStream
    $resp.GetResponseStream().CopyTo($ms)
    $resp.Close()
    return @{ code = $code; bytes = $ms.ToArray() }
  } catch [System.Net.WebException] {
    $r = $_.Exception.Response
    if ($r) {
      $ms = New-Object System.IO.MemoryStream
      $r.GetResponseStream().CopyTo($ms)
      return @{ code = [int]$r.StatusCode; bytes = $ms.ToArray() }
    }
    return @{ code = 0; bytes = @() }
  }
}

function CallJson($method, $path, $bodyObj, $tok) {
  $r = Call $method $path $bodyObj $tok
  $text = ''
  if ($r.bytes.Length -gt 0) { $text = [Text.Encoding]::UTF8.GetString($r.bytes) }
  $obj = $null
  try { $obj = ConvertFrom-Json -InputObject $text } catch {}
  return @{ code = $r.code; obj = $obj; text = $text }
}

# 1. ping (no auth needed)
$r = CallJson 'GET' '/ping' $null $null
Report 'ping' ($r.code -eq 200 -and $r.obj.ok -eq $true) "code=$($r.code)"

# 2. /shot without token -> 401
$r = Call 'GET' '/shot' $null $null
Report 'shot-no-token-401' ($r.code -eq 401) "code=$($r.code)"

# 3. /shot with wrong token -> 401
$r = Call 'GET' '/shot' $null 'deadbeef'
Report 'shot-wrong-token-401' ($r.code -eq 401) "code=$($r.code)"

# 4. /shot with token -> jpg, width 1280, < 400 KB
$r = Call 'GET' '/shot?width=1280&format=jpg&quality=70' $null $token
$shotOk = $false; $wInfo = ''
if ($r.code -eq 200) {
  [IO.File]::WriteAllBytes((Join-Path $PSScriptRoot 'test-shot.jpg'), $r.bytes)
  $img = [System.Drawing.Image]::FromFile((Join-Path $PSScriptRoot 'test-shot.jpg'))
  $wInfo = "w=$($img.Width) bytes=$($r.bytes.Length)"
  $shotOk = ($img.Width -eq 1280 -and $r.bytes.Length -lt 409600)
  $img.Dispose()
}
Report 'shot-with-token' $shotOk "code=$($r.code) $wInfo"

# 5. /act wait + screenshot -> ok, shot_b64 present
$r = CallJson 'POST' '/act' @{ actions = @(@{ type = 'wait'; ms = 100 }, @{ type = 'screenshot' }) } $token
Report 'act-wait-shot' ($r.code -eq 200 -and $r.obj.ok -eq $true -and $r.obj.shot_b64.Length -gt 1000) "code=$($r.code) size=$($r.obj.shot_size)"

# 6. /act bogus type -> ok=false with error
$r = CallJson 'POST' '/act' @{ actions = @(@{ type = 'bogus' }) } $token
Report 'act-bogus-fails' ($r.obj.ok -eq $false -and $r.obj.errors.Count -ge 1) "errors=$($r.obj.errors -join ';')"

# 7. launch whitelisted notepad -> ok; then close it
$r = CallJson 'POST' '/act' @{ actions = @(@{ type = 'launch'; path = 'C:\Windows\System32\notepad.exe' }) } $token
Start-Sleep -Seconds 2
$np = Get-Process notepad -ErrorAction SilentlyContinue
Report 'launch-whitelisted' ($r.obj.ok -eq $true -and $null -ne $np) ''
if ($np) { $np | Stop-Process -Force }

# 8. launch cmd.exe (not whitelisted) -> ok=false
$r = CallJson 'POST' '/act' @{ actions = @(@{ type = 'launch'; path = 'C:\Windows\System32\cmd.exe' }) } $token
Report 'launch-blocked' ($r.obj.ok -eq $false) "errors=$($r.obj.errors -join ';')"

# 9. key with Win combo -> blocked
$r = CallJson 'POST' '/act' @{ actions = @(@{ type = 'key'; keys = 'win+r' }) } $token
Report 'key-win-blocked' ($r.obj.ok -eq $false) "errors=$($r.obj.errors -join ';')"

# 10. /uia foreground -> at least 1 element
$r = CallJson 'POST' '/uia' @{ foreground = $true } $token
Report 'uia-foreground' ($r.code -eq 200 -and $r.obj.ok -eq $true -and $r.obj.count -ge 1) "count=$($r.obj.count)"

# 11. indicator process present
$ind = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
  Where-Object { $_.CommandLine -like '*indicator.ps1*' }
Report 'indicator-running' ($null -ne $ind) ''

if ($fails -eq 0) { 'ALL PASS' } else { "FAILURES: $fails" }
