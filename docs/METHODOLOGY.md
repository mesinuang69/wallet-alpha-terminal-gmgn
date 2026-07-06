# Methodology — Wallet Profitability Scoring

## A. Data yang Dibutuhkan

Minimal event per transaksi swap:

```ts
{
  wallet: string;
  signature: string;
  timestamp: number;
  side: 'BUY' | 'SELL';
  tokenMint: string;
  tokenAmount: number;
  priceUsd: number;
  quoteAmountUsd: number;
}
```

Semua metrik bergantung pada kualitas normalisasi data. Untuk Solana, idealnya ambil:

- transaksi swap dari Helius Enhanced Transactions,
- historical token/SOL price dari Birdeye,
- fallback current/pair metadata dari DexScreener.

## B. Metode 1 — First Buy Quality

Tujuan: menilai kemampuan wallet menemukan token sebelum naik.

Per token:

```txt
entry = buy pertama
exit = max(sell price setelah entry)
if tidak ada sell:
  exit = max(buy price setelah entry) atau last buy fallback
pnl = firstBuyAmount × (exit - entry)
roi = exit / entry - 1
```

Kelebihan:

- bagus untuk mencari wallet alpha/early discovery,
- bisa tetap memberi nilai pada wallet yang jarang sell di data on-chain,
- cocok untuk ranking wallet yang “buy awal lalu token naik”.

Kelemahan:

- bukan realized PnL real,
- bisa overestimate kalau exit fallback memakai high buy,
- tidak menghitung DCA setelah first buy.

Gunakan sebagai **quality signal**, bukan bukti profit final.

## C. Metode 2 — Actual DCA / Swing / Scalp PnL

Tujuan: menilai apakah aktivitas trading wallet benar-benar profitable.

Default cost basis: WAC.

```txt
BUY:
  position += tokenAmount
  cost += quoteUsd

SELL:
  avgCost = cost / position
  costSold = avgCost × soldAmount
  realizedPnl += sellUsd - costSold
  position -= soldAmount
  cost -= costSold

UNREALIZED:
  unrealized = remainingAmount × markPrice - remainingCost
```

Kenapa WAC:

- lebih simpel dan stabil untuk banyak DCA,
- cocok untuk wallet yang buy/sell berulang,
- cukup akurat untuk ranking awal.

Upgrade selanjutnya:

- FIFO lot-level,
- LIFO,
- per-trade match by time window,
- tax-lot style matching.

## D. Metrik Probabilitas

### Winrate

```txt
winrate = winningTokens / evaluatedTokens
```

### Expected Value / EV

```txt
EV = P(win) × avgWin - P(loss) × avgLoss
```

Di bot, EV juga ditampilkan sebagai rata-rata PnL dan rata-rata ROI per token.

### Profit Factor

```txt
profitFactor = grossProfit / abs(grossLoss)
```

Interpretasi:

| PF | Arti |
|---:|---|
| < 1.0 | sistem rugi |
| 1.0–1.3 | tipis/rawan |
| 1.3–2.0 | mulai bagus |
| 2.0–3.0 | kuat |
| > 3.0 | sangat kuat, cek jangan karena outlier |

### Payoff Ratio

```txt
payoffRatio = avgWin / abs(avgLoss)
```

### Kelly Fraction

```txt
kelly = winRate - (1 - winRate) / payoffRatio
```

Kelly negatif berarti secara probabilitas wallet tidak layak diikuti tanpa filter tambahan.

### Consistency Score

```txt
consistency = function(meanROI / stdevROI)
```

Wallet yang profit dari 1 outlier besar tapi token lain rugi akan punya consistency lebih rendah.

## E. Score Akhir

```txt
WalletScore =
  20% Winrate Score
+ 22% Profit Factor Score
+ 18% ROI Total Score
+ 17% EV ROI Score
+ 13% Consistency Score
+ 10% Coverage Score
- Drawdown Penalty
```

Coverage score penting karena wallet dengan 1 token profit 500% belum tentu lebih valid dari wallet dengan 30 token dan PF stabil.

## F. Cara Membaca Hasil

Prioritas wallet terbaik:

1. Actual score tinggi.
2. Profit factor > 1.5.
3. EV positif.
4. ROI total positif.
5. Winrate > 50%.
6. Median ROI positif.
7. First-buy score juga tinggi.

Wallet yang menarik tapi perlu hati-hati:

- First-buy score tinggi, actual score rendah → jago entry tapi buruk exit / banyak DCA rugi.
- Actual score tinggi, first-buy rendah → bukan early sniper, tapi jago manage posisi.
- PF tinggi tapi token sedikit → perlu lebih banyak data.
- ROI tinggi tapi median ROI negatif → kemungkinan cuma menang dari satu token outlier.
