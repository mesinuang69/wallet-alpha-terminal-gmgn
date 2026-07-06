param([string]$ApiKey = "gmgn_solbscbaseethmonadtron")

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"

$wallets = @("mesin1","mesin2","ecek","tester","swing3","pump","copy2","copy1","aneh","scalp3","cabang","nansen1","grid1","longplay2","6667","bundler","gain","scalp2","bundler3","bundler4")

Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host "  TRADING STYLE ANALYSIS (First Buy + Sell vs ATH)" -ForegroundColor Cyan
Write-Host "  $(Get-Date -Format 'yyyy-MM-dd HH:mm') WIB" -ForegroundColor Cyan
Write-Host "========================================================================" -ForegroundColor Cyan
Write-Host ""

foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "  ${n}: no data`n"; continue }

  # Group by token
  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }

  $tokenAnalyses = @()
  $totalBuyUsd = 0; $totalSellUsd = 0
  $grossProfit = 0; $grossLoss = 0; $profitTxs = 0; $lossTxs = 0

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    $gSells = $entries | Where { $_.event_type -eq "sell" }
    if ($gBuys.Count -eq 0 -or $gSells.Count -eq 0) { continue }

    $pAmt = 0; $pCost = 0; $buyPrices = @(); $holdMins = @()
    $totalTokenBuy = 0; $totalTokenSell = 0
    $sellPrices = @(); $tokenSellPnl = @()

    foreach($t in $entries) {
      $amt = usd $t.token_amount
      $val = usd $t.cost_usd; $px = usd $t.price_usd
      if ($t.event_type -eq "buy") { 
        $pAmt += $amt; $pCost += $val; $totalTokenBuy += $val
        $buyPrices += [PSCustomObject]@{Price=$px; Amount=$amt; Ts=[long]$t.timestamp}
      } else {
        $sAmt = [Math]::Min($amt, [Math]::Max($pAmt, 0))
        if ($pAmt -gt 0 -and $sAmt -gt 0) {
          $avg = $pCost / $pAmt; $pnl = $val - ($avg * $sAmt)
          if ($pnl -gt 0) { $grossProfit += $pnl; $profitTxs++ } else { $grossLoss += [Math]::Abs($pnl); $lossTxs++ }
          $sellPrices += [PSCustomObject]@{Price=$px; Amount=$sAmt; PnL=$pnl; Ts=[long]$t.timestamp}
          $tokenSellPnl += $pnl
          $pAmt -= $sAmt; $pCost -= $avg * $sAmt
        }
        $totalTokenSell += $val
      }
    }

    $totalBuyUsd += $totalTokenBuy; $totalSellUsd += $totalTokenSell

    if ($gBuys.Count -gt 0 -and $gSells.Count -gt 0) {
      $firstBuy = $gBuys[0]
      $lastSell = $gSells[-1]
      
      # First buy price
      $firstBuyPrice = usd $firstBuy.price_usd
      
      # Average buy price (WAC)
      $wacBuyPrice = if ($gBuys.Count -gt 0 -and ($gBuys | % { usd $_.token_amount } | Measure -Sum).Sum -gt 0) { 
        ($gBuys | % { (usd $_.cost_usd) } | Measure -Sum).Sum / ($gBuys | % { usd $_.token_amount } | Measure -Sum).Sum
      } else { 0 }
      
      # Average sell price
      $wacSellPrice = if ($gSells.Count -gt 0 -and ($gSells | % { usd $_.token_amount } | Measure -Sum).Sum -gt 0) {
        ($gSells | % { usd $_.cost_usd } | Measure -Sum).Sum / ($gSells | % { usd $_.token_amount } | Measure -Sum).Sum
      } else { 0 }
      
      # Find the highest sell price (ATH achieved by this wallet's sells)
      $athSellPrice = ($gSells | % { usd $_.price_usd } | Measure -Max).Maximum
      
      # How close to ATH did they sell?
      $sellToAthRatio = if ($athSellPrice -gt 0 -and $wacSellPrice -gt 0) { 
        [math]::Round($wacSellPrice / $athSellPrice * 100, 1) 
      } else { 0 }

      # Hold time: first buy to last sell
      $holdMin = ([long]$lastSell.timestamp - [long]$firstBuy.timestamp) / 60
      if ($holdMin -le 0) { $holdMin = 1 }

      # Buy count
      $buyCount = $gBuys.Count
      
      # Total token PnL
      $tokenPnl = ($tokenSellPnl | Measure -Sum).Sum

      # Classification
      # DCA: multiple buys (>=2) on same token
      $isDCA = $buyCount -ge 2
      
      # ATH sell: if average sell price is >= 90% of highest sell price
      $athSell = $sellToAthRatio -ge 90
      
      # Partial ATH: 70-90%
      $partialAth = $sellToAthRatio -ge 70 -and $sellToAthRatio -lt 90

      $tokenAnalyses += [PSCustomObject]@{
        Token = if ($firstBuy.token.symbol) { $firstBuy.token.symbol } else { $firstBuy.token.address.Substring(0,8) }
        BuyCount = $buyCount
        FirstBuyPrice = [math]::Round($firstBuyPrice, 8)
        WACBuyPrice = [math]::Round($wacBuyPrice, 8)
        WACSellPrice = [math]::Round($wacSellPrice, 8)
        ATHSellPrice = [math]::Round($athSellPrice, 8)
        SellToAthPct = $sellToAthRatio
        HoldMin = [math]::Round($holdMin, 1)
        PnL = [math]::Round($tokenPnl, 2)
        IsDCA = $isDCA
        ATHSell = $athSell
        PartialATH = $partialAth
      }
    }
  }

  if ($tokenAnalyses.Count -eq 0) { Write-Host "  ${n}: no closed positions`n"; continue }

  # Calculate aggregate metrics
  $totalTokens = $tokenAnalyses.Count
  $dcaTokens = ($tokenAnalyses | Where IsDCA).Count
  $athSellTokens = ($tokenAnalyses | Where ATHSell).Count
  $partialAthTokens = ($tokenAnalyses | Where PartialATH).Count
  $belowAthTokens = $totalTokens - $athSellTokens - $partialAthTokens

  $avgBuyCount = [math]::Round(($tokenAnalyses | % BuyCount | Measure -Ave).Average, 1)
  $avgHold = [math]::Round(($tokenAnalyses | % HoldMin | Measure -Ave).Average, 1)
  $medHold = [math]::Round(($tokenAnalyses | % HoldMin | Sort)[[math]::Floor($totalTokens/2)], 1)
  
  $avgAthPct = [math]::Round(($tokenAnalyses | % SellToAthPct | Measure -Ave).Average, 1)
  $dcaRate = [math]::Round($dcaTokens/$totalTokens*100, 1)
  $athRate = [math]::Round($athSellTokens/$totalTokens*100, 1)

  $pnl = $grossProfit - $grossLoss
  $roi = if ($totalBuyUsd -gt 0) { [math]::Round($pnl/$totalBuyUsd*100, 2) } else { 0 }
  $wr = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($profitTxs/($profitTxs+$lossTxs)*100, 1) } else { 0 }
  $pf = if ($grossLoss -gt 0) { [math]::Round($grossProfit/$grossLoss, 4) } elseif ($grossProfit -gt 0) { 99 } else { 0 }

  # CLASSIFICATION
  $class = @()
  
  # By hold time
  if ($avgHold -le 30) { $class += "SCALP" }
  elseif ($avgHold -le 360) { $class += "SWING" }
  else { $class += "LONG" }
  
  # By DCA
  if ($dcaRate -ge 60) { $class += "DCA" } else { $class += "SINGLE-SHOT" }
  
  # By ATH exit
  if ($athRate -ge 60) { $class += "ATH-EXIT" }
  elseif ($athRate + ($partialAthTokens/$totalTokens*100) -ge 60) { $class += "NEAR-ATH" }
  else { $class += "LOW-EXIT" }
  
  # WR-based
  if ($wr -ge 60) { $class += "HIGH-WIN" }
  elseif ($wr -ge 40) { $class += "MED-WIN" }
  else { $class += "LOW-WIN" }

  $label = ($class[0..2]) -join " | "

  # Best/worst examples
  $best = $tokenAnalyses | Sort PnL -Desc | Select -First 3
  $worst = $tokenAnalyses | Sort PnL | Select -First 3

  # ---- OUTPUT ----
  Write-Host ("-" * 75)
  Write-Host "  $n" -ForegroundColor Yellow
  Write-Host ("-" * 75)
  Write-Host "  CLASSIFICATION : $label" -ForegroundColor Magenta
  Write-Host "  PnL: `$$([math]::Round($pnl,0)) | ROI: $roi% | PF: $pf | WR: $wr%" -ForegroundColor $(if($pnl -ge 0){"Green"}else{"Red"})
  Write-Host ""
  Write-Host "  -- ENTRY STRATEGY (First Buy Analysis) --"
  Write-Host "  Avg buys per token: $avgBuyCount (DCA rate: $dcaRate%)"
  Write-Host "  Avg hold time: ${avgHold}m (median: ${medHold}m)"
  Write-Host ""
  Write-Host "  -- EXIT STRATEGY (Sell vs ATH) --"
  Write-Host "  Avg sell-to-ATH: $avgAthPct%"
  Write-Host "  ATH exits: $athSellTokens tokens ($athRate%)" -ForegroundColor Green
  Write-Host "  Near-ATH exits: $partialAthTokens tokens" -ForegroundColor Yellow
  Write-Host "  Below ATH: $belowAthTokens tokens"
  Write-Host ""
  Write-Host "  -- TOP WINNERS (by $PnL) --"
  foreach($t in $best) {
    $dcaTag = if ($t.IsDCA) { "DCA" } else { "1x" }
    $athTag = if ($t.ATHSell) { "ATH" } elseif ($t.PartialATH) { "~ATH" } else { "LOW" }
    Write-Host "    +$($t.PnL)  $($t.Token) | buy ${dcaTag} | hold ${t.HoldMin}m | sell ${t.SellToAthPct}% of ATH [${athTag}]" -ForegroundColor Green
  }
  Write-Host "  -- TOP LOSERS --"
  foreach($t in $worst) {
    $dcaTag = if ($t.IsDCA) { "DCA" } else { "1x" }
    $athTag = if ($t.ATHSell) { "ATH" } elseif ($t.PartialATH) { "~ATH" } else { "LOW" }
    Write-Host "    $($t.PnL)  $($t.Token) | buy ${dcaTag} | hold ${t.HoldMin}m | sell ${t.SellToAthPct}% of ATH [${athTag}]" -ForegroundColor Red
  }
  Write-Host ""
}
