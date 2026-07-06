param([string]$ApiKey = "gmgn_solbscbaseethmonadtron")

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"

$wallets = @("mesin1","mesin2","ecek","tester","swing3","pump","copy2","copy1","aneh","scalp3","cabang","nansen1","grid1","longplay2","6667","bundler","gain","scalp2","bundler3","bundler4")

foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "${n}: no data`n"; continue }

  $total = $txs.Count
  $buys = $txs | Where { $_.event_type -eq "buy" }
  $sells = $txs | Where { $_.event_type -eq "sell" }
  $b = $buys.Count; $s = $sells.Count

  $rangeEnd = [DateTimeOffset]::FromUnixTimeSeconds([long]$txs[0].timestamp).DateTime.ToLocalTime().ToString("MM/dd HH:mm")
  $rangeStart = [DateTimeOffset]::FromUnixTimeSeconds([long]$txs[-1].timestamp).DateTime.ToLocalTime().ToString("MM/dd HH:mm")
  $durationH = [math]::Round(($txs[0].timestamp - $txs[-1].timestamp) / 3600, 1)

  # Group by token
  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }
  $unique = $groups.Count

  # Per-token WAC analysis
  $closed = 0; $wins = 0; $losses = 0
  $holdMins = @()
  $totalBuyUsd = 0; $totalSellUsd = 0
  $buyCount = 0; $sellCount = 0
  $grossProfit = 0; $grossLoss = 0
  $profitTxs = 0; $lossTxs = 0
  $tokenPnlData = @()  # store pnl per token for distribution

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    $gSells = $entries | Where { $_.event_type -eq "sell" }
    $posAmt = 0; $posCost = 0; $tokenPnl = 0

    foreach($t in $entries) {
      $amt = usd $t.token_amount
      $val = usd $t.cost_usd
      if ($t.event_type -eq "buy") {
        $posAmt += $amt; $posCost += $val; $totalBuyUsd += $val; $buyCount++
      } else {
        $sellAmt = [Math]::Min($amt, [Math]::Max($posAmt, 0))
        if ($posAmt -gt 0 -and $sellAmt -gt 0) {
          $avgCost = $posCost / $posAmt
          $pnl = $val - ($avgCost * $sellAmt)
          $tokenPnl += $pnl
          if ($pnl -gt 0) { $grossProfit += $pnl; $profitTxs++ } else { $grossLoss += [Math]::Abs($pnl); $lossTxs++ }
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
      $tokenPnlData += [PSCustomObject]@{ Token = if ($entries[0].token.symbol) { $entries[0].token.symbol } else { $entries[0].token.address.Substring(0,8) }; PnL = $tokenPnl }
    }
  }

  # Core metrics
  $realizedPnl = $grossProfit - $grossLoss
  $roiPct = if ($totalBuyUsd -gt 0) { [math]::Round($realizedPnl/$totalBuyUsd*100, 2) } else { 0 }
  $profitFactor = if ($grossLoss -gt 0) { [math]::Round($grossProfit/$grossLoss, 4) } else { if ($grossProfit -gt 0) { "INF" } else { 0 } }
  $txWinRate = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($profitTxs/($profitTxs+$lossTxs)*100, 1) } else { 0 }
  $tokenWinRate = if ($wins+$losses -gt 0) { [math]::Round($wins/($wins+$losses)*100, 1) } else { 0 }

  # Hold time stats
  $avgHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Ave).Average, 1) } else { 0 }
  $minHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Min).Minimum, 1) } else { 0 }
  $maxHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Max).Maximum, 1) } else { 0 }

  # Scale & behavior
  $ratio = if ($s -gt 0) { [math]::Round($b/$s, 2) } else { "N/A" }
  if ($ratio -is [double]) {
    if ($ratio -ge 0.8 -and $ratio -le 1.3) { $behavior = "SCALPER (balanced)" }
    elseif ($ratio -gt 1.3) { $behavior = "ACCUMULATOR" }
    else { $behavior = "DISTRIBUTOR" }
  } else { $behavior = "N/A" }
  $timeframe = if ($avgHold -le 10) { "ULTRA SCALP (<10m)" } elseif ($avgHold -le 60) { "SCALP (10-60m)" } elseif ($avgHold -le 360) { "INTRADAY (1-6h)" } else { "SWING (>6h)" }
  $risk = if ($tokenWinRate -gt 50) { "LOW" } elseif ($tokenWinRate -gt 30) { "MEDIUM" } else { "HIGH" }

  # Avg trade size
  $avgBuySize = if ($buyCount -gt 0) { $totalBuyUsd / $buyCount } else { 0 }
  $avgSellSize = if ($sellCount -gt 0) { $totalSellUsd / $sellCount } else { 0 }

  # Top tokens by USD vol
  $freq = @{}
  foreach($t in $txs) {
    $sym = if ($t.token.symbol) { $t.token.symbol } else { $t.token.address.Substring(0,8) }
    if (-not $freq.ContainsKey($sym)) { $freq[$sym] = @(0,0,0,0.0) }
    if ($t.event_type -eq "buy") { $freq[$sym][0]++; $freq[$sym][2] += usd $t.cost_usd }
    else { $freq[$sym][1]++; $freq[$sym][2] += usd $t.cost_usd }
  }
  $top5 = $freq.GetEnumerator() | Sort { $_.Value[2] } -Desc | Select -First 5

  # Launchpad
  $lps = @{}
  foreach($t in $txs) { $lp = if ($t.launchpad) { $t.launchpad } else { "unknown" }; if (-not $lps.ContainsKey($lp)) { $lps[$lp] = 0 }; $lps[$lp]++ }
  $topLP = ($lps.GetEnumerator() | Sort Value -Desc | Select -First 2).Key -join ", "

  # Hour dist
  $hours = @{}
  foreach($t in $txs) { $h = [DateTimeOffset]::FromUnixTimeSeconds([long]$t.timestamp).Hour; if (-not $hours.ContainsKey($h)) { $hours[$h] = 0 }; $hours[$h]++ }
  $peakH = ($hours.GetEnumerator() | Sort Value -Desc | Select -First 1).Key
  $spread = $hours.Count

  # EV per trade
  $totalTrades = $profitTxs + $lossTxs
  $evPerTrade = if ($totalTrades -gt 0) { [math]::Round($realizedPnl/$totalTrades, 2) } else { 0 }

  # ===== OUTPUT =====
  Write-Host ("`n" + "=" * 65)
  Write-Host "  ${n}" -ForegroundColor Yellow
  Write-Host ("=" * 65)
  Write-Host "  PERIOD    : $rangeStart  -  $rangeEnd  (${durationH}h)" -ForegroundColor DarkGray
  Write-Host ""
  Write-Host "  TRANSACTIONS" -ForegroundColor Cyan
  Write-Host "    Total       : $total"
  Write-Host "    Buy         : $b  ($buyCount txns, avg `$$([math]::Round($avgBuySize,0))/tx)"
  Write-Host "    Sell        : $s  ($sellCount txns, avg `$$([math]::Round($avgSellSize,0))/tx)"
  Write-Host "    B/S Ratio   : $ratio"
  Write-Host "    Unique Tok  : $unique"
  Write-Host "    Closed Tok  : $closed"
  Write-Host ""
  Write-Host "  VOLUME & PNL" -ForegroundColor Cyan
  Write-Host "    Buy Vol     : `$$([math]::Round($totalBuyUsd,0))"
  Write-Host "    Sell Vol    : `$$([math]::Round($totalSellUsd,0))"
  Write-Host "    Realized PnL: `$$([math]::Round($realizedPnl,2))" -ForegroundColor $(if($realizedPnl -ge 0){"Green"}else{"Red"})
  Write-Host "    ROI         : $roiPct%" -ForegroundColor $(if($roiPct -ge 0){"Green"}else{"Red"})
  Write-Host "    Profit Tx   : $profitTxs"
  Write-Host "    Loss Tx     : $lossTxs"
  Write-Host "    Gross Profit: `$$([math]::Round($grossProfit,2))"
  Write-Host "    Gross Loss  : `$$([math]::Round($grossLoss,2))"
  Write-Host "    Profit Fact : $profitFactor" -ForegroundColor $(if($profitFactor -is [double] -and $profitFactor -ge 1.5){"Green"}elseif($profitFactor -is [double] -and $profitFactor -ge 1){"Yellow"}else{"Red"})
  Write-Host "    EV/Trade    : `$$evPerTrade" -ForegroundColor $(if($evPerTrade -ge 0){"Green"}else{"Red"})
  Write-Host ""
  Write-Host "  WINRATES" -ForegroundColor Cyan
  Write-Host "    Token WR    : $tokenWinRate% ($wins W / $losses L)"
  Write-Host "    Trade WR    : $txWinRate% ($profitTxs W / $lossTxs L)" -ForegroundColor $(if($txWinRate -ge 50){"Green"}else{"Red"})
  Write-Host ""
  Write-Host "  TIMING" -ForegroundColor Cyan
  Write-Host "    Hold Time   : avg=${avgHold}m  min=${minHold}m  max=${maxHold}m"
  Write-Host "    Active Hours: $spread jam, peak ${peakH}:00 UTC"
  Write-Host ""
  Write-Host "  PROFILE    : $behavior | $timeframe | Risk $risk" -ForegroundColor Magenta
  Write-Host "  Launchpad  : $topLP"
  Write-Host ""
  Write-Host "  TOP TOKENS (by USD vol):"
  $rank = 1
  foreach($t in $top5) {
    $pct = if ($totalBuyUsd+$totalSellUsd -gt 0) { [math]::Round($t.Value[2]/($totalBuyUsd+$totalSellUsd)*100,1) } else { 0 }
    $dir = if ($t.Value[0] -gt $t.Value[1]) { "ACCUM" } else { "DIST" }
    Write-Host "    $rank. $($t.Key): $($t.Value[0])B/$($t.Value[1])S `$$([math]::Round($t.Value[2],0)) ($pct%) ($dir)"
    $rank++
  }

  # Top 5 tokens by PnL
  $best = $tokenPnlData | Sort PnL -Desc | Select -First 3
  $worst = $tokenPnlData | Sort PnL | Select -First 3
  Write-Host ""
  Write-Host "  TOP WINNERS:"
  foreach($t in $best) { Write-Host "    +$([math]::Round($t.PnL,2))  $($t.Token)" -ForegroundColor Green }
  Write-Host "  TOP LOSERS:"
  foreach($t in $worst) { Write-Host "    $([math]::Round($t.PnL,2))  $($t.Token)" -ForegroundColor Red }
}

Write-Host "`n"