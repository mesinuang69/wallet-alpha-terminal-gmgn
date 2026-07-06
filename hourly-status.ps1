param(
  [string]$ApiKey = "gmgn_solbscbaseethmonadtron",
  [int]$Limit = 20
)

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"
$statusDir = Join-Path $PSScriptRoot "out\status"
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
New-Item -ItemType Directory -Force -Path $statusDir | Out-Null

$wallets = @(
  @("MRiYA4oN3158fCV8evhuCofrDzbHyYvYnGZUDJvoCsa","mesin1"),
  @("2tgUbS9UMoQD6GkDZBiqKYCURnGrSb6ocYwRABrSJUvY","mesin2"),
  @("7iVCXQn4u6tiTEfNVqbWSEsRdEi69E9oYsSMiepuECwi","ecek"),
  @("hnu5iBK8UoHb51UFsH1RYTUAYdrhjHvV5YMTf9T1CYN","tester"),
  @("omegoMAe1AMY5MFKQQr3JwXVy8F4eCvmBAfcpo8XAfq","swing3"),
  @("AfHNjAnXJKkQ4yrBDop77A3UaLZgFmGKhaSDZC4Msrvk","pump"),
  @("5p2bA4wza1WmyEiWwyDJVNrXXsAM4M9yQcKDvTK5mWKv","copy2"),
  @("6wBwDyJtbCQfzKSYtmWdpfU3pA4i4bDEeJ4M4dakfDhD","copy1"),
  @("HWFSjrCKgoaD3DHMwLd5N2vGWJudLc2nTTircaPruZRB","aneh"),
  @("5fkAwNVpT8A1UHEnY62VEFpqgagdoP8FYrv5ideiQp5c","scalp3"),
  @("8sgsFkBCWjAvzg96pdTpfn4Uz6JrBFj6W3TZWzpodC6f","cabang"),
  @("C92nBXrrANmWpgJKhBdbnqtUuCcoEZ7kQJoyScZ5sQak","nansen1"),
  @("5aLY85pyxiuX3fd4RgM3Yc1e3MAL6b7UgaZz6MS3JUfG","grid1"),
  @("32mRYcNZJfG8gFrn9gvqusUtaWekXVAVQpkc97j5M9iT","longplay2"),
  @("FLnMeVLh5RPhSRnhLsaNWiGxJxmULViqEzrQtheAzhts","6667"),
  @("8DgVVtnNZQRKu4Cx6xeAMTukUHMTE3f2Cqb1wMzJ9beU","bundler"),
  @("GNrmKZCxYyNiSUsjduwwPJzhed3LATjciiKVuSGrsHEC","gain"),
  @("93kgxYKex5wPyEkjH9P4KspLFAi3fdWBkw8vZce51pbp","scalp2"),
  @("6Qqtgyz6jCiUVK63E7wzeRf9auKcb54HG4N1noWtQc9","bundler3"),
  @("6whS73q8Pg6Xg7eJ21MXHNpUUDqFJShnxKuzzQqshCA4","bundler4")
)

function Merge-Txs {
  param($Existing, $New)
  $seen = @{}; $merged = @()
  foreach($tx in $Existing) { if ($tx.tx_hash -and -not $seen.ContainsKey($tx.tx_hash)) { $seen[$tx.tx_hash] = $true; $merged += $tx } }
  foreach($tx in $New) { if ($tx.tx_hash -and -not $seen.ContainsKey($tx.tx_hash)) { $seen[$tx.tx_hash] = $true; $merged += $tx } }
  $merged
}

$now = Get-Date
$ts = $now.ToString("yyyyMMdd-HHmmss")
$lines = @()
$lines += "# Hourly Status - $($now.ToString('yyyy-MM-dd HH:mm:ss')) WIB"
$lines += ""

