param(
  [string]$ApiKey = "gmgn_solbscbaseethmonadtron",
  [int]$Pages = 3,
  [int]$Limit = 100
)

# ============================================================
# FIX: PowerShell "-or 0" converts strings to 1 (bug!)
# Always use $usd() for USD conversion
# ============================================================
function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
$ts = (Get-Date -Format "yyyyMMdd-HHmmss")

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
  $seen = @{}
  $merged = @()
  foreach($tx in $Existing) { if ($tx.tx_hash -and -not $seen.ContainsKey($tx.tx_hash)) { $seen[$tx.tx_hash] = $true; $merged += $tx } }
  foreach($tx in $New) { if ($tx.tx_hash -and -not $seen.ContainsKey($tx.tx_hash)) { $seen[$tx.tx_hash] = $true; $merged += $tx } }
  $merged
}

Write-Host "==============================================" -ForegroundColor Cyan
Write-Host "  MONITOR ALL - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor Cyan
Write-Host "==============================================" -ForegroundColor Cyan

# ========== PHASE 1: FETCH ==========
foreach($w in $wallets) {
  Write-Host "`n[$($w[1])] Fetching..." -ForegroundColor Yellow
  $allTxs = @()
  $cursor = $null

  for ($page = 0; $page -lt $Pages; $page++) {
    $args = @("portfolio","activity","--chain","sol","--wallet",$w[0],"--limit",$Limit,"--type","buy","--type","sell","--raw")
    if ($cursor) { $args += "--cursor"; $args += $cursor }
    $raw = gmgn-cli @args 2>$null
    if (-not $raw) { break }
    try { $parsed = $raw | ConvertFrom-Json } catch { break }
    $activities = $parsed.activities
    if (-not $activities -or $activities.Count -eq 0) { break }
    $allTxs += $activities
    if ($parsed.next) { $cursor = $parsed.next }
    elseif ($parsed.cursor) { $cursor = $parsed.cursor }
    elseif ($parsed.next_cursor) { $cursor = $parsed.next_cursor }
    else { break }
  }

  $archiveFile = Join-Path $baseDir "$($w[1])-archive.json"
  $existing = @()
  if (Test-Path $archiveFile) { try { $existing = (Get-Content $archiveFile -Raw) | ConvertFrom-Json } catch {}; if (-not $existing -or -not ($existing -is [array])) { $existing = @() } }

  $merged = Merge-Txs $existing $allTxs
  $merged = $merged | Sort @{E={[long]$_.timestamp}} -Descending
  ($merged | ConvertTo-Json -Compress) | Set-Content $archiveFile -Encoding UTF8

  $totalTx = $merged.Count
  Write-Host "  +$($allTxs.Count) txs | Total archive: $totalTx" -ForegroundColor Green
}

# ========== PHASE 2: DEEP ANALYSIS ==========
Write-Host "`n========== PATTERN ANALYSIS ==========" -ForegroundColor Cyan

