param(
  [string]$ApiKey = "gmgn_solbscbaseethmonadtron",
  [int]$Pages = 2,
  [int]$Limit = 50
)

function usd { param($v) if ($v -and $v -ne "" -and $v -ne $null) { [double]$v } else { 0 } }

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"
$reportDir = Join-Path $PSScriptRoot "out\reports"
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
New-Item -ItemType Directory -Force -Path $reportDir | Out-Null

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

Write-Host "==============================================" -ForegroundColor Cyan
Write-Host "  DAILY REPORT - $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') WIB" -ForegroundColor Cyan
Write-Host "==============================================" -ForegroundColor Cyan

# Phase 1: Fetch & archive
foreach($w in $wallets) {
  Write-Host "  [$($w[1])] fetching..." -NoNewline -ForegroundColor Yellow
  $allTxs = @(); $cursor = $null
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
  Write-Host " +$($allTxs.Count) (total $($merged.Count))" -ForegroundColor Green
}

# Phase 2: Analyze all
$results = @()
$dateLabel = Get-Date -Format "yyyy-MM-dd"

foreach($w in $wallets) {
  $n = $w[1]
  $file = Join-Path $baseDir "$n-archive.json"
  $txs = @(); try { $txs = (Get-Content $file -Raw) | ConvertFrom-Json } catch {}
  if (-not $txs -or -not ($txs -is [array]) -or $txs.Count -eq 0) { continue }

  $total = $txs.Count
  $buys = $txs | Where { $_.event_type -eq "buy" }; $sells = $txs | Where { $_.event_type -eq "sell" }
  $b = $buys.Count; $s = $sells.Count
  $groups = @{}
  foreach($t in $txs) { if (-not $groups.ContainsKey($t.token.address)) { $groups[$t.token.address] = @() }; $groups[$t.token.address] += $t }

  $grossProfit = 0; $grossLoss = 0; $profitTxs = 0; $lossTxs = 0
  $totalBuyUsd = 0; $totalSellUsd = 0; $buyCount = 0; $sellCount = 0
  $closed = 0; $wins = 0; $losses = 0; $holdMins = @()

  foreach($addr in $groups.Keys) {
    $entries = $groups[$addr] | Sort @{E={[long]$_.timestamp}}
    $gBuys = $entries | Where { $_.event_type -eq "buy" }; $gSells = $entries | Where { $_.event_type -eq "sell" }
    $pAmt = 0; $pCost = 0
    foreach($t in $entries) {
      $amt = usd $t.token_amount
      $val = usd $t.cost_usd
      if ($t.event_type -eq "buy") { $pAmt += $amt; $pCost += $val; $totalBuyUsd += $val; $buyCount++ }
      else {
        $sAmt = [Math]::Min($amt, [Math]::Max($pAmt, 0))
        if ($pAmt -gt 0 -and $sAmt -gt 0) {
          $avg = $pCost / $pAmt
          $pnl = $val - ($avg * $sAmt)
          if ($pnl -gt 0) { $grossProfit += $pnl; $profitTxs++ } else { $grossLoss += [Math]::Abs($pnl); $lossTxs++ }
          $pAmt -= $sAmt; $pCost -= $avg * $sAmt
        }
        $totalSellUsd += $val; $sellCount++
      }
    }
    if ($gBuys.Count -gt 0 -and $gSells.Count -gt 0) {
      $closed++
      $holdSec = [long]$gSells[-1].timestamp - [long]$gBuys[0].timestamp
      if ($holdSec -gt 0) { $holdMins += $holdSec / 60 }
      $avgB = [double](($gBuys | Measure -Ave price_usd).Average -or 0)
      $avgS = [double](($gSells | Measure -Ave price_usd).Average -or 0)
      if ($avgS -gt $avgB) { $wins++ } else { $losses++ }
    }
  }

  $realizedPnl = $grossProfit - $grossLoss
  $roiPct = if ($totalBuyUsd -gt 0) { [math]::Round($realizedPnl/$totalBuyUsd*100, 2) } else { 0 }
  $profitFactor = if ($grossLoss -gt 0) { [math]::Round($grossProfit/$grossLoss, 4) } elseif ($grossProfit -gt 0) { 99 } else { 0 }
  $txWr = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($profitTxs/($profitTxs+$lossTxs)*100, 1) } else { 0 }
  $avgHold = if ($holdMins.Count -gt 0) { [math]::Round(($holdMins | Measure -Ave).Average, 1) } else { 0 }
  $evPerTrade = if ($profitTxs+$lossTxs -gt 0) { [math]::Round($realizedPnl/($profitTxs+$lossTxs), 2) } else { 0 }
  $ratio = if ($s -gt 0) { [math]::Round($b/$s, 2) } else { 99 }

  $results += [PSCustomObject]@{
    Wallet = $n
    Tx = $total
    BuyTx = $b; SellTx = $s
    BuyVol = [math]::Round($totalBuyUsd,0)
    SellVol = [math]::Round($totalSellUsd,0)
    PnL = [math]::Round($realizedPnl,2)
    ROI = $roiPct
    ProfitFactor = if ($profitFactor -is [double]) { $profitFactor } else { 99 }
    ProfitTx = $profitTxs
    LossTx = $lossTxs
    TradeWR = $txWr
    EVperTrade = $evPerTrade
    AvgHoldMin = $avgHold
    Ratio = if ($ratio -is [double]) { $ratio } else { 99 }
    Score = 0
  }
}

