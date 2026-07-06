param(
  [string]$ApiKey = "gmgn_solbscbaseethmonadtron",
  [int]$Hours = 1
)

$env:GMGN_API_KEY = $ApiKey
$now = [DateTimeOffset]::Now.ToUnixTimeSeconds()
$cutoff = $now - ($Hours * 3600)

$wallets = @(
  @("MRiYA4oN3158fCV8evhuCofrDzbHyYvYnGZUDJvoCsa","mesin1"),
  @("2tgUbS9UMoQD6GkDZBiqKYCURnGrSb6ocYwRABrSJUvY","mesin2"),
  @("hnu5iBK8UoHb51UFsH1RYTUAYdrhjHvV5YMTf9T1CYN","tester"),
  @("omegoMAe1AMY5MFKQQr3JwXVy8F4eCvmBAfcpo8XAfq","swing3"),
  @("7iVCXQn4u6tiTEfNVqbWSEsRdEi69E9oYsSMiepuECwi","ecek"),
  @("AfHNjAnXJKkQ4yrBDop77A3UaLZgFmGKhaSDZC4Msrvk","pump")
)

Write-Host "=== WALLET MONITOR (last $Hours hour(s)) ===" -ForegroundColor Cyan
Write-Host "Started: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor DarkGray
Write-Host ""

# Stats snapshot
Write-Host "=== PROFITABILITY SNAPSHOT ===" -ForegroundColor Cyan
$stats = @()
foreach($w in $wallets) {
  $json = gmgn-cli portfolio stats --chain sol --wallet $w[0] --period 30d --raw 2>$null
  if (-not $json) { continue }
  $d = $json | ConvertFrom-Json
  $winPct = [math]::Round([double]$d.pnl_stat.winrate * 100, 1)
  $pnl = [math]::Round([double]$d.realized_profit, 0)
  $tokens = $d.pnl_stat.token_num
  $pf = [math]::Round([double]$d.realized_profit_pnl, 2)
  $stats += [PSCustomObject]@{
    Label = $w[1]
    WinRate = "$winPct%"
    PnL = "$pnl USD"
    PF = $pf
    Tokens = $tokens
    Score = [math]::Round($winPct * 0.20 + [math]::Min($pf, 3) / 3 * 22, 0)
  }
}
$stats | Sort Score -Descending | Format-Table -AutoSize

# Recent activity
Write-Host "`n=== RECENT TRADES ===" -ForegroundColor Cyan
foreach($w in $wallets) {
  $act = gmgn-cli portfolio activity --chain sol --wallet $w[0] --limit 20 --type buy --type sell --raw 2>$null
  if (-not $act) { continue }
  try { $parsed = $act | ConvertFrom-Json } catch { continue }
  $activities = if ($parsed.activities) { $parsed.activities } else { @() }
  $recent = $activities | Where-Object { $_ -and $_.timestamp -and ([long]$_.timestamp) -gt $cutoff }
  if (-not $recent -or $recent.Count -eq 0) { continue }

  $buys = ($recent | Where-Object { $_.event_type -eq "buy" }).Count
  $sells = ($recent | Where-Object { $_.event_type -eq "sell" }).Count
  Write-Host "[$($w[1])] $($recent.Count) trades (B:$buys/S:$sells)" -ForegroundColor Yellow

  foreach($tx in $recent | Select -First 8) {
    $t = [DateTimeOffset]::FromUnixTimeSeconds([long]$tx.timestamp).DateTime.ToLocalTime().ToString("HH:mm:ss")
    $sym = if ($tx.token.symbol) { $tx.token.symbol } else { $tx.token.address.Substring(0,8) }
    $usd = if ($tx.event_type -eq "sell") { [math]::Round([double]($tx.cost_usd -or 0), 0) } else { [math]::Round([double]($tx.buy_cost_usd -or 0), 0) }
    $icon = if ($tx.event_type -eq "buy") { "B" } else { "S" }
    Write-Host "  $icon $t $sym `$$usd"
  }
  Write-Host ""
}

# Smart Money context
Write-Host "=== SMART MONEY CURRENTLY BUYING ===" -ForegroundColor Cyan
$sm = gmgn-cli track smartmoney --chain sol --side buy --limit 5 --raw 2>$null
if ($sm) {
  $smData = $sm | ConvertFrom-Json
  $smData.list | Select -First 5 | ForEach-Object {
    $sym = if ($_.base_token.symbol) { $_.base_token.symbol } else { $_.base_address.Substring(0,8) }
    $usd = [math]::Round([double]$_.amount_usd, 0)
    $t = [DateTimeOffset]::FromUnixTimeSeconds([long]$_.timestamp).DateTime.ToLocalTime().ToString("HH:mm")
    Write-Host "  $t $sym `$$usd"
  }
}

Write-Host ""
Write-Host "Completed: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')" -ForegroundColor DarkGray