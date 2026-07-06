# GMGN Integration Plan — Wallet Alpha Terminal

Repo ini mengintegrasikan **Wallet Alpha Terminal** dengan **GMGN AI Skills / gmgn-cli** sebagai sumber data utama untuk wallet research.

## 1. Kenapa GMGN CLI, bukan scraping website?

GMGN Skills Market menyebut `gmgn.ai/ai` sebagai skill hub on-chain trading dengan skill untuk token query, market trend, wallet analysis, smart-money tracking, KOL signals, dan workflow launch. Di skill repo GMGN, workflow agent diarahkan memakai `gmgn-cli`, terutama untuk data wallet, market, portfolio, track, dan swap.

Untuk bot ini, yang dipakai hanya fungsi **read-only**:

- `gmgn-cli portfolio activity`
- `gmgn-cli portfolio stats`
- `gmgn-cli portfolio holdings`
- `gmgn-cli market signal`

Tidak ada auto-buy, swap, atau order execution di scoring bot ini.

---

## 2. Skill GMGN yang dipakai

### A. Wallet Activity

Digunakan untuk membangun normalized `TradeEvent`:

```bash
gmgn-cli portfolio activity --chain sol --wallet <wallet> --type buy --type sell --limit 100 --raw
```

Output activity dinormalisasi menjadi:

```ts
{
  wallet,
  signature,
  timestamp,
  chain,
  side: 'BUY' | 'SELL',
  tokenMint,
  tokenSymbol,
  tokenAmount,
  priceUsd,
  quoteAmountUsd,
  source: 'GMGN'
}
```

### B. Wallet P&L Stats

Dipakai sebagai pembanding/metadata GMGN resmi:

```bash
gmgn-cli portfolio stats --chain sol --wallet <wallet> --period 30d --raw
```

Metric GMGN seperti `winrate`, `realized_profit`, `pnl`, `buy_count`, dan `sell_count` disimpan di JSON output sebagai `report.gmgn.stats`.

### C. Wallet Holdings

Dipakai untuk melihat open positions dan unrealized PnL:

```bash
gmgn-cli portfolio holdings --chain sol --wallet <wallet> --sell-out --limit 50 --raw
```

Ini bukan pengganti PnL engine internal, tapi dipakai sebagai cross-check.

### D. Smart Money Buy Signal

Dipakai untuk mencari kandidat wallet/token awal:

```bash
gmgn-cli market signal --chain sol --signal-type 12 --raw
```

Command di repo:

```bash
npx tsx src/index.ts gmgn-signal-wallets --chain sol --signal-type 12 --limit 50 --export-json out/signals.json
```

---

## 3. Dua metode scoring internal

### Method 1 — First Buy Quality

Menilai apakah wallet sering masuk sebelum token naik.

Exit price:

1. Highest sell price setelah first buy.
2. Jika tidak ada sell, fallback ke highest later buy.
3. Jika tidak ada, dianggap no exit.

Kegunaan:

- Mendeteksi wallet yang jago early entry.
- Cocok untuk copy-watchlist dan sniper research.
- Tidak selalu sama dengan profit real.

### Method 2 — Actual DCA / Swing / Scalping PnL

Menilai PnL real dari aktivitas buy/sell.

Default cost basis:

```txt
WAC = weighted average cost
```

Cocok untuk:

- DCA
- Swing
- Scalping
- Partial sell
- Multi-buy/multi-sell

---

## 4. Wallet score final

```txt
Score =
  20% Winrate
+ 22% Profit Factor
+ 18% ROI Total
+ 17% EV ROI/token
+ 13% Consistency
+ 10% Coverage
- Drawdown Penalty
```

Kenapa tidak hanya winrate?

Karena wallet dengan 80% winrate bisa tetap buruk kalau 2 loss-nya sangat besar. Karena itu EV, profit factor, ROI, payoff ratio, dan drawdown wajib dihitung.

---

## 5. Command utama

### Cek GMGN readiness

```bash
npm run gmgn:doctor
```

### Satu wallet via GMGN

```bash
npx tsx src/index.ts gmgn \
  --wallet <WALLET_ADDRESS> \
  --chain sol \
  --period 30d \
  --pages 5 \
  --limit 100 \
  --mode both \
  --min-buy-usd 10 \
  --export-json out/wallet-report.json \
  --export-events out/wallet-events.json
```

### Leaderboard banyak wallet

```bash
npx tsx src/index.ts gmgn-leaderboard \
  --wallets <WALLET_A>,<WALLET_B>,<WALLET_C> \
  --chain sol \
  --period 30d \
  --pages 3 \
  --min-buy-usd 10 \
  --export-json out/leaderboard.json
```

---

## 6. Interpretasi output

### Score 80–100

Wallet sangat layak dipantau. Tetap cek token penyumbang profit terbesar agar tidak tertipu satu jackpot.

### Score 65–79

Wallet bagus, tapi perlu filter tambahan: token age, liquidity, holder concentration, smart money overlap.

### Score 50–64

Masih sedang. Bisa dipakai sebagai kandidat observasi, bukan copy signal utama.

### Score < 50

Kurang layak. Biasanya EV negatif, PF rendah, atau ROI total buruk.

---

## 7. Catatan penting untuk GMGN normalizer

GMGN CLI bisa berubah format output seiring update. Karena itu normalizer dibuat fleksibel dan mencari field umum seperti:

- side/type/action
- token_address/tokenMint/address/mint
- amount/token_amount/base_amount
- price/price_usd
- amount_usd/value_usd/cost
- tx_hash/hash/signature
- timestamp/block_time/created_at

Jika output GMGN berubah drastis, simpan raw JSON lewat `--export-json`, lalu sesuaikan mapping di:

```txt
src/normalizers/gmgnActivityNormalizer.ts
```

---

## 8. Roadmap pengembangan berikutnya

1. Tambah parser khusus jika format final GMGN activity sudah dikunci.
2. Tambah cache SQLite supaya wallet besar tidak fetch ulang terus.
3. Tambah Telegram report harian.
4. Tambah smart-wallet clustering dari `market signal` dan `track smartmoney`.
5. Tambah token risk enrichment: token security, top holders, liquidity pool analysis.
6. Tambah wallet style classifier: sniper, scalper, swing, DCA accumulator, exit liquidity hunter.
