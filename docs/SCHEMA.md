# Data Schema

## TradeEvent

```ts
interface TradeEvent {
  wallet: string;
  signature: string;
  timestamp: number;
  isoTime?: string;
  chain: 'solana' | 'base' | 'bsc' | 'ethereum';
  side: 'BUY' | 'SELL';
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
```

## CSV Columns

```csv
wallet,signature,timestamp,chain,side,tokenMint,tokenSymbol,tokenAmount,priceUsd,quoteAmountUsd,quoteMint,quoteSymbol,source,dex
```

## JSON Output

```ts
interface WalletReport {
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
```

## AggregateStats

```ts
interface AggregateStats {
  wallet: string;
  modeName: 'FIRST_BUY_QUALITY' | 'ACTUAL_TRADING_PNL';
  tokens: number;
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
```
