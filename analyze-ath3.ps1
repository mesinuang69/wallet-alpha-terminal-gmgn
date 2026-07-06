param([string]$ApiKey = "gmgn_solbscbaseethmonadtron")

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }
function _r { param($v, $d=2) if ($null -eq $v -or $v -eq "") { 0 } else { [math]::Round([double]$v, $d) } }

$wallets = @("mesin1","mesin2","ecek","tester","swing3","pump","copy2","copy1","aneh","scalp3","cabang","nansen1","grid1","longplay2","6667","bundler","gain","scalp2","bundler3","bundler4")

Write-Host "================================================================" -ForegroundColor Cyan
Write-Host "  TRADING STYLE: FIRST BUY + EXIT VS ATH" -ForegroundColor Cyan
Write-Host "  $(Get-Date -Format 'yyyy-MM-dd HH:mm') WIB" -ForegroundColor Cyan
Write-Host "================================================================" -ForegroundColor Cyan

# Build global ATH map from archive data only (no API calls)
Write-Host "`nBuilding global ATH map..." -NoNewline -ForegroundColor DarkGray
$globalAth = @{}
foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array])) { continue }
  foreach($t in $txs) {
    $addr = $t.token.address; $px = usd $t.price_usd
    if ($px -le 0) { continue }
    if (-not $globalAth.ContainsKey($addr)) { $globalAth[$addr] = $px }
    elseif ($px -gt $globalAth[$addr]) { $globalAth[$addr] = $px }
  }
}
Write-Host " $($globalAth.Count) tokens" -ForegroundColor Green

foreach($n in $wallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host "`n  ${n}: no data"; continue }

  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }

  $grossProfit=0; $grossLoss=0; $profitTxs=0; $lossTxs=0; $totalBuyUsd=0; $totalSellUsd=0
  $tokenResults = @()
  $dcaCount=0; $singleCount=0; $athExits=0; $nearAthExits=0; $lowExits=0
  $holdMins=@(); $totalTokens=0

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }
    $gSells = $entries | Where { $_.event_type -eq "sell" }
    $bCount = $gBuys.Count; $sCount = $gSells.Count
    if ($bCount -eq 0) { continue }
    $totalTokens++
    if ($bCount -ge 2) { $dcaCount++ } else { $singleCount++ }

    $pAmt=0; $pCost=0; $tokenPnl=0
    foreach($t in $entries) {
      $amt=usd $t.token_amount; $val=usd $t.cost_usd
      if ($t.event_type -eq "buy") { $pAmt+=$amt; $pCost+=$val; $totalBuyUsd+=$val }
      else {
        $sAmt = [Math]::Min($amt, [Math]::Max($pAmt,0))
        if ($pAmt -gt 0 -and $sAmt -gt 0) {
          $avg = $pCost/$pAmt; $pnl = $val-($avg*$sAmt)
          if ($pnl -gt 0) { $grossProfit+=$pnl; $profitTxs++ } else { $grossLoss+=[Math]::Abs($pnl); $lossTxs++ }
          $pAmt-=$sAmt; $pCost-=$avg*$sAmt; $tokenPnl+=$pnl
        }
        $totalSellUsd+=$val
      }
    }

    # Hold time
    $holdMin = 0
    if ($sCount -gt 0) {
      $holdMin = ([long]$gSells[-1].timestamp - [long]$gBuys[0].timestamp) / 60
      if ($holdMin -gt 0) { $holdMins += $holdMin }
    }

    # First buy price
    $firstBuyPrice = usd $gBuys[0].price_usd

    # WAC sell price
    $totalSellAmt = ($gSells | % { usd $_.token_amount } | Measure -Sum).Sum
    $totalSellVal = ($gSells | % { usd $_.cost_usd } | Measure -Sum).Sum
    $wacSellPrice = if ($totalSellAmt -gt 0) { $totalSellVal / $totalSellAmt } else { 0 }

    # Compare against global ATH
