# Prompt Pengembangan untuk OpenCode

Baca seluruh repo `wallet-alpha-terminal` sebelum mengubah kode.

Tugasmu adalah memperkuat terminal bot scoring wallet yang sudah terintegrasi dengan GMGN CLI.

Jangan menghapus engine lama. Tambahkan fitur secara modular.

Struktur penting:

```txt
src/engines/firstBuyEngine.ts
src/engines/actualPnlEngine.ts
src/engines/scoring.ts
src/providers/gmgnCli.ts
src/normalizers/gmgnActivityNormalizer.ts
src/index.ts
```

Command yang harus dipertahankan:

```bash
npx tsx src/index.ts csv --file sample/trades.sample.csv --wallet WALLET_A --mode both
npx tsx src/index.ts leaderboard-csv --file sample/trades.sample.csv --wallets WALLET_A,WALLET_B --mode both
npx tsx src/index.ts gmgn --wallet <wallet> --chain sol --period 30d --pages 5 --mode both
npx tsx src/index.ts gmgn-leaderboard --wallets <w1>,<w2> --chain sol --period 30d --pages 3
npx tsx src/index.ts gmgn-doctor
```

Fokus OpenCode:

1. Buat UX terminal makin enak:
   - leaderboard ringkas
   - detail per token
   - warning jika data kurang
   - export JSON dan CSV
2. Tambahkan file `src/renderers/markdown.ts`.
3. Tambahkan `--export-md` untuk report wallet dan leaderboard.
4. Tambahkan cache lokal:
   - raw GMGN responses
   - normalized events
   - report outputs
5. Tambahkan `watchlist` mode:
   - input file wallets.txt
   - fetch GMGN tiap wallet
   - buat leaderboard
   - output top wallet berdasarkan actual score dan first-buy score
6. Tambahkan filter:
   - min trades
   - min tokens
   - min profit factor
   - min EV ROI/token
   - max drawdown ratio

Larangan:

- Jangan menaruh `.env` ke git.
- Jangan membuat fitur auto-buy/auto-sell di repo ini.
- Jangan menganggap GMGN web HTML sebagai sumber structured data.
- Jangan menghapus mode CSV karena itu mode backtest/debug paling stabil.
