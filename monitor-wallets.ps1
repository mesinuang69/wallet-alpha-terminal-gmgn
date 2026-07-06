param(
  [string]$ApiKey = "gmgn_solbscbaseethmonadtron",
  [int]$Pages = 5,
  [int]$Limit = 100
)

$env:GMGN_API_KEY = $ApiKey
$baseDir = Join-Path $PSScriptRoot "out\monitor"
New-Item -ItemType Directory -Force -Path $baseDir | Out-Null

$wallets = @(
  @("MRiYA4oN3158fCV8evhuCofrDzbHyYvYnGZUDJvoCsa","mesin1"),
  @("omegoMAe1AMY5MFKQQr3JwXVy8F4eCvmBAfcpo8XAfq","swing3")
)

$timestamp = (Get-Date -Format "yyyyMMdd-HHmmss")

function Get-ActivityPage {
  param($Wallet, $Chain, $Limit, $Cursor)
  $args = @("portfolio","activity","--chain",$Chain,"--wallet",$Wallet,"--limit",$Limit,"--type","buy","--type","sell","--raw")
  if ($Cursor) { $args += "--cursor"; $args += $Cursor }
  return gmgn-cli @args 2>$null
}

function Get-NextCursor {
  param($Json)
  if ($Json.next) { return $Json.next }
  if ($Json.cursor) { return $Json.cursor }
  if ($Json.next_cursor) { return $Json.next_cursor }
  if ($Json.meta -and $Json.meta.cursor) { return $Json.meta.cursor }
  return $null
}

foreach($w in $wallets) {
  Write-Host "`n=== Fetching $($w[1]) ($($w[0].Substring(0,12))...) ===" -ForegroundColor Cyan
  
  $allTxs = @()
  $cursor = $null
  
  for ($page = 0; $page -lt $Pages; $page++) {
    Write-Host "  Page $($page+1)/$Pages..." -NoNewline
    $raw = Get-ActivityPage -Wallet $w[0] -Chain "sol" -Limit $Limit -Cursor $cursor
    if (-not $raw) { Write-Host " no data"; break }
    
    try { $parsed = $raw | ConvertFrom-Json -Depth 10 } catch { Write-Host " parse error"; break }
    
    $activities = $parsed.activities
    if (-not $activities -or $activities.Count -eq 0) { Write-Host " empty"; break }
    
    $allTxs += $activities
    Write-Host " $($activities.Count) txns"
    $cursor = Get-NextCursor $parsed
    if (-not $cursor) { break }
  }
  
  $count = $allTxs.Count
  $earliest = if ($count -gt 0) { $allTxs[-1].timestamp } else { 0 }
  $latest = if ($count -gt 0) { $allTxs[0].timestamp } else { 0 }
  
  # Save raw data
  $file = Join-Path $baseDir "$($w[1])-$timestamp.json"
  $allTxs | ConvertTo-Json -Depth 10 | Set-Content -Path $file
  Write-Host "  Saved $count transactions to $file" -ForegroundColor Green
  
  $earliestStr = if ($earliest) { [DateTimeOffset]::FromUnixTimeSeconds([long]$earliest).DateTime.ToLocalTime().ToString("MM/dd HH:mm") } else { "-" }
  $latestStr = if ($latest) { [DateTimeOffset]::FromUnixTimeSeconds([long]$latest).DateTime.ToLocalTime().ToString("MM/dd HH:mm") } else { "-" }
  Write-Host "  Range: $earliestStr to $latestStr" -ForegroundColor DarkGray
}

Write-Host "`n=== Pattern Analysis ===" -ForegroundColor Cyan

