import Table from 'cli-table3';
import chalk from 'chalk';
import { AggregateStats, FirstBuyTokenResult, ActualTokenResult, WalletReport } from '../types.js';
import { percent, unixToIso, usd } from '../utils/math.js';

function fmtN(n: number, digits = 2): string {
  if (!Number.isFinite(n)) return '∞';
  return n.toLocaleString('en-US', { maximumFractionDigits: digits });
}

function fmtPnL(n: number): string {
  return n >= 0 ? chalk.green(usd(n)) : chalk.red(usd(n));
}

function fmtPct(n: number): string {
  return n >= 0 ? chalk.green(percent(n)) : chalk.red(percent(n));
}

export function renderStats(stats: AggregateStats): string {
  const t = new Table({
    head: [chalk.bold('Metric'), chalk.bold(stats.modeName)],
    wordWrap: true,
    colWidths: [28, 28]
  });
  t.push(
    ['Wallet Score', chalk.bold(fmtN(stats.score, 1) + '/100')],
    ['Tokens evaluated', String(stats.tokens)],
    ['Winrate', fmtPct(stats.winRatePct)],
    ['Net PnL', fmtPnL(stats.netPnlUsd)],
    ['Gross Profit', chalk.green(usd(stats.grossProfitUsd))],
    ['Gross Loss', chalk.red(usd(stats.grossLossUsd))],
    ['Total Buy / Capital Deployed', usd(stats.totalBuyUsd)],
    ['ROI Total', fmtPct(stats.roiTotalPct)],
    ['Avg ROI / token', fmtPct(stats.avgRoiPerTokenPct)],
    ['Median ROI / token', fmtPct(stats.medianRoiPerTokenPct)],
    ['EV USD / token', fmtPnL(stats.evUsdPerToken)],
    ['EV ROI / token', fmtPct(stats.evRoiPctPerToken)],
    ['Profit Factor', fmtN(stats.profitFactor, 2)],
    ['Payoff Ratio', fmtN(stats.payoffRatio, 2)],
    ['Kelly fraction', fmtPct(stats.kellyFraction * 100)],
    ['Max Drawdown', usd(stats.maxDrawdownUsd)],
    ['Consistency Score', fmtN(stats.consistencyScore, 1)]
  );
  return t.toString();
}

export function renderFirstBuyTokens(tokens: FirstBuyTokenResult[], limit = 25): string {
  const t = new Table({
    head: ['Token', 'First Buy', 'Exit Type', 'Entry', 'Exit', 'PnL', 'ROI', 'B/S/Tx'],
    colWidths: [18, 20, 18, 12, 12, 14, 12, 10],
    wordWrap: true
  });
  for (const x of tokens.slice(0, limit)) {
    t.push([
      x.tokenSymbol || x.tokenMint.slice(0, 8),
      unixToIso(x.firstBuyTime).slice(0, 16).replace('T', ' '),
      x.exitType,
      fmtN(x.firstBuyPriceUsd, 8),
      fmtN(x.exitPriceUsd, 8),
      fmtPnL(x.pnlUsd),
      fmtPct(x.roiPct),
      `${x.buysCount}/${x.sellsCount}/${x.txCount}`
    ]);
  }
  return t.toString();
}

export function renderActualTokens(tokens: ActualTokenResult[], limit = 25): string {
  const t = new Table({
    head: ['Token', 'Buy/Sell', 'Buy USD', 'Sell USD', 'Realized', 'Unrealized', 'Total PnL', 'ROI', 'Remain'],
    colWidths: [16, 9, 13, 13, 13, 13, 13, 11, 12],
    wordWrap: true
  });
  for (const x of tokens.slice(0, limit)) {
    t.push([
      x.tokenSymbol || x.tokenMint.slice(0, 8),
      `${x.buysCount}/${x.sellsCount}`,
      usd(x.totalBuyUsd),
      usd(x.totalSellUsd),
      fmtPnL(x.realizedPnlUsd),
      fmtPnL(x.unrealizedPnlUsd),
      fmtPnL(x.totalPnlUsd),
      fmtPct(x.roiPct),
      fmtN(x.remainingAmount, 4)
    ]);
  }
  return t.toString();
}

export function renderWalletReport(report: WalletReport, detailLimit = 25): string {
  const parts: string[] = [];
  parts.push(chalk.bold(`\nWallet: ${report.wallet}`));
  parts.push(`Generated: ${report.generatedAt}`);
  parts.push(`Trade events: ${report.tradeCount}`);
  for (const w of report.warnings) parts.push(chalk.yellow(`Warning: ${w}`));

  if (report.firstBuy) {
    parts.push('\n' + chalk.bold.cyan('METHOD 1 — FIRST BUY QUALITY'));
    parts.push(renderStats(report.firstBuy.stats));
    parts.push(renderFirstBuyTokens(report.firstBuy.tokens, detailLimit));
  }
  if (report.actual) {
    parts.push('\n' + chalk.bold.cyan('METHOD 2 — ACTUAL DCA / SWING / SCALP PNL'));
    parts.push(renderStats(report.actual.stats));
    parts.push(renderActualTokens(report.actual.tokens, detailLimit));
  }
  return parts.join('\n');
}

export function renderLeaderboard(reports: WalletReport[]): string {
  const t = new Table({
    head: ['Rank', 'Wallet', 'Score Actual', 'Score FirstBuy', 'WR Actual', 'PF Actual', 'ROI Actual', 'PnL Actual', 'Tokens'],
    colWidths: [6, 18, 13, 14, 11, 10, 12, 14, 8],
    wordWrap: true
  });
  const rows = reports
    .map(r => ({
      wallet: r.wallet,
      actual: r.actual?.stats,
      first: r.firstBuy?.stats,
      sortScore: r.actual?.stats.score ?? r.firstBuy?.stats.score ?? 0
    }))
    .sort((a, b) => b.sortScore - a.sortScore);

  rows.forEach((r, idx) => {
    t.push([
      idx + 1,
      r.wallet.slice(0, 14),
      r.actual ? fmtN(r.actual.score, 1) : '-',
      r.first ? fmtN(r.first.score, 1) : '-',
      r.actual ? fmtPct(r.actual.winRatePct) : '-',
      r.actual ? fmtN(r.actual.profitFactor, 2) : '-',
      r.actual ? fmtPct(r.actual.roiTotalPct) : '-',
      r.actual ? fmtPnL(r.actual.netPnlUsd) : '-',
      r.actual?.tokens ?? r.first?.tokens ?? 0
    ]);
  });
  return t.toString();
}
