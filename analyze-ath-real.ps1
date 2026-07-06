param([string]$ApiKey = "gmgn_solbscbaseethmonadtron", [string]$Chain = "sol")

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"
$cacheFile = Join-Path $PSScriptRoot "out\ath-cache.json"

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }
function _r { param($v, $d=2) if ($null -eq $v -or $v -eq "") { 0 } else { [math]::Round([double]$v, $d) } }

# Load cache
$cache = @{}; if (Test-Path $cacheFile) { try { $cache = (Get-Content $cacheFile -Raw) | ConvertFrom-Json -AsHashtable } catch {} }
Write-Host ("Cache: {0} tokens loaded" -f $cache.Count)

# Wallets with <= 30 unique tokens
$smallWallets = @("copy2","copy1","aneh","scalp3","cabang","nansen1","6667","gain","bundler3","bundler4")

# Collect all unique addresses
$allAddrs = @{}; $walletTokens = @{}
foreach($n in $smallWallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array])) { continue }
  $seen = @{}
  foreach($t in $txs) {
    $a = $t.token.address
    if (-not $seen.ContainsKey($a)) { $seen[$a] = $true; $allAddrs[$a] = $true }
  }
  $walletTokens[$n] = @($seen.Keys)
}

# Fetch missing ath_price
$missing = @($allAddrs.Keys | Where { -not $cache.ContainsKey($_) })
Write-Host ("Fetching ath_price for {0} tokens (chain: {1})..." -f $missing.Count, $Chain)

$i = 0; $errors = 0
foreach($addr in $missing) {
  $i++
  Write-Progress -Activity "Fetching token info" -Status ("{0}/{1}: {2}" -f $i,$missing.Count,$addr.Substring(0,8)) -PercentComplete ($i/$missing.Count*100)
  try {
    $json = gmgn-cli token info --address $addr --chain $Chain 2>&1 | Out-String
    $obj = $json | ConvertFrom-Json -ErrorAction Stop
    $ap = usd $obj.ath_price
    $cp = usd $obj.price.price
    $cache[$addr] = @{ ath_price = $ap; current_price = $cp; symbol = if ($obj.symbol) { $obj.symbol } else { "" } }
    Write-Host ("  [{0}/{1}] {2} -> ath=${3} sym={4}" -f $i,$missing.Count,$addr.Substring(0,12),$ap,$cache[$addr].symbol)
  } catch {
    $errors++
    $cache[$addr] = @{ ath_price = 0; current_price = 0; symbol = "" }
    Write-Host ("  [{0}/{1}] {2} -> ERROR: {3}" -f $i,$missing.Count,$addr.Substring(0,12),$_.Exception.Message.Substring(0,[Math]::Min(60, $_.Exception.Message.Length)))
  }
  Start-Sleep -Milliseconds 200
}

Write-Progress -Activity "Fetching token info" -Completed
Write-Host ("Done. Fetched {0}, errors {1}. Total cache: {2}" -f $missing.Count,$errors,$cache.Count)

# Save cache
$cache | ConvertTo-Json -Depth 3 | Set-Content $cacheFile
Write-Host ("Cache saved to {0}" -f $cacheFile)

# ---- ANALYSIS WITH REAL ATH_PRICE ----
Write-Host ("`n" + "=" * 70) -ForegroundColor Cyan
Write-Host "  ATH ANALYSIS WITH REAL ath_price (gmgn-cli)" -ForegroundColor Cyan
Write-Host ("  {0} WIB" -f (Get-Date -Format 'yyyy-MM-dd HH:mm')) -ForegroundColor Cyan
Write-Host ("=" * 70)

