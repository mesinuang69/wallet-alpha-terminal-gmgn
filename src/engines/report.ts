import { PriceProvider, TradeEvent, WalletAnalysisConfig, WalletReport } from '../types.js';
import { analyzeActualTradingPnl } from './actualPnlEngine.js';
import { analyzeFirstBuyQuality } from './firstBuyEngine.js';

export async function buildWalletReport(
  allEvents: TradeEvent[],
  cfg: WalletAnalysisConfig,
  priceProvider?: PriceProvider
): Promise<WalletReport> {
  const filtered = allEvents
    .filter(e => e.wallet === cfg.wallet)
    .filter(e => (cfg.from ? e.timestamp >= cfg.from : true))
    .filter(e => (cfg.to ? e.timestamp <= cfg.to : true))
    .sort((a, b) => a.timestamp - b.timestamp);

  const warnings: string[] = [];
  if (!filtered.length) warnings.push('Tidak ada trade event untuk wallet dan periode ini.');
  if (filtered.some(e => e.priceUsd <= 0 || e.quoteAmountUsd <= 0)) {
    warnings.push('Ada trade tanpa harga USD valid; hasil PnL bisa bias.');
  }

  const report: WalletReport = {
    wallet: cfg.wallet,
    generatedAt: new Date().toISOString(),
    tradeCount: filtered.length,
    warnings
  };

  if (cfg.mode === 'first-buy' || cfg.mode === 'both') {
    report.firstBuy = analyzeFirstBuyQuality(filtered, cfg);
  }
  if (cfg.mode === 'actual' || cfg.mode === 'both') {
    report.actual = await analyzeActualTradingPnl(filtered, cfg, priceProvider);
  }

  return report;
}
