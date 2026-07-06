param([string]$ApiKey = "gmgn_solbscbaseethmonadtron")

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"

$wallets = @("mesin1","mesin2","ecek","tester","swing3","pump","copy2","copy1","aneh","scalp3","cabang","nansen1","grid1","longplay2","6667","bundler","gain","scalp2","bundler3","bundler4")

Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  TRADING STYLE ANALYSIS - $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan

foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "${n}: no data`n"; continue }

  $total = $txs.Count
  $buys = $txs | Where { $_.event_type -eq "buy" }
  $sells = $txs | Where { $_.event_type -eq "sell" }
  $b = $buys.Count; $s = $sells.Count

  if ($b -eq 0) { Write-Host "`n--- $n ---"; Write-Host "  [NO BUYS - sell-only / distributor]`n"; continue }

  # Group by token
  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }
  $unique = $groups.Count
  $txPerToken = [math]::Round($total / [Math]::Max($unique,1), 1)

  # Per-token analysis
  $holdTimes = @(); $dcas = 0; $singles = 0; $earlyEntries = 0
  $launchGaps = @(); $firstBuyTimes = @()
  $multiBuyTokens = 0; $singleBuyTokens = 0

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    $gSells = $entries | Where { $_.event_type -eq "sell" }

    # Hold time per closed position
    if ($gBuys.Count -gt 0 -and $gSells.Count -gt 0) {
      $firstBuy = [long]$gBuys[0].timestamp
      $lastSell = [long]$gSells[-1].timestamp
      $holdSec = $lastSell - $firstBuy
      if ($holdSec -gt 0) { $holdTimes += $holdSec / 60 }
    }

    # DCA detection: multiple buys on same token
    if ($gBuys.Count -gt 1) { $dcas++; $multiBuyTokens++ }
    elseif ($gBuys.Count -eq 1) { $singles++; $singleBuyTokens++ }

    # Early entry: first buy timestamp vs token creation
    if ($gBuys.Count -gt 0) {
      $firstBuyTs = [long]$gBuys[0].timestamp
      $firstBuyTimes += $firstBuyTs

      # Try to get token creation time from any entry
      $tokenCreated = $null
      $firstEntry = $entries[0]
      if ($firstEntry.token.created_timestamp) {
        $tokenCreated = [long]$firstEntry.token.created_timestamp
      } elseif ($firstEntry.token.pair_created_at) {
        $tokenCreated = [long]$firstEntry.token.pair_created_at
      }

      if ($tokenCreated -and $tokenCreated -gt 0) {
        $gapMin = ($firstBuyTs - $tokenCreated) / 60
        $launchGaps += $gapMin
        if ($gapMin -le 30) { $earlyEntries++ }
      }
    }
  }

  # Hold time stats
  $avgHold = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Measure -Ave).Average, 1) } else { 0 }
  $medHold = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Sort)[[math]::Floor($holdTimes.Count/2)], 1) } else { 0 }
  $minHold = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Measure -Min).Minimum, 1) } else { 0 }
  $maxHold = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Measure -Max).Maximum, 1) } else { 0 }
  $holdPct = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Where {$_ -le 10}).Count / $holdTimes.Count * 100, 1) } else { 0 }

  # Launch gap stats
  $avgLaunchGap = if ($launchGaps.Count -gt 0) { [math]::Round(($launchGaps | Measure -Ave).Average, 1) } else { "N/A" }
  $earlyPct = if ($launchGaps.Count -gt 0) { [math]::Round($earlyEntries/$launchGaps.Count*100, 1) } else { 0 }

  # DCA ratio
  $dcaRate = if ($dcas+$singles -gt 0) { [math]::Round($dcas/($dcas+$singles)*100, 1) } else { 0 }

  # Tx frequency (tx per hour)
  $rangeH = if ($txs.Count -ge 2) { ($txs[0].timestamp - $txs[-1].timestamp) / 3600 } else { 1 }
  if ($rangeH -le 0) { $rangeH = 0.1 }
  $txPerHour = [math]::Round($total / $rangeH, 1)

  # Avg buy size (USD)
  $buySizes = @()
  foreach($t in $buys) { $v = usd $t.cost_usd; if ($v -gt 0) { $buySizes += $v } }
  $avgBuySize = if ($buySizes.Count -gt 0) { [math]::Round(($buySizes | Measure -Ave).Average, 0) } else { 0 }
  $sizeCV = if ($buySizes.Count -gt 1) {
    $avg = ($buySizes | Measure -Ave).Average
    $std = [math]::Sqrt(($buySizes | % { ($_ - $avg) * ($_ - $avg) } | Measure -Sum).Sum / ($buySizes.Count-1))
    if ($avg -gt 0) { [math]::Round($std/$avg*100, 1) } else { 0 }
  } else { 0 }

  # New token ratio (tokens with only 1-2 buys = sniper/early)
  $sniperTokens = 0
  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr]
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    if ($gBuys.Count -le 2 -and $gBuys.Count -ge 1) { $sniperTokens++ }
  }
  $sniperPct = if ($unique -gt 0) { [math]::Round($sniperTokens/$unique*100, 1) } else { 0 }

  # ---- CLASSIFICATION ----
  $styles = @()

  # 1. Hold duration
  if ($avgHold -le 5) { $styles += "ULTRA-SCALP" }
  elseif ($avgHold -le 30) { $styles += "SCALP" }
  elseif ($avgHold -le 360) { $styles += "INTRADAY" }
  else { $styles += "SWING" }

  # 2. DCA behavior
  if ($dcaRate -ge 50) { $styles += "DCA" }
  elseif ($sniperPct -ge 60) { $styles += "SNIPER" }

  # 3. Early entry
  if ($earlyPct -ge 40) { $styles += "EARLY" }
  elseif ($earlyPct -ge 15) { $styles += "MID" }
  else { $styles += "LATE" }

  # 4. Frequency
  if ($txPerHour -ge 20) { $styles += "HIGH-FREQ" }
  elseif ($txPerHour -ge 5) { $styles += "MED-FREQ" }
  else { $styles += "LOW-FREQ" }

  # 5. Size consistency
  if ($sizeCV -le 30 -and $avgBuySize -gt 0) { $styles += "FIXED-SIZE" }
  elseif ($sizeCV -gt 70) { $styles += "VARIABLE-SIZE" }

  # 6. Behavior
  $ratio = if ($s -gt 0) { $b/$s } else { 99 }
  if ($ratio -ge 2) { $styles += "ACCUMULATOR" }
  elseif ($ratio -le 0.3) { $styles += "DISTRIBUTOR" }
  else { $styles += "BALANCED" }

  $styleLabel = $styles -join " | "

  # ---- TOP EARLY ENTRIES ----
  $earlyList = @()
  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $first = $entries[0]
    $ts = [long]$first.timestamp
    if ($first.token.created_timestamp -or $first.token.pair_created_at) {
      $created = if ($first.token.created_timestamp) { [long]$first.token.created_timestamp } else { [long]$first.token.pair_created_at }
      $gap = ($ts - $created) / 60
      if ($gap -le 60) {
        $sym = if ($first.token.symbol) { $first.token.symbol } else { $first.token.address.Substring(0,8) }
        $earlyList += [PSCustomObject]@{ Token=$sym; GapMin=[math]::Round($gap,1); Ts=$ts; Created=$created }
      }
    }
  }
  $topEarly = $earlyList | Sort GapMin | Select -First 5

  # ---- WAC PnL & Winrate ----
  $grossProfit = 0; $grossLoss = 0; $profitTxs = 0; $lossTxs = 0
  $wins = 0; $losses = 0; $closed = 0
  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $pAmt = 0; $pCost = 0
    foreach($t in $entries) {
      $amt = usd $t.token_amount; $val = usd $t.cost_usd
      if ($t.event_type -eq "buy") { $pAmt += $amt; $pCost += $val }
      else {
        $sAmt = [Math]::Min($amt, [Math]::Max($pAmt, 0))
        if ($pAmt -gt 0 -and $sAmt -gt 0) {
          $avg = $pCost / $pAmt; $pnl = $val - ($avg * $sAmt)
          if ($pnl -gt 0) { $grossProfit += $pnl; $profitTxs++ } else { $grossLoss += [Math]::Abs($pnl); $lossTxs++ }
          $pAmt -= $sAmt; $pCost -= $avg * $sAmt
        }
      }
    }
    $gBuys = $entries | Where { $_.event_type -eq "buy" }; $gSells = $entries | Where { $_.event_type -eq "sell" }
    if ($gBuys -and $gSells) {
      $closed++
      $avgB = [double](($gBuys | Measure -Ave price_usd).Average -or 0)
      $avgS = [double](($gSells | Measure -Ave price_usd).Average -or 0)
      if ($avgS -gt $avgB) { $wins++ } else { $losses++ }
    }
  }
  $pnl = $grossProfit - $grossLoss
  $wr = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($profitTxs/($profitTxs+$lossTxs)*100,1) } else { 0 }
  $tokenWr = if ($wins+$losses -gt 0) { [math]::Round($wins/($wins+$losses)*100,1) } else { 0 }

  # ---- OUTPUT ----
  Write-Host ("`n" + "=" * 70)
  Write-Host "  $n" -ForegroundColor Yellow
  Write-Host ("=" * 70)
  Write-Host "  [STYLE] $styleLabel" -ForegroundColor Magenta
  Write-Host "  [PnL] `$$([math]::Round($pnl,0)) | ROI: $(if ((usd (($buys|Measure -Sum cost_usd).Sum)) -gt 0) { [math]::Round($pnl/(usd (($buys|Measure -Sum cost_usd).Sum))*100,1) } else { 0 })% | PF: $(if ($grossLoss -gt 0) { [math]::Round($grossProfit/$grossLoss,2) } else { 'INF' })" -ForegroundColor $(if($pnl -ge 0){"Green"}else{"Red"})
  Write-Host ""
  Write-Host "  -- TRANSACTIONS --"
  Write-Host "  Total: $total txns (B:$b / S:$s)"
  Write-Host "  Unique tokens: $unique ($txPerToken tx/token)"
  Write-Host "  Tx frequency: $txPerHour tx/hour (range ${rangeH}h)"
  Write-Host ""
  Write-Host "  -- HOLD TIME --"
  Write-Host "  Avg: ${avgHold}m | Median: ${medHold}m | Range: ${minHold}m - ${maxHold}m"
  Write-Host "  Sub-10min: $holdPct% of closed positions"
  Write-Host ""
  Write-Host "  -- DCA vs SNIPE --"
  Write-Host "  Multi-buy tokens: $multiBuyTokens ($dcaRate% of tokens)"
  Write-Host "  Single-buy tokens: $singleBuyTokens ($([math]::Round(100-$dcaRate,1))%)"
  Write-Host "  Sniper tokens (1-2 buys): $sniperTokens ($sniperPct%)"
  Write-Host ""
  Write-Host "  -- ENTRY TIMING --"
  if ($avgLaunchGap -ne "N/A") {
    Write-Host "  Avg launch-to-buy gap: ${avgLaunchGap}min"
    Write-Host "  Early entries (<30min): $earlyPct%"
  }
  if ($topEarly.Count -gt 0) {
    Write-Host "  Fastest entries:"
    foreach($e in $topEarly) {
      $ct = [DateTimeOffset]::FromUnixTimeSeconds($e.Created).DateTime.ToLocalTime().ToString("MM/dd HH:mm")
      Write-Host "    $($e.Token) - $($e.GapMin)min after launch ($ct)"
    }
  }
  Write-Host ""
  Write-Host "  -- POSITION SIZING --"
  Write-Host "  Avg buy: `$$avgBuySize | Size CV: $sizeCV% ($(if($sizeCV -le 30){"uniform"}elseif($sizeCV -le 70){"moderate"}else{"erratic"}))"
  Write-Host ""
  Write-Host "  -- WINRATE --"
  Write-Host "  Trade WR: $wr% ($profitTxs W / $lossTxs L)"
  Write-Host "  Token WR: $tokenWr% ($wins W / $losses L)"
}

Write-Host "`n"