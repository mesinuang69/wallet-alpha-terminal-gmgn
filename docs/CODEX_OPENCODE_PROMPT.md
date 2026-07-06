# Prompt Pengembangan untuk Codex / OpenCode

Gunakan prompt ini saat membuka repo `wallet-alpha-terminal` di Codex atau OpenCode:

---

Baca seluruh repo ini dengan teliti. Tujuan project adalah membuat terminal bot TypeScript untuk menghitung profitabilitas wallet Solana dari dua metode:

1. **First Buy Quality**: entry dari buy pertama per token, exit memakai harga sell tertinggi setelah first buy, atau fallback harga buy tertinggi/terakhir setelah first buy jika tidak ada sell. Ini untuk menilai kualitas early entry/call wallet.
2. **Actual DCA / Swing / Scalp PnL**: hitung realized dan unrealized PnL dari seluruh aktivitas BUY/SELL per token dengan weighted average cost basis. Ini untuk menilai apakah aktivitas wallet benar-benar untung atau rugi.

Jangan mengubah konsep utama. Tugas pengembangan:

- Pastikan semua command CLI berjalan:
  - `csv`
  - `leaderboard-csv`
  - `helius`
  - `price`
- Perbaiki typing TypeScript jika ada error compile.
- Tambahkan unit test untuk:
  - first-buy method,
  - actual WAC PnL,
  - profit factor,
  - EV,
  - ROI total,
  - leaderboard sorting.
- Tambahkan parser baru untuk format export dari GMGN/Solscan jika tersedia.
- Tambahkan database SQLite untuk caching normalized trade events agar fetch Helius tidak diulang.
- Tambahkan command:
  - `watch-wallet --wallet <addr>` untuk monitoring berkala,
  - `export-csv` untuk report per token,
  - `telegram-report` untuk kirim leaderboard ke Telegram.
- Tambahkan klasifikasi wallet:
  - early sniper,
  - DCA accumulator,
  - swing trader,
  - scalper,
  - exit-only wallet,
  - suspicious/outlier wallet.
- Jangan hardcode API key. Pakai `.env`.
- Jaga output terminal tetap jelas: ringkasan skor di atas, detail token di bawah, warning bias data harus terlihat.
- Jika fetch on-chain gagal, berikan error yang actionable.
- Prioritaskan akurasi PnL dan traceability. Setiap token result harus bisa dilacak ke signature transaksi.

Kriteria sukses:

- `npm run sample` menampilkan dua metode analisis untuk WALLET_A.
- `npm run leaderboard:sample` menampilkan ranking WALLET_A dan WALLET_B.
- `npm run build` berhasil tanpa TypeScript error.
- Output JSON menyimpan semua stats dan detail token.

---
