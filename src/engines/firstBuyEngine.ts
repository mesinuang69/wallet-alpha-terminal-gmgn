import { FirstBuyTokenResult, TradeEvent, WalletAnalysisConfig } from '../types.js';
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

export function analyzeFirstBuyQuality(events: TradeEvent[], cfg: WalletAnalysisConfig) {
  const byToken = groupByToken(events.filter(e => e.wallet === cfg.wallet));
  const tokens: FirstBuyTokenResult[] = [];

  for (const [tokenMint, evs] of byToken) {
    const buys = evs.filter(e => e.side === 'BUY' && e.quoteAmountUsd >= cfg.minBuyUsd);
    if (!buys.length) continue;
    const sells = evs.filter(e => e.side === 'SELL');
    const firstBuy = buys[0];
    const afterFirst = evs.filter(e => e.timestamp >= firstBuy.timestamp);
    const sellsAfter = sells.filter(e => e.timestamp >= firstBuy.timestamp);
    const buysAfter = buys.filter(e => e.timestamp >= firstBuy.timestamp);

    let exit: TradeEvent | undefined;
    let exitType: FirstBuyTokenResult['exitType'] = 'NO_EXIT';
    if (sellsAfter.length) {
      exit = sellsAfter.reduce((best, e) => (e.priceUsd > best.priceUsd ? e : best), sellsAfter[0]);
      exitType = 'HIGHEST_SELL';
    } else if (cfg.firstBuyExitFallback === 'highest-sell-then-highest-later-buy' && buysAfter.length > 1) {
      exit = buysAfter.reduce((best, e) => (e.priceUsd > best.priceUsd ? e : best), buysAfter[0]);
      exitType = 'HIGHEST_LATER_BUY';
    } else if (cfg.firstBuyExitFallback === 'highest-sell-then-last-buy' && buysAfter.length > 1) {
      exit = buysAfter[buysAfter.length - 1];
      exitType = 'LAST_BUY_FALLBACK';
    }

    const exitPrice = exit?.priceUsd ?? firstBuy.priceUsd;
    const pnlUsd = firstBuy.tokenAmount * (exitPrice - firstBuy.priceUsd);
    const roiPct = safeDiv(exitPrice - firstBuy.priceUsd, firstBuy.priceUsd, 0) * 100;

    tokens.push({
      tokenMint,
      tokenSymbol: firstBuy.tokenSymbol,
      firstBuyTime: firstBuy.timestamp,
      firstBuyPriceUsd: firstBuy.priceUsd,
      firstBuyAmount: firstBuy.tokenAmount,
      firstBuyUsd: firstBuy.quoteAmountUsd,
      exitTime: exit?.timestamp,
      exitPriceUsd: exitPrice,
      exitType,
      pnlUsd,
      roiPct,
      isWin: pnlUsd > 0,
      buysCount: buys.length,
      sellsCount: sells.length,
      txCount: afterFirst.length
    });
  }

  tokens.sort((a, b) => b.pnlUsd - a.pnlUsd);
  const stats = buildAggregateStats({
    wallet: cfg.wallet,
    modeName: 'FIRST_BUY_QUALITY',
    pnlUsd: tokens.map(t => t.pnlUsd),
    roiPct: tokens.map(t => t.roiPct),
    buyUsd: tokens.map(t => t.firstBuyUsd),
    equityDeltas: tokens.sort((a, b) => a.firstBuyTime - b.firstBuyTime).map(t => t.pnlUsd)
  });

  tokens.sort((a, b) => b.pnlUsd - a.pnlUsd);
  return { stats, tokens };
}
