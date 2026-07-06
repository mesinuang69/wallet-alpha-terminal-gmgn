export type ChainId = 'solana' | 'base' | 'bsc' | 'ethereum';
export type TradeSide = 'BUY' | 'SELL';
export type AnalysisMode = 'first-buy' | 'actual' | 'both';
export type CostBasisMethod = 'WAC' | 'FIFO';

export interface TradeEvent {
  wallet: string;
  signature: string;
  timestamp: number; // unix seconds
  isoTime?: string;
  chain: ChainId;
  side: TradeSide;
  tokenMint: string;
  tokenSymbol?: string;
  tokenAmount: number;
  priceUsd: number;
  quoteAmountUsd: number;
  quoteMint?: string;
  quoteSymbol?: string;
  source?: string;
  dex?: string;
  raw?: unknown;
}

export interface WalletAnalysisConfig {
  wallet: string;
  chain: ChainId;
  from?: number;
  to?: number;
  mode: AnalysisMode;
  costBasis: CostBasisMethod;
  minBuyUsd: number;
  includeUnrealized: boolean;
  currentPriceMode: 'last-trade' | 'birdeye-current' | 'zero';
  firstBuyExitFallback: 'highest-sell-then-highest-later-buy' | 'highest-sell-then-last-buy' | 'highest-sell-only';
}

export interface FirstBuyTokenResult {
  tokenMint: string;
  tokenSymbol?: string;
  firstBuyTime: number;
  firstBuyPriceUsd: number;
  firstBuyAmount: number;
  firstBuyUsd: number;
  exitTime?: number;
  exitPriceUsd: number;
  exitType: 'HIGHEST_SELL' | 'HIGHEST_LATER_BUY' | 'LAST_BUY_FALLBACK' | 'NO_EXIT';
  pnlUsd: number;
  roiPct: number;
  isWin: boolean;
  buysCount: number;
  sellsCount: number;
  txCount: number;
}

export interface ActualTokenResult {
  tokenMint: string;
  tokenSymbol?: string;
  firstTradeTime: number;
  lastTradeTime: number;
  buysCount: number;
  sellsCount: number;
  totalBuyUsd: number;
  totalSellUsd: number;
  realizedPnlUsd: number;
  unrealizedPnlUsd: number;
  totalPnlUsd: number;
  roiPct: number;
  avgEntryPriceUsd: number;
  avgExitPriceUsd?: number;
  remainingAmount: number;
  remainingCostUsd: number;
  isWin: boolean;
  holdSeconds?: number;
  unmatchedSellUsd: number;
}

export interface AggregateStats {
  wallet: string;
  modeName: 'FIRST_BUY_QUALITY' | 'ACTUAL_TRADING_PNL';
  tokens: number;
  closedOrEvaluatedTokens: number;
  wins: number;
  losses: number;
  winRatePct: number;
  grossProfitUsd: number;
  grossLossUsd: number;
  netPnlUsd: number;
  totalBuyUsd: number;
  roiTotalPct: number;
  avgRoiPerTokenPct: number;
  medianRoiPerTokenPct: number;
  evUsdPerToken: number;
  evRoiPctPerToken: number;
  profitFactor: number;
  payoffRatio: number;
  expectancyScore: number;
  consistencyScore: number;
  kellyFraction: number;
  maxDrawdownUsd: number;
  score: number;
}

export interface WalletReport {
  wallet: string;
  generatedAt: string;
  tradeCount: number;
  firstBuy?: {
    stats: AggregateStats;
    tokens: FirstBuyTokenResult[];
  };
  actual?: {
    stats: AggregateStats;
    tokens: ActualTokenResult[];
  };
  warnings: string[];
}

export interface PriceProvider {
  getHistoricalPriceUsd(tokenMint: string, unixTime: number): Promise<number | undefined>;
  getCurrentPriceUsd(tokenMint: string): Promise<number | undefined>;
}
