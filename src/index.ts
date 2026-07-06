#!/usr/bin/env node
import { mkdir, writeFile } from 'node:fs/promises';
import { dirname } from 'node:path';
import { Command } from 'commander';
import chalk from 'chalk';
import ora from 'ora';
import { defaultAnalysisConfig, env, parseDateToUnix } from './config.js';
import { buildWalletReport } from './engines/report.js';
import { parseTradesCsv } from './parsers/csv.js';
import { BirdeyeProvider } from './providers/birdeye.js';
import { DexScreenerProvider } from './providers/dexscreener.js';
import { GmgnChain, GmgnCliProvider } from './providers/gmgnCli.js';
import { HeliusProvider } from './providers/helius.js';
import { normalizeGmgnPortfolioActivity, extractGmgnSummary } from './normalizers/gmgnActivityNormalizer.js';
import { normalizeHeliusSwaps } from './normalizers/heliusSwapNormalizer.js';
import { AnalysisMode, ChainId, PriceProvider, WalletReport } from './types.js';
import { renderLeaderboard, renderWalletReport } from './renderers/table.js';

async function saveJson(path: string | undefined, value: unknown) {
  if (!path) return;
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, JSON.stringify(value, null, 2));
  console.log(chalk.green(`\nSaved JSON: ${path}`));
}

function createPriceProvider(opts: { chain?: string; requireBirdeye?: boolean }): PriceProvider | undefined {
  const key = env('BIRDEYE_API_KEY');
  if (key) return new BirdeyeProvider(key, opts.chain ?? 'solana');
  if (opts.requireBirdeye) {
    throw new Error('BIRDEYE_API_KEY belum ada. Isi .env atau pakai CSV/GMGN activity yang sudah ada priceUsd/quoteAmountUsd.');
  }
  return undefined;
}

function toInternalChain(chain: string | undefined): ChainId {
  const c = (chain ?? 'sol').toLowerCase();
  if (c === 'sol' || c === 'solana') return 'solana';
  if (c === 'eth' || c === 'ethereum') return 'ethereum';
  if (c === 'base') return 'base';
  if (c === 'bsc') return 'bsc';
  return c as ChainId;
}

function commonConfigFromOptions(options: any, wallet: string) {
  return defaultAnalysisConfig({
    wallet,
    chain: toInternalChain(options.chain ?? 'solana'),
    from: parseDateToUnix(options.from),
    to: parseDateToUnix(options.to),
    mode: (options.mode ?? 'both') as AnalysisMode,
    minBuyUsd: Number(options.minBuyUsd ?? 0),
    includeUnrealized: options.unrealized !== false,
    currentPriceMode: options.currentPriceMode ?? 'last-trade',
    costBasis: 'WAC'
  });
}

function splitWallets(value: string): string[] {
  return String(value)
    .split(',')
    .map(x => x.trim())
    .filter(Boolean);
}

function addGmgnSummary(report: WalletReport, statsPayload: unknown, holdingsPayload?: unknown): WalletReport {
  return Object.assign(report, { gmgn: extractGmgnSummary(statsPayload, holdingsPayload) });
}

const program = new Command();
program
  .name('wallet-alpha')
  .description('Terminal bot untuk scoring profitabilitas wallet: winrate, EV, profit factor, ROI total, ROI per token, dan PnL DCA/swing/scalp.')
  .version('0.2.0');

program.command('csv')
  .description('Analisis satu wallet dari CSV normalized trades.')
  .requiredOption('-f, --file <path>', 'CSV file berisi trade events')
  .requiredOption('-w, --wallet <wallet>', 'Wallet yang dianalisis')
  .option('--from <date>', 'Tanggal awal, contoh 2026-06-01')
  .option('--to <date>', 'Tanggal akhir, contoh 2026-06-27')
  .option('--chain <chain>', 'Chain id', 'solana')
  .option('--mode <mode>', 'first-buy | actual | both', 'both')
  .option('--min-buy-usd <number>', 'Abaikan buy kecil di bawah nilai ini', '0')
  .option('--current-price-mode <mode>', 'last-trade | birdeye-current | zero', 'last-trade')
  .option('--no-unrealized', 'Jangan hitung sisa posisi sebagai unrealized PnL')
  .option('--detail-limit <number>', 'Jumlah baris token detail', '25')
  .option('--export-json <path>', 'Simpan output JSON')
  .action(async (options) => {
    const spinner = ora('Membaca CSV dan menghitung report...').start();
    try {
      const events = await parseTradesCsv(options.file);
      const cfg = commonConfigFromOptions(options, options.wallet);
      const priceProvider = options.currentPriceMode === 'birdeye-current' ? createPriceProvider({ chain: cfg.chain }) : undefined;
      const report = await buildWalletReport(events, cfg, priceProvider);
      spinner.stop();
      console.log(renderWalletReport(report, Number(options.detailLimit)));
      await saveJson(options.exportJson, report);
    } catch (e) {
      spinner.fail('Gagal analisis CSV');
      throw e;
    }
  });