foreach($n in $smallWallets) {
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { Write-Host ("`n  {0}: no data" -f $n); continue }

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

    $holdMin = 0
    if ($sCount -gt 0) {
      $holdMin = ([long]$gSells[-1].timestamp - [long]$gBuys[0].timestamp) / 60
      if ($holdMin -gt 0) { $holdMins += $holdMin }
    }

    $firstBuyPrice = usd $gBuys[0].price_usd
    $totalSellAmt = ($gSells | % { usd $_.token_amount } | Measure -Sum).Sum
    $totalSellVal = ($gSells | % { usd $_.cost_usd } | Measure -Sum).Sum
    $wacSellPrice = if ($totalSellAmt -gt 0) { $totalSellVal / $totalSellAmt } else { 0 }

    # Use REAL ath_price from cache
    $athUsd = if ($cache.ContainsKey($addr)) { $cache[$addr].ath_price } else { $null }

    $sellVsAth = if (usd $athUsd -gt 0 -and $wacSellPrice -gt 0) { _r ($wacSellPrice/(usd $athUsd)*100) 1 } else { $null }
    $buyVsAth = if (usd $athUsd -gt 0 -and $firstBuyPrice -gt 0) { _r ($firstBuyPrice/(usd $athUsd)*100) 1 } else { $null }

    if ($sellVsAth -ne $null) {
      if ($sellVsAth -ge 90) { $athExits++ }
      elseif ($sellVsAth -ge 60) { $nearAthExits++ }
      else { $lowExits++ }
    }

    $sym = if ($entries[0].token.symbol) { $entries[0].token.symbol } else { $addr.Substring(0,8) }
    $tokenResults += [PSCustomObject]@{
      Token = $sym; Address = $addr.Substring(0,12)
      Buys = $bCount; IsDCA = ($bCount -ge 2)
      BuyPrice = _r $firstBuyPrice 8; SellPrice = _r $wacSellPrice 8
      AthUsd = _r (usd $athUsd) 8; CurrentPrice = _r (usd $cache[$addr].current_price) 8
      BuyVsAth = $buyVsAth; SellVsAth = $sellVsAth
      PnL = _r $tokenPnl 2; HoldMin = _r $holdMin 1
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

  # Classification
  $class = @()
  if ($avgHold -le 15) { $class += "ULTRA-SCALP" }
  elseif ($avgHold -le 60) { $class += "SCALP" }
  elseif ($avgHold -le 360) { $class += "SWING" }
  else { $class += "LONG" }
  if ($dcaRate -ge 60) { $class += "DCA" } else { $class += "SINGLE-SHOT" }
  if ($athExitRate -ge 50) { $class += "ATH-EXIT" }
  elseif (($athExits+$nearAthExits)/[Math]::Max($withAth.Count,1)*100 -ge 50) { $class += "NEAR-ATH" }
  else { $class += "LOW-EXIT" }

  Write-Host ("`n" + "-" * 70)
  Write-Host ("  {0}" -f $n) -ForegroundColor Yellow
  Write-Host ("-" * 70)
  Write-Host ("  [STYLE] {0}" -f ($class -join ' | ')) -ForegroundColor Magenta
  Write-Host ("  [PnL] `${0} | ROI: {1}% | PF: {2} | WR: {3}%" -f (_r $pnl 0),$roi,$pf,$wr)
  Write-Host ""
  $entryStr = if ($avgBuyAth -ne $null) { "$avgBuyAth%" } else { "?" }
  $exitStr = if ($avgSellAth -ne $null) { "$avgSellAth%" } else { "?" }
  $withCount = if ($withAth) { $withAth.Count } else { 0 }
  Write-Host ("  ENTRY: avg buy at {0} of ATH" -f $entryStr)
  Write-Host ("  EXIT:  avg sell at {0} of ATH | ATH exits: {1}/{2} ({3}%)" -f $exitStr,$athExits,$withCount,$athExitRate)
  Write-Host ("  HOLD:  avg {0}m | median {1}m | DCA: {2}%" -f $avgHold,$medHold,$dcaRate)
  Write-Host ("  VOL: `${0} ({1} closed tokens)" -f (_r ($totalBuyUsd+$totalSellUsd) 0),$tokenResults.Count)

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
      Write-Host ("    +{0}  {1} | {2} | buy {3}ATH | sell {4}ATH | hold {5}m" -f $t.PnL,$t.Token,$tag,$bv,$sv,$t.HoldMin) -ForegroundColor Green
    }
  }
  if ($worst3) {
    Write-Host "  WORST TRADES:"
    foreach($t in $worst3) {
      $tag = if ($t.IsDCA) { "DCA" } else { "1x" }
      $bv = if ($t.BuyVsAth) { "$($t.BuyVsAth)%" } else { "?" }
      $sv = if ($t.SellVsAth) { "$($t.SellVsAth)%" } else { "?" }
      Write-Host ("    {0}  {1} | {2} | buy {3}ATH | sell {4}ATH | hold {5}m" -f $t.PnL,$t.Token,$tag,$bv,$sv,$t.HoldMin) -ForegroundColor Red
    }
  }
}

Write-Host "`n"