$athUsd = if ($globalAth.ContainsKey($addr)) { $globalAth[$addr] } else { $null }
$sellVsAth = if (usd $athUsd -gt 0 -and $wacSellPrice -gt 0) { _r ($wacSellPrice/(usd $athUsd)*100) 1 } else { $null }
$buyVsAth = if (usd $athUsd -gt 0 -and $firstBuyPrice -gt 0) { _r ($firstBuyPrice/(usd $athUsd)*100) 1 } else { $null }

    if ($sellVsAth -ne $null) {
      if ($sellVsAth -ge 90) { $athExits++ }
      elseif ($sellVsAth -ge 60) { $nearAthExits++ }
      else { $lowExits++ }
    }

    $sym = if ($entries[0].token.symbol) { $entries[0].token.symbol } else { $addr.Substring(0,8) }
    $tokenResults += [PSCustomObject]@{
      Token = $sym
      Buys = $bCount; IsDCA = ($bCount -ge 2)
      BuyPrice = _r $firstBuyPrice 8
      SellPrice = _r $wacSellPrice 8
      AthUsd = _r (usd $athUsd) 8
      BuyVsAth = $buyVsAth; SellVsAth = $sellVsAth
      PnL = _r $tokenPnl 2
      HoldMin = _r $holdMin 1
      HasSells = ($sCount -gt 0)
    }
  }

  $pnl = $grossProfit - $grossLoss
  $roi = if ($totalBuyUsd -gt 0) { _r ($pnl/$totalBuyUsd*100) 2 } else { 0 }
  $pf = if ($grossLoss -gt 0) { _r ($grossProfit/$grossLoss) 4 } elseif ($grossProfit -gt 0) { 99 } else { 0 }
  $tt = $profitTxs+$lossTxs
  $wr = if ($tt -gt 0) { _r ($profitTxs/$tt*100) 1 } else { 0 }
  $dcaRate = if ($dcaCount+$singleCount -gt 0) { _r ($dcaCount/($dcaCount+$singleCount)*100) 1 } else { 0 }
  $avgHold = if ($holdMins.Count -gt 0) { _r (($holdMins|Measure-Object -Average).Average) 1 } else { 0 }
  $medHold = if ($holdMins.Count -gt 0) { $s=$holdMins|Sort; _r $s[[math]::Floor($s.Count/2)] 1 } else { 0 }

  $withAth = $tokenResults | Where { $_.SellVsAth -ne $null }
  $avgSellAth = if ($withAth.Count -gt 0) { _r (($withAth|% SellVsAth|Measure-Object -Average).Average) 1 } else { $null }
  $avgBuyAth = if ($withAth.Count -gt 0) { _r (($withAth|% BuyVsAth|Measure-Object -Average).Average) 1 } else { $null }
  $athExitRate = if ($withAth.Count -gt 0) { _r ($athExits/$withAth.Count*100) 1 } else { 0 }

  # Classification (NO API calls = no launch gap data)
  $class = @()
  if ($avgHold -le 15) { $class += "ULTRA-SCALP" }
  elseif ($avgHold -le 60) { $class += "SCALP" }
  elseif ($avgHold -le 360) { $class += "SWING" }
  else { $class += "LONG" }
  if ($dcaRate -ge 60) { $class += "DCA" } else { $class += "SINGLE-SHOT" }
  if ($athExitRate -ge 50) { $class += "ATH-EXIT" }
  elseif (($athExits+$nearAthExits)/[Math]::Max($withAth.Count,1)*100 -ge 50) { $class += "NEAR-ATH" }
  else { $class += "LOW-EXIT" }

  # ---- OUTPUT ----
  Write-Host ("`n" + "-" * 70)
  Write-Host "  $n" -ForegroundColor Yellow
  Write-Host ("-" * 70)
  Write-Host "  [STYLE] $($class -join ' | ')" -ForegroundColor Magenta
  Write-Host "  [PnL] `$$(_r $pnl 0) | ROI: $roi% | PF: $pf | WR: $wr%"
  Write-Host ""
  Write-Host "  ENTRY: avg buy at $(if($avgBuyAth-ne$null){"$avgBuyAth%"}else{"?"}) of ATH"
  Write-Host "  EXIT:  avg sell at $(if($avgSellAth-ne$null){"$avgSellAth%"}else{"?"}) of ATH | ATH exits: $athExits/$(if($withAth){$withAth.Count}else{0}) ($athExitRate%)"
  Write-Host "  HOLD:  avg ${avgHold}m | median ${medHold}m | DCA: $dcaRate%"
  Write-Host "  VOL: `$$(_r ($totalBuyUsd+$totalSellUsd) 0) ($($tokenResults.Count) closed tokens)"

  # Best/worst
  $valid = $tokenResults | Where { $_.HasSells -and $_.AthUsd -gt 0 }
  $best3 = $valid | Sort PnL -Desc | Select -First 3
  $worst3 = $valid | Sort PnL | Select -First 3

  if ($best3) {
    Write-Host "  BEST TRADES:"
    foreach($t in $best3) {
      $tag = if ($t.IsDCA) { "DCA" } else { "1x" }
      $bv = if ($t.BuyVsAth) { "$($t.BuyVsAth)%" } else { "?" }
      $sv = if ($t.SellVsAth) { "$($t.SellVsAth)%" } else { "?" }
      Write-Host "    +$($t.PnL)  $($t.Token) | ${tag} | buy ${bv}ATH | sell ${sv}ATH | hold $($t.HoldMin)m" -ForegroundColor Green
    }
  }
  if ($worst3) {
    Write-Host "  WORST TRADES:"
    foreach($t in $worst3) {
      $tag = if ($t.IsDCA) { "DCA" } else { "1x" }
      $bv = if ($t.BuyVsAth) { "$($t.BuyVsAth)%" } else { "?" }
      $sv = if ($t.SellVsAth) { "$($t.SellVsAth)%" } else { "?" }
      Write-Host "    $($t.PnL)  $($t.Token) | ${tag} | buy ${bv}ATH | sell ${sv}ATH | hold $($t.HoldMin)m" -ForegroundColor Red
    }
  }
}

Write-Host "`n"