program.command('leaderboard-csv')
  .description('Leaderboard beberapa wallet dari satu CSV normalized trades.')
  .requiredOption('-f, --file <path>', 'CSV file berisi trade events')
  .requiredOption('-w, --wallets <wallets>', 'Comma-separated wallets')
  .option('--from <date>', 'Tanggal awal')
  .option('--to <date>', 'Tanggal akhir')
  .option('--chain <chain>', 'Chain id', 'solana')
  .option('--mode <mode>', 'first-buy | actual | both', 'both')
  .option('--min-buy-usd <number>', 'Abaikan buy kecil di bawah nilai ini', '0')
  .option('--export-json <path>', 'Simpan output JSON')
  .action(async (options) => {
    const spinner = ora('Membangun leaderboard dari CSV...').start();
    try {
      const events = await parseTradesCsv(options.file);
      const wallets = splitWallets(options.wallets);
      const reports: WalletReport[] = [];
      for (const wallet of wallets) {
        const cfg = commonConfigFromOptions(options, wallet);
        reports.push(await buildWalletReport(events, cfg));
      }
      spinner.stop();
      console.log('\n' + chalk.bold.cyan('WALLET PROFITABILITY LEADERBOARD'));
      console.log(renderLeaderboard(reports));
      await saveJson(options.exportJson, reports);
    } catch (e) {
      spinner.fail('Gagal membuat leaderboard');
      throw e;
    }
  });

program.command('gmgn')
  .description('Fetch wallet activity/stats/holdings dari GMGN CLI, normalisasi, lalu hitung score profitabilitas.')
  .requiredOption('-w, --wallet <wallet>', 'Wallet yang dianalisis')
  .option('--chain <chain>', 'sol | bsc | base | eth', 'sol')
  .option('--period <period>', 'Period GMGN stats, contoh 7d/30d', '30d')
  .option('--limit <number>', 'Limit activity per page', '100')
  .option('--pages <number>', 'Maksimal halaman activity GMGN', '5')
  .option('--from <date>', 'Tanggal awal filter lokal setelah data dinormalisasi')
  .option('--to <date>', 'Tanggal akhir filter lokal setelah data dinormalisasi')
  .option('--mode <mode>', 'first-buy | actual | both', 'both')
  .option('--min-buy-usd <number>', 'Abaikan trade kecil di bawah nilai ini', '0')
  .option('--detail-limit <number>', 'Jumlah baris token detail', '25')
  .option('--no-holdings', 'Skip GMGN holdings')
  .option('--no-stats', 'Skip GMGN portfolio stats')
  .option('--current-price-mode <mode>', 'last-trade | birdeye-current | zero', 'last-trade')
  .option('--no-unrealized', 'Jangan hitung sisa posisi sebagai unrealized PnL')
  .option('--export-json <path>', 'Simpan output JSON')
  .option('--export-events <path>', 'Simpan normalized trade events JSON')
  .action(async (options) => {
    const gmgn = new GmgnCliProvider();
    const cfg = commonConfigFromOptions(options, options.wallet);
    const spinner = ora('Fetch GMGN portfolio activity...').start();
    try {
      const chain = (options.chain ?? 'sol') as GmgnChain;
      const activityPayloads = await gmgn.portfolioActivityPages({
        chain,
        wallet: options.wallet,
        limit: Number(options.limit),
        type: ['buy', 'sell'],
        maxPages: Number(options.pages),
        raw: true
      });

      spinner.text = 'Normalisasi activity GMGN menjadi TradeEvent...';
      const events = normalizeGmgnPortfolioActivity(activityPayloads, {
        wallet: options.wallet,
        chain,
        minQuoteUsd: Number(options.minBuyUsd ?? 0),
        source: 'GMGN'
      });

      let statsPayload: unknown;
      let holdingsPayload: unknown;
      if (options.stats !== false) {
        spinner.text = 'Fetch GMGN portfolio stats...';
        statsPayload = await gmgn.portfolioStats({ chain, wallets: [options.wallet], period: options.period, raw: true });
      }
      if (options.holdings !== false) {
        spinner.text = 'Fetch GMGN holdings...';
        holdingsPayload = await gmgn.portfolioHoldings({ chain, wallet: options.wallet, limit: 50, sellOut: true, raw: true });
      }

      spinner.text = `Hitung PnL dari ${events.length} trade events GMGN...`;
      const priceProvider = options.currentPriceMode === 'birdeye-current' ? createPriceProvider({ chain: cfg.chain }) : undefined;
      const report = addGmgnSummary(await buildWalletReport(events, cfg, priceProvider), statsPayload, holdingsPayload);
      spinner.stop();
      console.log(renderWalletReport(report, Number(options.detailLimit)));
      await saveJson(options.exportJson, { report, gmgnRaw: { statsPayload, holdingsPayload }, normalizedEvents: events });
      await saveJson(options.exportEvents, events);
    } catch (e) {
      spinner.fail('Gagal fetch/analyze GMGN');
      throw e;
    }
  });