# Fetch + archive
foreach($w in $wallets) {
  $raw = gmgn-cli portfolio activity --chain sol --wallet $w[0] --limit $Limit --type buy --type sell --raw 2>$null
  if (-not $raw) { continue }
  try { $parsed = $raw | ConvertFrom-Json } catch { continue }
  $txs = $parsed.activities
  if (-not $txs -or $txs.Count -eq 0) { continue }

  $archiveFile = Join-Path $baseDir "$($w[1])-archive.json"
  $existing = @()
  if (Test-Path $archiveFile) { try { $existing = (Get-Content $archiveFile -Raw) | ConvertFrom-Json } catch {}; if (-not $existing -or -not ($existing -is [array])) { $existing = @() } }
  $merged = Merge-Txs $existing $txs
  $merged = $merged | Sort @{E={[long]$_.timestamp}} -Descending
  ($merged | ConvertTo-Json -Compress) | Set-Content $archiveFile -Encoding UTF8

  # Latest activity
  $latest = $txs[0]
  $tsx = [DateTimeOffset]::FromUnixTimeSeconds([long]$latest.timestamp).DateTime.ToLocalTime()
  $ageMin = [math]::Round(($now - $tsx).TotalMinutes, 0)
  $sym = if ($latest.token.symbol) { $latest.token.symbol } else { $latest.token.address.Substring(0,8) }
  $side = if ($latest.event_type -eq "buy") { "BUY" } else { "SELL" }
  $val = usd $latest.cost_usd

  # Get new tx count
  $newCount = 0
  $cutoff = [DateTimeOffset]::Now.AddHours(-1).ToUnixTimeSeconds()
  $newCount = ($txs | Where { [long]$_.timestamp -gt $cutoff }).Count

  Write-Host "  [$($w[1])] $side $sym `$$([math]::Round($val,0)) - ${ageMin}m ago (+$newCount txns)" -ForegroundColor $(if($ageMin -le 10){"Green"}else{"DarkGray"})
}

# Generate status file
$now = Get-Date
$cutoff1h = [DateTimeOffset]::Now.AddHours(-1).ToUnixTimeSeconds()
$cutoff6h = [DateTimeOffset]::Now.AddHours(-6).ToUnixTimeSeconds()
$cutoff24h = [DateTimeOffset]::Now.AddHours(-24).ToUnixTimeSeconds()

$statusFile = Join-Path $statusDir "status-$ts.json"
$statusData = @()

foreach($w in $wallets) {
  $file = Join-Path $baseDir "$($w[1])-archive.json"
  if (-not (Test-Path $file)) { continue }
  try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch { continue }
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { continue }

  $totalTx = $txs.Count
  $tx1h = ($txs | Where { [long]$_.timestamp -gt $cutoff1h }).Count
  $tx6h = ($txs | Where { [long]$_.timestamp -gt $cutoff6h }).Count
  $tx24h = ($txs | Where { [long]$_.timestamp -gt $cutoff24h }).Count

  $latest = $txs | Sort @{E={[long]$_.timestamp}} -Desc | Select -First 1
  $lastActivity = [DateTimeOffset]::FromUnixTimeSeconds([long]$latest.timestamp).DateTime.ToLocalTime().ToString("HH:mm:ss")
  $lastAgeMin = [math]::Round(($now - [DateTimeOffset]::FromUnixTimeSeconds([long]$latest.timestamp).DateTime).TotalMinutes, 0)

  $statusData += [PSCustomObject]@{
    Wallet = $w[1]
    TotalTx = $totalTx
    Tx1h = $tx1h
    Tx6h = $tx6h
    Tx24h = $tx24h
    LastActivity = $lastActivity
    LastAgeMin = $lastAgeMin
    LastTxHash = $latest.tx_hash
    LastToken = if ($latest.token.symbol) { $latest.token.symbol } else { $latest.token.address.Substring(0,8) }
    LastSide = $latest.event_type
    LastUsd = [math]::Round((usd $latest.cost_usd), 0)
  }
}

$statusData | ConvertTo-Json | Set-Content $statusFile -Encoding UTF8

Write-Host ""
Write-Host "Status saved: $statusFile" -ForegroundColor DarkGray