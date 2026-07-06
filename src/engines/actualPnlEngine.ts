import { ActualTokenResult, PriceProvider, TradeEvent, WalletAnalysisConfig } from '../types.js';
import { safeDiv } from '../utils/math.js';
import { buildAggregateStats } from './scoring.js';

function groupByToken(events: TradeEvent[]): Map<string, TradeEvent[]> {
  const m = new Map<string, TradeEvent[]>();
  for (const e of events) {
    if (!m.has(e.tokenMint)) m.set(e.tokenMint, []);
    m.get(e.tokenMint)!.push(e);
  }
  for (const arr of m.values()) arr.sort((a, b) => a.timestamp - b.timestamp);
  return m;
}

async function markPrice(tokenMint: string, evs: TradeEvent[], cfg: WalletAnalysisConfig, priceProvider?: PriceProvider): Promise<number> {
  if (cfg.currentPriceMode === 'zero') return 0;
  if (cfg.currentPriceMode === 'birdeye-current' && priceProvider) {
    const px = await priceProvider.getCurrentPriceUsd(tokenMint);
    if (px !== undefined) return px;
  }
  return [...evs].reverse().find(e => e.priceUsd > 0)?.priceUsd ?? 0;
}

export async function analyzeActualTradingPnl(events: TradeEvent[], cfg: WalletAnalysisConfig, priceProvider?: PriceProvider) {
  const byToken = groupByToken(events.filter(e => e.wallet === cfg.wallet));
  const tokens: ActualTokenResult[] = [];

  for (const [tokenMint, evs] of byToken) {
    const buys = evs.filter(e => e.side === 'BUY' && e.quoteAmountUsd >= cfg.minBuyUsd);
    const sells = evs.filter(e => e.side === 'SELL');
    if (!buys.length) continue;

    let positionAmount = 0;
    let remainingCostUsd = 0;
    let totalBuyUsd = 0;
    let totalSellUsd = 0;
    let realizedPnlUsd = 0;
    let unmatchedSellUsd = 0;

    // Default WAC: weighted average cost. Cocok untuk DCA/swing/scalp yang buy berlapis.
    for (const e of evs) {
      if (e.side === 'BUY') {
        positionAmount += e.tokenAmount;
        remainingCostUsd += e.quoteAmountUsd;
        totalBuyUsd += e.quoteAmountUsd;
      } else {
        totalSellUsd += e.quoteAmountUsd;
        if (positionAmount <= 0) {
          unmatchedSellUsd += e.quoteAmountUsd;
          continue;
        }
        const soldAmount = Math.min(e.tokenAmount, positionAmount);
        const avgCost = safeDiv(remainingCostUsd, positionAmount, 0);
        const costSold = avgCost * soldAmount;
        const proceedsForSold = e.quoteAmountUsd * safeDiv(soldAmount, e.tokenAmount, 1);
        realizedPnlUsd += proceedsForSold - costSold;
        positionAmount -= soldAmount;
        remainingCostUsd -= costSold;
        if (e.tokenAmount > soldAmount) unmatchedSellUsd += e.quoteAmountUsd - proceedsForSold;
      }
    }

    const px = await markPrice(tokenMint, evs, cfg, priceProvider);
    const unrealizedPnlUsd = cfg.includeUnrealized ? positionAmount * px - remainingCostUsd : 0;
    const totalPnlUsd = realizedPnlUsd + unrealizedPnlUsd;
    const roiPct = safeDiv(totalPnlUsd, totalBuyUsd, 0) * 100;
    const avgEntryPriceUsd = safeDiv(totalBuyUsd, buys.reduce((a, b) => a + b.tokenAmount, 0), 0);
    const sellAmount = sells.reduce((a, b) => a + b.tokenAmount, 0);
    const avgExitPriceUsd = sells.length ? safeDiv(totalSellUsd, sellAmount, 0) : undefined;

    tokens.push({
      tokenMint,
      tokenSymbol: buys[0].tokenSymbol,
      firstTradeTime: evs[0].timestamp,
      lastTradeTime: evs[evs.length - 1].timestamp,
      buysCount: buys.length,
      sellsCount: sells.length,
      totalBuyUsd,
      totalSellUsd,
      realizedPnlUsd,
      unrealizedPnlUsd,
      totalPnlUsd,
      roiPct,
      avgEntryPriceUsd,
      avgExitPriceUsd,
      remainingAmount: positionAmount,
      remainingCostUsd,
      isWin: totalPnlUsd > 0,
      holdSeconds: evs[evs.length - 1].timestamp - evs[0].timestamp,
      unmatchedSellUsd
    });
  }

  tokens.sort((a, b) => b.totalPnlUsd - a.totalPnlUsd);
  const stats = buildAggregateStats({
    wallet: cfg.wallet,
    modeName: 'ACTUAL_TRADING_PNL',
    pnlUsd: tokens.map(t => t.totalPnlUsd),
    roiPct: tokens.map(t => t.roiPct),
    buyUsd: tokens.map(t => t.totalBuyUsd),
    equityDeltas: tokens.sort((a, b) => a.firstTradeTime - b.firstTradeTime).map(t => t.totalPnlUsd)
  });

  tokens.sort((a, b) => b.totalPnlUsd - a.totalPnlUsd);
  return { stats, tokens };
}
