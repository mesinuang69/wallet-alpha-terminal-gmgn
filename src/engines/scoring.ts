import { AggregateStats } from '../types.js';
import { clamp, maxDrawdown, mean, median, safeDiv, stddev } from '../utils/math.js';

export interface AggregateInput {
  wallet: string;
  modeName: AggregateStats['modeName'];
  pnlUsd: number[];
  roiPct: number[];
  buyUsd: number[];
  equityDeltas?: number[];
}

function normalizeProfitFactor(pf: number): number {
  if (!Number.isFinite(pf)) return 100;
  // PF 1.0 = mediocre, PF 3.0+ = excellent.
  return clamp(((pf - 1) / 2) * 100, 0, 100);
}

function normalizeRoi(roiPct: number): number {
  // 0% = 0, 100%+ = 100. Negative ROI punished.
  return clamp(roiPct, 0, 100);
}

function normalizeEv(evRoiPct: number): number {
  // EV 0% = 0, 50%+ per token/trade = 100.
  return clamp((evRoiPct / 50) * 100, 0, 100);
}

function normalizeConsistency(roiPct: number[]): number {
  if (roiPct.length < 2) return roiPct.length ? 50 : 0;
  const m = mean(roiPct);
  const sd = stddev(roiPct);
  // Reward high mean with lower volatility. Negative mean returns 0.
  return clamp((m / Math.max(sd, 1)) * 35 + 50, 0, 100);
}

export function buildAggregateStats(input: AggregateInput): AggregateStats {
  const pnl = input.pnlUsd.filter(Number.isFinite);
  const roi = input.roiPct.filter(Number.isFinite);
  const buy = input.buyUsd.filter(Number.isFinite);
  const wins = pnl.filter(x => x > 0).length;
  const losses = pnl.filter(x => x < 0).length;
  const grossProfitUsd = pnl.filter(x => x > 0).reduce((a, b) => a + b, 0);
  const grossLossUsd = pnl.filter(x => x < 0).reduce((a, b) => a + b, 0);
  const netPnlUsd = pnl.reduce((a, b) => a + b, 0);
  const totalBuyUsd = buy.reduce((a, b) => a + b, 0);
  const avgWin = mean(pnl.filter(x => x > 0));
  const avgLossAbs = Math.abs(mean(pnl.filter(x => x < 0)));
  const winRate = safeDiv(wins, wins + losses, 0);
  const lossRate = 1 - winRate;
  const pf = grossLossUsd < 0 ? grossProfitUsd / Math.abs(grossLossUsd) : grossProfitUsd > 0 ? Infinity : 0;
  const payoffRatio = avgLossAbs > 0 ? avgWin / avgLossAbs : avgWin > 0 ? Infinity : 0;
  const roiTotalPct = safeDiv(netPnlUsd, totalBuyUsd, 0) * 100;
  const avgRoiPerTokenPct = mean(roi);
  const evUsdPerToken = mean(pnl);
  const evRoiPctPerToken = mean(roi);
  const expectancyScore = winRate * avgWin - lossRate * avgLossAbs;
  const consistencyScore = normalizeConsistency(roi);
  const kellyFraction = payoffRatio > 0 && Number.isFinite(payoffRatio) ? winRate - lossRate / payoffRatio : 0;
  const maxDd = maxDrawdown(input.equityDeltas ?? pnl);

  const wrScore = winRate * 100;
  const pfScore = normalizeProfitFactor(pf);
  const roiScore = normalizeRoi(roiTotalPct);
  const evScore = normalizeEv(evRoiPctPerToken);
  const coverageScore = clamp(Math.log10(Math.max(pnl.length, 1)) / Math.log10(30) * 100, 0, 100);
  const ddPenalty = totalBuyUsd > 0 ? clamp((maxDd / totalBuyUsd) * 60, 0, 25) : 0;

  const score = clamp(
    wrScore * 0.20 +
      pfScore * 0.22 +
      roiScore * 0.18 +
      evScore * 0.17 +
      consistencyScore * 0.13 +
      coverageScore * 0.10 -
      ddPenalty,
    0,
    100
  );

  return {
    wallet: input.wallet,
    modeName: input.modeName,
    tokens: pnl.length,
    closedOrEvaluatedTokens: pnl.length,
    wins,
    losses,
    winRatePct: winRate * 100,
    grossProfitUsd,
    grossLossUsd,
    netPnlUsd,
    totalBuyUsd,
    roiTotalPct,
    avgRoiPerTokenPct,
    medianRoiPerTokenPct: median(roi),
    evUsdPerToken,
    evRoiPctPerToken,
    profitFactor: pf,
    payoffRatio,
    expectancyScore,
    consistencyScore,
    kellyFraction,
    maxDrawdownUsd: maxDd,
    score
  };
}
