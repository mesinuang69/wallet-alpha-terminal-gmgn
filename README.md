# Wallet Alpha Terminal — GMGN

Monitor 20 Solana wallets real-time, hitung PnL (WAC), klasifikasi trading style (scalp/swing/long/DCA), dan auto-generate daily report pukul 06:00 WIB.

> **Hanya read-only analysis.** Tidak ada auto-buy, auto-sell, atau eksekusi order.

## Prerequisites

- [gmgn-cli](https://www.npmjs.com/package/gmgn-cli) (`npm install -g gmgn-cli`)
- Demo API key: `gmgn_solbscbaseethmonadtron`
- PowerShell 5.1 (Windows) atau PowerShell Core

## Scripts Utama

| Script | Fungsi |
|--------|--------|
| `monitor-all.ps1` | Fetch transaksi + pattern analysis untuk 20 wallet |
| `daily-report.ps1` | Report harian ranking + composite score (PnL/ROI/PF/WR/EV) |
| `hourly-status.ps1` | Status jam-jaman, wallet aktif vs idle |
| `analyze.ps1` | Deep dive PnL detail per wallet |
| `analyze-style.ps1` | Klasifikasi trading style (hold time, DCA rate, frekuensi) |
| `analyze-ath3.ps1` | First buy + exit vs ATH (tanpa API call) |
| `analyze-ath-real.ps1` | First buy + exit vs ATH (real ath_price dari gmgn-cli) |

## Komposit Score

```
Score = PnL×35% + ROI×25% + PF×15% + WR×15% + EV×10%
```

## Klasifikasi Style

| Hold Time | Label |
|-----------|-------|
| ≤15m | ULTRA-SCALP |
| ≤60m | SCALP |
| ≤6h | SWING |
| >6h | LONG |

Ditambah DCA rate (`≥60%` = DCA, `<60%` = SINGLE-SHOT) dan ATH exit rate.

## Struktur

```
├── *.ps1                    # PowerShell scripts
├── out/
│   ├── monitor/*-archive.json   # Transaksi wallet (gitignored)
│   ├── reports/report-*.md      # Daily report
│   └── ath-cache.json           # Cache ath_price dari API
├── sample/                      # Sample data TypeScript
├── src/                         # TypeScript bot (npm proxy blocked)
├── docs/                        # Dokumentasi
└── .env.example
```

## Scheduled Tasks

Dua task Windows terdaftar:
- `WalletAlphaMonitor` — tiap jam: `hourly-status.ps1`
- `WalletAlphaDailyReport` — tiap 06:00 WIB: `daily-report.ps1`

## 20 Wallet yang Dimonitor

`mesin1`, `mesin2`, `ecek`, `tester`, `swing3`, `pump`, `copy2`, `copy1`, `aneh`, `scalp3`, `cabang`, `nansen1`, `grid1`, `longplay2`, `6667`, `bundler`, `gain`, `scalp2`, `bundler3`, `bundler4`

## Top Performers (6 Juli 2026)

| # | Wallet | PnL | ROI | WR | Style | Hold |
|---|--------|-----|-----|-----|-------|------|
| 1 | bundler4 | +$14.6K | 84.9% | 83.1% | SCALP | 17m |
| 2 | bundler3 | +$12.3K | 47.1% | 80.7% | SCALP | 16m |
| 3 | longplay2 | +$5.2K | 36.7% | **93.5%** | LONG | 9.2h |
| 4 | 6667 | +$5.8K | 18.5% | 93.3% | LONG | 27h |
| 5 | bundler | +$8.4K | 22.9% | 80.1% | ULTRA-SCALP | 15m |
