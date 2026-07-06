param([string]$ApiKey = "gmgn_solbscbaseethmonadtron")

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$wallets = @("mesin1","mesin2","ecek","tester","swing3","pump","copy2","copy1","aneh","scalp3","cabang","nansen1","grid1","longplay2","6667","bundler","gain","scalp2","bundler3","bundler4")

Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  ATH-BASED TRADING STYLE ANALYSIS" -ForegroundColor Cyan
Write-Host "  $(Get-Date -Format 'yyyy-MM-dd HH:mm') WIB" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan

foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "`n  ${n}: no data"; continue }

  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }

  $grossProfit=0; $grossLoss=0; $profitTxs=0; $lossTxs=0; $totalBuyUsd=0; $totalSellUsd=0
  $tokenResults = @()
  $dcaCount = 0; $singleCount = 0
  $athExits = 0; $nearAthExits = 0; $lowExits = 0
  $holdMins = @()
  $launchGaps = @()
  $earlyEntries = 0

  Write-Host "`n--- $n ---" -ForegroundColor Yellow
  Write-Host "  Fetching ATH data for $($groups.Count) tokens..." -NoNewline

  $processed = 0
  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    $gSells = $entries | Where { $_.event_type -eq "sell" }
    $bCount = $gBuys.Count; $sCount = $gSells.Count

    $pAmt=0; $pCost=0; $buyList=@(); $sellList=@()
    foreach($t in $entries) {
      $amt=usd $t.token_amount; $val=usd $t.cost_usd; $px=usd $t.price_usd
      if ($t.event_type -eq "buy") { $pAmt+=$amt; $pCost+=$val; $totalBuyUsd+=$val; $buyList+= [PSCustomObject]@{Ts=[long]$t.timestamp; Price=$px; Amt=$amt} }
      else {
        $sAmt = [Math]::Min($amt, [Math]::Max($pAmt,0))
        if ($pAmt -gt 0 -and $sAmt -gt 0) {
          $avg = $pCost/$pAmt; $pnl = $val-($avg*$sAmt)
          if ($pnl -gt 0) { $grossProfit+=$pnl; $profitTxs++ } else { $grossLoss+=[Math]::Abs($pnl); $lossTxs++ }
          $sellList+= [PSCustomObject]@{Ts=[long]$t.timestamp; Price=$px; Amt=$sAmt; PnL=$pnl}
          $pAmt-=$sAmt; $pCost-=$avg*$sAmt
        }
        $totalSellUsd+=$val
      }
    }

    if ($bCount -eq 0) { continue }
    if ($bCount -ge 2) { $dcaCount++ } else { $singleCount++ }
    $processed++

    # Fetch token ATH from API (only for tokens with sells)
    $athPrice = $null
    $creationTs = $null
    if ($sCount -gt 0) {
      try {
        $raw = gmgn-cli token info --chain sol --address $addr --raw 2>$null
        if ($raw) {
          $info = $raw | ConvertFrom-Json
          if ($info.ath_price -and $info.ath_price -gt 0) { $athPrice = [double]$info.ath_price }
          if ($info.creation_timestamp -and $info.creation_timestamp -gt 0) { $creationTs = [long]$info.creation_timestamp }
        }
      } catch {}
    }

    # Early entry check
    if ($creationTs -and $creationTs -gt 0) {
      $firstBuyTs = [long]$gBuys[0].timestamp
      $gapMin = ($firstBuyTs - $creationTs) / 60
      $launchGaps += $gapMin
      if ($gapMin -le 30) { $earlyEntries++ }
    }

    # Hold time
    if ($sCount -gt 0 -and $bCount -gt 0) {
      $holdMin = ([long]$gSells[-1].timestamp - [long]$gBuys[0].timestamp) / 60
      if ($holdMin -gt 0) { $holdMins += $holdMin }
    }

    # Sell vs ATH analysis
    if ($athPrice -and $athPrice -gt 0 -and $sCount -gt 0) {
      $wacSellPrice = ($gSells | % { usd $_.cost_usd } | Measure -Sum).Sum / [Math]::Max(($gSells | % { usd $_.token_amount } | Measure -Sum).Sum, 0.000001)
      $sellToAthPct = [math]::Round($wacSellPrice / $athPrice * 100, 1)

      if ($sellToAthPct -ge 90) { $athExits++ }
      elseif ($sellToAthPct -ge 60) { $nearAthExits++ }
      else { $lowExits++ }

      # First buy price vs ATH
      $firstBuyPrice = usd $gBuys[0].price_usd
      $buyToAthPct = if ($athPrice -gt 0) { [math]::Round($firstBuyPrice / $athPrice * 100, 1) } else { 0 }
    } else {
      $sellToAthPct = 0; $buyToAthPct = 0
    }

    # Token PnL
    $tokenPnl = ($sellList | % PnL | Measure -Sum).Sum
    if ($tokenPnl -eq $null) { $tokenPnl = 0 }

    $sym = if ($entries[0].token.symbol) { $entries[0].token.symbol } else { $addr.Substring(0,8) }
    $tokenResults += [PSCustomObject]@{
      Token = $sym; Addr = $addr.Substring(0,12)
      Buys = $bCount; IsDCA = ($bCount -ge 2)
      HoldMin = [math]::Round($holdMin,1)
      FirstBuyPrice = $firstBuyPrice; AthPrice = $athPrice
      BuyVsAth = $buyToAthPct; SellVsAth = $sellToAthPct
      PnL = [math]::Round($tokenPnl,2)
      LaunchGap = if ($creationTs) { [math]::Round(($gBuys[0].timestamp - $creationTs)/60,1) } else { $null }
    }

    Write-Host "." -NoNewline -ForegroundColor DarkGray
  }

  Write-Host " done ($processed tokens)" -ForegroundColor Green

  # ---- CALCULATE METRICS ----
  $totalTokens = $tokenResults.Count
  if ($totalTokens -eq 0) { Write-Host "  No closed positions with ATH data"; continue }
  $pnl = $grossProfit - $grossLoss
  $roi = if ($totalBuyUsd -gt 0) { [math]::Round($pnl/$totalBuyUsd*100,2) } else { 0 }
  $pf = if ($grossLoss -gt 0) { [math]::Round($grossProfit/$grossLoss,4) } elseif ($grossProfit -gt 0) { 99 } else { 0 }
  $wr = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($profitTxs/($profitTxs+$lossTxs)*100,1) } else { 0 }
  $dcaRate = if ($dcaCount+$singleCount -gt 0) { [math]::Round($dcaCount/($dcaCount+$singleCount)*100,1) } else { 0 }
  $avgHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins|Measure-Ave).Average,1) } else { 0 }
  $medHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins|Sort)[[math]::Floor($holdMins.Count/2)],1) } else { 0 }
  $avgAthPct = if ($totalTokens -gt 0) { [math]::Round(($tokenResults|% SellVsAth|Measure-Ave).Average,1) } else { 0 }
  $avgBuyAth = if ($totalTokens -gt 0) { [math]::Round(($tokenResults|% BuyVsAth|Measure-Ave).Average,1) } else { 0 }
  $avgLaunchGap = if ($launchGaps.Count -gt 0) { [math]::Round(($launchGaps|Measure-Ave).Average,1) } else { $null }
  $earlyPct = if ($launchGaps.Count -gt 0) { [math]::Round($earlyEntries/$launchGaps.Count*100,1) } else { $null }

  # ---- CLASSIFICATION ----
  $class = @()
  # By hold time
  if ($avgHold -le 15) { $class += "ULTRA-SCALP" }
  elseif ($avgHold -le 60) { $class += "SCALP" }
  elseif ($avgHold -le 360) { $class += "SWING" }
  else { $class += "LONG" }
  # By DCA
  if ($dcaRate -ge 60) { $class += "DCA" } else { $class += "SINGLE-SHOT" }
  # By exit vs ATH
  $athExitRate = if ($totalTokens -gt 0) { [math]::Round($athExits/$totalTokens*100,1) } else { 0 }
  if ($athExitRate -ge 50) { $class += "ATH-EXIT" }
  elseif (($athExits+$nearAthExits)/[Math]::Max($totalTokens,1)*100 -ge 50) { $class += "NEAR-ATH" }
  else { $class += "LOW-EXIT" }
  # By entry timing
  if ($earlyPct -ne $null -and $earlyPct -ge 30) { $class += "EARLY" }
  elseif ($avgLaunchGap -ne $null -and $avgLaunchGap -le 120) { $class += "MID" }
  else { $class += "LATE" }

  $label = $class -join " | "

  # ---- OUTPUT ----
  Write-Host "  [STYLE] $label" -ForegroundColor Magenta
  Write-Host "  [PnL] `$$([math]::Round($pnl,0)) | ROI: $roi% | PF: $pf | WR: $wr%"
  Write-Host ""
  Write-Host "  ENTRY: avg buy at $avgBuyAth% of ATH | avg launch gap: $(if($avgLaunchGap-ne$null){"${avgLaunchGap}m"}else{'N/A'})"
  Write-Host "  EXIT:  avg sell at $avgAthPct% of ATH | ATH exits: $athExits/$totalTokens ($athExitRate%)"
  Write-Host "  HOLD:  avg ${avgHold}m | median ${medHold}m"
  Write-Host "  DCA:   $dcaRate% tokens"

  # Best/worst tokens
  $valid = $tokenResults | Where { $_.AthPrice -and $_.AthPrice -gt 0 -and $_.SellVsAth -gt 0 }
  $best3 = $valid | Sort PnL -Desc | Select -First 3
  $worst3 = $valid | Sort PnL | Select -First 3

  if ($best3) {
    Write-Host "  BEST ENTRIES:"
    foreach($t in $best3) {
      $tag = if ($t.IsDCA) { "DCA" } else { "1x" }
      Write-Host "    +$($t.PnL)  $($t.Token) | ${tag} | buy at $($t.BuyVsAth)% of ATH | sell $($t.SellVsAth)% of ATH | hold ${t.HoldMin}m | launch gap: $(if($t.LaunchGap-ne$null){"${t.LaunchGap}m"}else{'?'})" -ForegroundColor Green
    }
  }
  if ($worst3) {
    Write-Host "  WORST ENTRIES:"
    foreach($t in $worst3) {
      $tag = if ($t.IsDCA) { "DCA" } else { "1x" }
      Write-Host "    $($t.PnL)  $($t.Token) | ${tag} | buy at $($t.BuyVsAth)% of ATH | sell $($t.SellVsAth)% of ATH | hold ${t.HoldMin}m | launch gap: $(if($t.LaunchGap-ne$null){"${t.LaunchGap}m"}else{'?'})" -ForegroundColor Red
    }
  }
}

Write-Host "`n"