foreach($w in $wallets) {
  $file = Join-Path $baseDir "$($w[1])-$timestamp.json"
  if (-not (Test-Path $file)) { continue }
  
  $txs = Get-Content $file | ConvertFrom-Json
  if (-not $txs -or $txs.Count -eq 0) { continue }
  
  $total = $txs.Count
  $buys = $txs | Where-Object { $_.event_type -eq "buy" }
  $sells = $txs | Where-Object { $_.event_type -eq "sell" }
  $buyCount = $buys.Count
  $sellCount = $sells.Count
  
  $totalBuyUsd = ($buys | Measure-Object -Property buy_cost_usd -Sum).Sum
  $totalSellUsd = ($sells | Measure-Object -Property cost_usd -Sum).Sum
  if (-not $totalBuyUsd) { $totalBuyUsd = 0 }
  if (-not $totalSellUsd) { $totalSellUsd = 0 }
  
  $uniqueTokens = ($txs | ForEach-Object { $_.token.address }) | Select-Object -Unique
  $uniqueCount = $uniqueTokens.Count
  
  # Top tokens by volume
  $tokenVol = @{}
  foreach($tx in $txs) {
    $sym = if ($tx.token.symbol) { $tx.token.symbol } else { $tx.token.address.Substring(0,8) }
    $vol = if ($tx.event_type -eq "buy") { [double]($tx.buy_cost_usd -or 0) } else { [double]($tx.cost_usd -or 0) }
    if (-not $tokenVol.ContainsKey($sym)) { $tokenVol[$sym] = 0 }
    $tokenVol[$sym] += $vol
  }
  $topTokens = $tokenVol.GetEnumerator() | Sort Value -Descending | Select -First 5
  
  # Average hold time analysis
  $tokenTimes = @{}
  foreach($tx in $txs) {
    $addr = $tx.token.address
    if (-not $tokenTimes.ContainsKey($addr)) { $tokenTimes[$addr] = @() }
    $tokenTimes[$addr] += [PSCustomObject]@{
      Time = [long]$tx.timestamp
      Side = $tx.event_type
      Amount = if ($tx.token_amount) { [double]$tx.token_amount } else { 0 }
      Price = if ($tx.price_usd) { [double]$tx.price_usd } else { 0 }
    }
  }
  
  $holdTimes = @()
  foreach($addr in $tokenTimes.Keys) {
    $entries = $tokenTimes[$addr] | Sort Time
    $buyCount = ($entries | Where-Object { $_.Side -eq "buy" }).Count
    $sellCount = ($entries | Where-Object { $_.Side -eq "sell" }).Count
    if ($buyCount -gt 0 -and $sellCount -gt 0) {
      $firstBuy = ($entries | Where-Object { $_.Side -eq "buy" } | Select -First 1).Time
      $lastSell = ($entries | Where-Object { $_.Side -eq "sell" } | Select -Last 1).Time
      if ($lastSell -gt $firstBuy) {
        $holdTimes += ($lastSell - $firstBuy) / 60  # minutes
      }
    }
  }
  
  $avgHold = if ($holdTimes.Count -gt 0) { [math]::Round(($holdTimes | Measure-Object -Average).Average, 0) } else { 0 }
  $medHold = if ($holdTimes.Count -gt 0) { 
    $sorted = $holdTimes | Sort-Object
    $mid = [math]::Floor($sorted.Count / 2)
    if ($sorted.Count % 2 -eq 0) { [math]::Round(($sorted[$mid-1] + $sorted[$mid]) / 2, 0) } else { [math]::Round($sorted[$mid], 0) }
  } else { 0 }
  
  # Win rate from activity patterns
  $wins = 0; $losses = 0
  $buyMap = @{}
  foreach($tx in $txs | Sort timestamp) {
    $addr = $tx.token.address
    if ($tx.event_type -eq "buy") {
      if (-not $buyMap.ContainsKey($addr)) { $buyMap[$addr] = 0 }
      $buyMap[$addr] += if ($tx.token_amount) { [double]$tx.token_amount } else { 0 }
    } elseif ($tx.event_type -eq "sell") {
      if ($buyMap.ContainsKey($addr) -and $buyMap[$addr] -gt 0) {
        $buyPrice = ($entries | Where-Object { $_.Side -eq "buy" -and $_ } | Select -First 1).Price
        $sellPrice = if ($tx.price_usd) { [double]$tx.price_usd } else { 0 }
        if ($sellPrice -gt ($buyPrice -or 0)) { $wins++ } else { $losses++ }
      }
    }
  }
  $txWinRate = if ($wins + $losses -gt 0) { [math]::Round($wins / ($wins + $losses) * 100, 1) } else { "N/A" }
  
  Write-Host "$($w[1])" -ForegroundColor Yellow
  Write-Host "  Total tx: $total (B:$buyCount / S:$sellCount)" 
  Write-Host "  Unique tokens: $uniqueCount"
  Write-Host "  Total Buy: `$$([math]::Round($totalBuyUsd, 0))"
  Write-Host "  Total Sell: `$$([math]::Round($totalSellUsd, 0))"
  Write-Host "  Net Flow: `$$([math]::Round($totalSellUsd - $totalBuyUsd, 0))"
  Write-Host "  Avg Hold Time: $avgHold min (median: $medHold min)"
  Write-Host "  Top tokens by volume:"
  foreach($t in $topTokens) { Write-Host "    $($t.Key): `$$([math]::Round($t.Value, 0))" }
  Write-Host ""
}

Write-Host "Next step: run .\monitor-wallets.ps1 again later to accumulate more data" -ForegroundColor DarkGray