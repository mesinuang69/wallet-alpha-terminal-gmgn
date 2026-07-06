# Prompt Pengembangan untuk Codex

Kamu sedang mengembangkan repo `wallet-alpha-terminal`.

Tujuan utama repo:

Membuat terminal bot TypeScript untuk menilai apakah sebuah wallet crypto, terutama Solana memecoin wallet, benar-benar profitable berdasarkan gabungan:

- winrate
- EV / expectancy
- profit factor
- ROI total
- ROI per token
- gross profit vs gross loss
- payoff ratio
- Kelly fraction
- consistency score
- max drawdown sederhana

Repo sudah memiliki dua engine:

1. `First Buy Quality`
   - first buy sebagai entry
   - exit memakai highest sell setelah first buy
   - fallback: highest later buy / last buy jika belum ada sell
   - tujuan: menilai kualitas early entry/call wallet

2. `Actual DCA / Swing / Scalping PnL`
   - weighted average cost basis
   - menghitung realized/unrealized PnL
   - cocok untuk multi-buy/multi-sell, DCA, swing, scalp

Integrasi GMGN yang harus dipertahankan:

- `src/providers/gmgnCli.ts`
- `src/normalizers/gmgnActivityNormalizer.ts`
- command `gmgn`
- command `gmgn-leaderboard`
- command `gmgn-signal-wallets`
- command `gmgn-doctor`

Jangan scraping website GMGN. Gunakan `gmgn-cli` sesuai dokumentasi GMGN Skills.

Prioritas pengembangan:

1. Pastikan command berikut tetap jalan:

```bash
npm run build
npm run sample
npm run leaderboard:sample
npm run gmgn:doctor
```

2. Buat mapping GMGN activity lebih akurat jika raw output GMGN berubah.
3. Tambahkan unit test untuk normalizer GMGN.
4. Tambahkan SQLite cache untuk raw GMGN response dan normalized events.
5. Tambahkan report Markdown/HTML selain terminal table.
6. Tambahkan scoring wallet style:
   - sniper
   - scalper
   - swing
   - DCA accumulator
   - holder
   - pump-chaser
7. Tambahkan risk-adjusted score:
   - exclude token honeypot/rug
   - punish wallet yang profit dari token sangat tidak likuid
   - punish one-hit-wonder wallet

Kaidah coding:

- TypeScript strict tetap lolos.
- Jangan menyimpan API key di repo.
- Jangan mengeksekusi swap/order otomatis.
- Semua trading/action harus read-only di repo ini.
- Output harus tetap jelas untuk terminal user.