program.command('gmgn-leaderboard')
  .description('Leaderboard banyak wallet dari GMGN CLI activity + stats.')
  .requiredOption('-w, --wallets <wallets>', 'Comma-separated wallet addresses')
  .option('--chain <chain>', 'sol | bsc | base | eth', 'sol')
  .option('--period <period>', 'Period GMGN stats, contoh 7d/30d', '30d')
  .option('--limit <number>', 'Limit activity per page per wallet', '100')
  .option('--pages <number>', 'Maksimal halaman activity GMGN per wallet', '3')
  .option('--from <date>', 'Tanggal awal filter lokal')
  .option('--to <date>', 'Tanggal akhir filter lokal')
  .option('--mode <mode>', 'first-buy | actual | both', 'both')
  .option('--min-buy-usd <number>', 'Abaikan trade kecil di bawah nilai ini', '0')
  .option('--current-price-mode <mode>', 'last-trade | birdeye-current | zero', 'last-trade')
  .option('--no-unrealized', 'Jangan hitung sisa posisi sebagai unrealized PnL')
  .option('--export-json <path>', 'Simpan output JSON')
  .action(async (options) => {
    const gmgn = new GmgnCliProvider();
    const chain = (options.chain ?? 'sol') as GmgnChain;
    const wallets = splitWallets(options.wallets);
    const reports: WalletReport[] = [];
    const spinner = ora(`Fetch GMGN untuk ${wallets.length} wallet...`).start();

    try {
      for (const [idx, wallet] of wallets.entries()) {
        spinner.text = `GMGN activity ${idx + 1}/${wallets.length}: ${wallet.slice(0, 8)}...`;
        const payloads = await gmgn.portfolioActivityPages({
          chain,
          wallet,
          limit: Number(options.limit),
          type: ['buy', 'sell'],
          maxPages: Number(options.pages),
          raw: true
        });
        const events = normalizeGmgnPortfolioActivity(payloads, {
          wallet,
          chain,
          minQuoteUsd: Number(options.minBuyUsd ?? 0),
          source: 'GMGN'
        });
        let statsPayload: unknown;
        try {
          statsPayload = await gmgn.portfolioStats({ chain, wallets: [wallet], period: options.period, raw: true });
        } catch (err) {
          statsPayload = { warning: err instanceof Error ? err.message : String(err) };
        }
        const cfg = commonConfigFromOptions(options, wallet);
        const priceProvider = options.currentPriceMode === 'birdeye-current' ? createPriceProvider({ chain: cfg.chain }) : undefined;
        reports.push(addGmgnSummary(await buildWalletReport(events, cfg, priceProvider), statsPayload));
      }
      spinner.stop();
      console.log('\n' + chalk.bold.cyan('GMGN WALLET PROFITABILITY LEADERBOARD'));
      console.log(renderLeaderboard(reports));
      await saveJson(options.exportJson, reports);
    } catch (e) {
      spinner.fail('Gagal membuat GMGN leaderboard');
      throw e;
    }
  });

program.command('gmgn-signal-wallets')
  .description('Ambil Smart Money Buy Signal GMGN, ekstrak kandidat wallet/token mentah untuk riset lanjutan.')
  .option('--chain <chain>', 'sol | bsc | base | eth', 'sol')
  .option('--signal-type <number>', 'GMGN signal type; default 12 = smart money buy signal', '12')
  .option('--limit <number>', 'Limit signal', '50')
  .option('--export-json <path>', 'Simpan output JSON')
  .action(async (options) => {
    const gmgn = new GmgnCliProvider();
    const spinner = ora('Fetch GMGN market signal...').start();
    try {
      const payload = await gmgn.marketSignal({
        chain: (options.chain ?? 'sol') as GmgnChain,
        signalType: String(options.signalType ?? '12'),
        limit: Number(options.limit ?? 50),
        raw: true
      });
      spinner.stop();
      console.log(JSON.stringify(payload, null, 2));
      await saveJson(options.exportJson, payload);
    } catch (e) {
      spinner.fail('Gagal fetch GMGN market signal');
      throw e;
    }
  });