foreach($n in $wallets | % { $_[1] }) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "${n}: no data"; continue }

  $total = $txs.Count
  $buys = $txs | Where { $_.event_type -eq "buy" }; $sells = $txs | Where { $_.event_type -eq "sell" }
  $b = $buys.Count; $s = $sells.Count

  $rangeStart = [DateTimeOffset]::FromUnixTimeSeconds([long]$txs[-1].timestamp).DateTime.ToLocalTime().ToString("MM/dd HH:mm")
  $rangeEnd = [DateTimeOffset]::FromUnixTimeSeconds([long]$txs[0].timestamp).DateTime.ToLocalTime().ToString("MM/dd HH:mm")
  $durationH = [math]::Round(($txs[0].timestamp - $txs[-1].timestamp) / 3600, 1)

  # Group by token
  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }
  $unique = $groups.Count

  # WAC PnL, hold time, volume
  $closed = 0; $wins = 0; $losses = 0; $holdMins = @()
  $totalBuyUsd = 0; $totalSellUsd = 0; $realizedPnl = 0; $buyCount = 0; $sellCount = 0

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }; $gSells = $entries | Where { $_.event_type -eq "sell" }
    $posAmt = 0; $posCost = 0

    foreach($t in $entries) {
      $amt = usd $t.token_amount
      $val = usd $t.cost_usd
      if ($t.event_type -eq "buy") { $posAmt += $amt; $posCost += $val; $totalBuyUsd += $val; $buyCount++ }
      else {
        $sellAmt = [Math]::Min($amt, [Math]::Max($posAmt, 0))
        if ($posAmt -gt 0 -and $sellAmt -gt 0) {
          $avgCost = $posCost / $posAmt
          $realizedPnl += $val - ($avgCost * $sellAmt)
          $posAmt -= $sellAmt; $posCost -= $avgCost * $sellAmt
        }
        $totalSellUsd += $val; $sellCount++
      }
    }

    if ($gBuys.Count -gt 0 -and $gSells.Count -gt 0) {
      $closed++
      $holdSec = [long]$gSells[-1].timestamp - [long]$gBuys[0].timestamp
      if ($holdSec -gt 0) { $holdMins += $holdSec / 60 }
      $avgBuyPx = [double](($gBuys | Measure -Ave price_usd).Average -or 0)
      $avgSellPx = [double](($gSells | Measure -Ave price_usd).Average -or 0)
      if ($avgSellPx -gt $avgBuyPx) { $wins++ } else { $losses++ }
    }
  }

  $txWinRate = if ($wins+$losses -gt 0) { "$([math]::Round($wins/($wins+$losses)*100,1))%" } else { "N/A" }
  $netPnl = [math]::Round($realizedPnl, 2)
  $roiPct = if ($totalBuyUsd -gt 0) { [math]::Round($realizedPnl/$totalBuyUsd*100,2) } else { 0 }
  $avgHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Ave).Average, 1) } else { 0 }
  $minHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Min).Minimum, 1) } else { 0 }
  $maxHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Max).Maximum, 1) } else { 0 }

  # Top tokens by REAL USD volume
  $freq = @{}
  foreach($t in $txs) {
    $sym = if ($t.token.symbol) { $t.token.symbol } else { $t.token.address.Substring(0,8) }
    if (-not $freq.ContainsKey($sym)) { $freq[$sym] = @(0,0,0) }
    if ($t.event_type -eq "buy") { $freq[$sym][0]++; $freq[$sym][2] += usd $t.cost_usd }
    else { $freq[$sym][1]++; $freq[$sym][2] += usd $t.cost_usd }
  }
  $top5 = $freq.GetEnumerator() | Sort { $_.Value[2] } -Desc | Select -First 5

  # Launchpad
  $lps = @{}
  foreach($t in $txs) { $lp = if ($t.launchpad) { $t.launchpad } else { "unknown" }; if (-not $lps.ContainsKey($lp)) { $lps[$lp] = 0 }; $lps[$lp]++ }
  $topLP = ($lps.GetEnumerator() | Sort Value -Desc | Select -First 2).Key -join ", "

  # Hour distribution
  $hours = @{}
  foreach($t in $txs) { $h = [DateTimeOffset]::FromUnixTimeSeconds([long]$t.timestamp).Hour; if (-not $hours.ContainsKey($h)) { $hours[$h] = 0 }; $hours[$h]++ }
  $peakH = ($hours.GetEnumerator() | Sort Value -Desc | Select -First 1).Key
  $spread = $hours.Count

  # Avg trade size
  $avgBuySize = if ($buyCount -gt 0) { $totalBuyUsd / $buyCount } else { 0 }
  $avgSellSize = if ($sellCount -gt 0) { $totalSellUsd / $sellCount } else { 0 }

  # Profile
  $ratio = $b / [Math]::Max($s, 1)
  if ($ratio -ge 0.8 -and $ratio -le 1.3) { $behavior = "SCALPER (balanced)" }
  elseif ($ratio -gt 1.3) { $behavior = "ACCUMULATOR" }
  else { $behavior = "DISTRIBUTOR" }

  $timeframe = if ($avgHold -le 10) { "ULTRA SCALP (<10m)" } elseif ($avgHold -le 60) { "SCALP (10-60m)" } elseif ($avgHold -le 360) { "INTRADAY (1-6h)" } else { "SWING (>6h)" }

  $wrVal = if ($txWinRate -ne "N/A") { [double]($txWinRate -replace "%","") } else { 0 }
  $risk = if ($wrVal -gt 50) { "LOW" } elseif ($wrVal -gt 30) { "MEDIUM" } else { "HIGH" }

  Write-Host ("`n" + "-" * 60)
  Write-Host "  ${n}" -ForegroundColor Yellow
  Write-Host ("-" * 60)
  Write-Host "  Periode     : $rangeStart - $rangeEnd (${durationH}j)"
  Write-Host "  Transaksi   : $total (B:$b / S:$s) | ratio $([math]::Round($ratio,2))"
  Write-Host "  Volume      : Buy=`$$([math]::Round($totalBuyUsd,0)) | Sell=`$$([math]::Round($totalSellUsd,0))"
  Write-Host "  Avg Tx Size : Buy=`$$([math]::Round($avgBuySize,0)) | Sell=`$$([math]::Round($avgSellSize,0))"
  Write-Host "  Realized PnL: $([math]::Round($realizedPnl,0)) USD | ROI: $roiPct%"
  Write-Host "  Token WR    : $txWinRate ($wins W / $losses L)"
  Write-Host "  Hold Time   : avg=${avgHold}m min=${minHold}m max=${maxHold}m"
  Write-Host "  Token       : $unique unik, $closed exited"
  Write-Host "  Launchpad   : $topLP"
  Write-Host "  Aktif       : ${peakH}:00 UTC ($spread jam)"
  Write-Host "  PROFILE     : $behavior | $timeframe | Risk $risk" -ForegroundColor Cyan
  Write-Host ""
  Write-Host "  Top tokens (by USD vol):"
  $rank = 1
  foreach($t in $top5) {
    $pct = if ($totalBuyUsd+$totalSellUsd -gt 0) { [math]::Round($t.Value[2]/($totalBuyUsd+$totalSellUsd)*100,1) } else { 0 }
    $dir = if ($t.Value[0] -gt $t.Value[1]) { "ACCUM" } else { "DIST" }
    Write-Host "    $rank. $($t.Key): $($t.Value[0])B/$($t.Value[1])S `$$([math]::Round($t.Value[2],0)) ($pct% vol) ($dir)"
    $rank++
  }
}