# Score: weighted ranking
$maxPnL = ($results | Measure PnL -Max).Maximum
$maxROI = ($results | Measure ROI -Max).Maximum
$maxPF = ($results | Where ProfitFactor -ne 99 | Measure ProfitFactor -Max).Maximum
$maxWR = ($results | Measure TradeWR -Max).Maximum
$maxEV = ($results | Measure EVperTrade -Max).Maximum

foreach($r in $results) {
  $pPnl = if ($maxPnL -ne 0) { [Math]::Max(0, $r.PnL / $maxPnL) } else { 0 }
  $pROI = if ($maxROI -ne 0) { [Math]::Max(0, $r.ROI / $maxROI) } else { 0 }
  $pPF = if ($maxPF -ne 0 -and $r.ProfitFactor -ne 99) { [Math]::Min(1, $r.ProfitFactor / $maxPF) } else { 0 }
  $pWR = if ($maxWR -ne 0) { $r.TradeWR / $maxWR } else { 0 }
  $pEV = if ($maxEV -ne 0) { [Math]::Max(0, $r.EVperTrade / $maxEV) } else { 0 }
  $r.Score = [math]::Round(($pPnl*0.35 + $pROI*0.25 + $pPF*0.15 + $pWR*0.15 + $pEV*0.10) * 100, 1)
}

$sorted = $results | Sort Score -Desc

# Build report as single string (avoid += on arrays)
$report = @()
$report += "# Daily Profitability Report - $dateLabel"
$report += "> Generated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') WIB (UTC+7)"
$report += ""
$report += "## Ranking (Composite Score)"
$report += ""
$report += "| # | Wallet | PnL | ROI | PF | Trade WR | EV/Trade | Score |"
$report += "|---|--------|-----|-----|----|---------|----------|-------|"
$idx = 1
foreach($r in $sorted) {
  $pfS = if ($r.ProfitFactor -eq 99) { "INF" } else { $r.ProfitFactor }
  $pnlPrefix = if ($r.PnL -ge 0) { "+" } else { "" }
  $report += "| $idx | $($r.Wallet) | $pnlPrefix`$$($r.PnL) | $($r.ROI)% | $pfS | $($r.TradeWR)% | `$$($r.EVperTrade) | $($r.Score) |"
  $idx++
}
$report += ""
$report += "## Detail per Wallet"
$report += ""
foreach($r in $sorted) {
  $pfS = if ($r.ProfitFactor -eq 99) { "INF" } else { $r.ProfitFactor }
  $pnlPrefix = if ($r.PnL -ge 0) { "+" } else { "" }
  $report += "### $($r.Wallet)"
  $report += "- Tx: $($r.Tx) (B:$($r.BuyTx) / S:$($r.SellTx)) | Ratio: $($r.Ratio)"
  $report += "- Volume: Buy=`$$($r.BuyVol) / Sell=`$$($r.SellVol)"
  $report += "- PnL: **$pnlPrefix`$$($r.PnL)** | ROI: **$($r.ROI)%** | PF: **$pfS**"
  $report += "- Trade WR: $($r.TradeWR)% ($($r.ProfitTx)W / $($r.LossTx)L) | EV: `$$($r.EVperTrade)/tx"
  $report += "- Avg Hold: $($r.AvgHoldMin)min | Score: $($r.Score)"
  $report += ""
}
$report += "---"
$report += "_Auto-generated by wallet-alpha-terminal daily-report.ps1_"

$reportFile = Join-Path $reportDir "report-$dateLabel.md"
$report -join "`n" | Set-Content $reportFile -Encoding UTF8

$csvFile = Join-Path $reportDir "report-$dateLabel.csv"
$sorted | Export-Csv -Path $csvFile -NoTypeInformation

Write-Host "`n========== DAILY REPORT $dateLabel ==========" -ForegroundColor Cyan
Write-Host ""
$header = "{0,-15} {1,12} {2,9} {3,8} {4,8} {5,10} {6,8}" -f "Wallet","PnL","ROI","PF","WR","EV/Tx","Score"
Write-Host $header
Write-Host ("-" * 75)
foreach($r in $sorted) {
  $pfS = if ($r.ProfitFactor -eq 99) { "INF" } else { $r.ProfitFactor }
  $c = if ($r.PnL -ge 0) { "Green" } else { "Red" }
  $pnlPrefix = if ($r.PnL -ge 0) { "+" } else { "" }
  $line = "{0,-15} {1,12} {2,8}% {3,8} {4,7}% {5,10} {6,8}" -f $r.Wallet,"$pnlPrefix`$$($r.PnL)",$r.ROI,$pfS,$r.TradeWR,"`$$($r.EVperTrade)",$r.Score
  Write-Host $line -ForegroundColor $c
}
Write-Host ""
Write-Host "Report saved: $reportFile" -ForegroundColor DarkGray
Write-Host "CSV saved   : $csvFile" -ForegroundColor DarkGray
Write-Host "==============================================" -ForegroundColor Cyan