program.command('helius')
  .description('Fetch transaksi wallet via Helius, normalisasi swap, lalu hitung report.')
  .requiredOption('-w, --wallet <wallet>', 'Wallet Solana yang dianalisis')
  .option('--from <date>', 'Tanggal awal, contoh 2026-06-01')
  .option('--to <date>', 'Tanggal akhir, contoh 2026-06-27')
  .option('--mode <mode>', 'first-buy | actual | both', 'both')
  .option('--min-buy-usd <number>', 'Abaikan buy kecil di bawah nilai ini', '0')
  .option('--pages <number>', 'Maksimal halaman Helius, 100 tx/halaman', '20')
  .option('--detail-limit <number>', 'Jumlah baris token detail', '25')
  .option('--current-price-mode <mode>', 'last-trade | birdeye-current | zero', 'last-trade')
  .option('--no-unrealized', 'Jangan hitung sisa posisi sebagai unrealized PnL')
  .option('--export-json <path>', 'Simpan output JSON')
  .action(async (options) => {
    const heliusKey = env('HELIUS_API_KEY');
    if (!heliusKey) throw new Error('HELIUS_API_KEY belum ada. Isi .env dulu.');
    const cfg = commonConfigFromOptions(options, options.wallet);
    const priceProvider = createPriceProvider({ chain: 'solana', requireBirdeye: true });
    const spinner = ora('Fetch Helius enhanced transactions...').start();
    try {
      const helius = new HeliusProvider(heliusKey);
      const raw = await helius.fetchEnhancedTransactions({
        address: cfg.wallet,
        from: cfg.from,
        to: cfg.to,
        maxPages: Number(options.pages),
        limit: 100
      });
      spinner.text = `Normalisasi ${raw.length} transaksi swap...`;
      const events = await normalizeHeliusSwaps(raw, {
        wallet: cfg.wallet,
        priceProvider,
        minQuoteUsd: cfg.minBuyUsd
      });
      spinner.text = `Hitung PnL dari ${events.length} trade events...`;
      const report = await buildWalletReport(events, cfg, priceProvider);
      spinner.stop();
      console.log(renderWalletReport(report, Number(options.detailLimit)));
      await saveJson(options.exportJson, { report, normalizedEvents: events });
    } catch (e) {
      spinner.fail('Gagal fetch/analyze Helius');
      throw e;
    }
  });

program.command('price')
  .description('Cek harga current token dari DexScreener, fallback cepat untuk validasi manual.')
  .requiredOption('-t, --token <mint>', 'Token mint')
  .option('--chain <chain>', 'Chain id DexScreener', 'solana')
  .action(async (options) => {
    const ds = new DexScreenerProvider(env('DEXSCREENER_BASE_URL'));
    const price = await ds.getBestCurrentPriceUsd(options.chain, options.token);
    console.log(price === undefined ? 'Price not found' : `${options.token}: $${price}`);
  });

program.command('gmgn-doctor')
  .description('Cek kesiapan gmgn-cli, API key, dan tampilkan perintah instalasi jika belum siap.')
  .action(async () => {
    const gmgn = new GmgnCliProvider();
    try {
      await gmgn.assertInstalled();
      console.log(chalk.green('gmgn-cli terdeteksi.'));
    } catch {
      console.log(chalk.yellow('gmgn-cli belum terdeteksi. Install:'));
      console.log('npm install -g gmgn-cli');
      console.log('npx skills add GMGNAI/gmgn-skills');
    }
    console.log(env('GMGN_API_KEY') ? chalk.green('GMGN_API_KEY ada di environment project.') : chalk.yellow('GMGN_API_KEY belum ada di environment project. Bisa pakai ~/.config/gmgn/.env sesuai GMGN docs.'));
    console.log('Test read-only cepat: GMGN_API_KEY=gmgn_solbscbaseethmonadtron gmgn-cli market trending --chain sol --interval 1h --limit 3');
  });

program.parseAsync(process.argv).catch(err => {
  console.error(chalk.red(err instanceof Error ? err.message : String(err)));
  process.exit(1);
});