# ========== PHASE 3: LIVE STATUS ==========
Write-Host "`n========== LIVE TRADES (2 menit terakhir) ==========" -ForegroundColor Cyan
$now = [DateTimeOffset]::Now.ToUnixTimeSeconds()
$cutoff2m = $now - 120

foreach($w in $wallets) {
  $raw = gmgn-cli portfolio activity --chain sol --wallet $w[0] --limit 20 --type buy --type sell --raw 2>$null
  if (-not $raw) { continue }
  try { $parsed = $raw | ConvertFrom-Json; $live = $parsed.activities | Where { $_ -and $_.timestamp -and ([long]$_.timestamp) -gt $cutoff2m } } catch { continue }
  if (-not $live -or $live.Count -eq 0) { Write-Host "  $($w[1]): idle" -ForegroundColor DarkGray; continue }

  $sym = if ($live[0].token.symbol) { $live[0].token.symbol } else { $live[0].token.address.Substring(0,8) }
  $side = if ($live[0].event_type -eq "buy") { "BUY" } else { "SELL" }
  $tt = [DateTimeOffset]::FromUnixTimeSeconds([long]$live[0].timestamp).DateTime.ToLocalTime().ToString("HH:mm:ss")
  $usdVal = usd $live[0].cost_usd
  Write-Host "  [$($w[1])] $tt $side $sym `$$([math]::Round($usdVal,0)) ($($live.Count) txns)" -ForegroundColor Green
}

Write-Host "`n==============================================" -ForegroundColor Cyan
Write-Host "  Snapshot: $ts" -ForegroundColor DarkGray
$totalArchive = (Get-ChildItem $baseDir -Filter *-archive.json | % { (Get-Content $_.FullName -Raw | ConvertFrom-Json).Count } | Measure -Sum).Sum
Write-Host "  Total archive: $totalArchive transactions" -ForegroundColor White
Write-Host "  Run again: .\monitor-all.ps1" -ForegroundColor DarkGray
Write-Host "==============================================" -ForegroundColor Cyan