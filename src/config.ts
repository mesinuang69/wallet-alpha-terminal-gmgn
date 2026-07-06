import 'dotenv/config';
import { ChainId, WalletAnalysisConfig } from './types.js';

export function env(name: string, fallback?: string): string | undefined {
  const v = process.env[name];
  return v === undefined || v === '' ? fallback : v;
}

export function parseDateToUnix(value?: string): number | undefined {
  if (!value) return undefined;
  const ms = Date.parse(value);
  if (Number.isNaN(ms)) throw new Error(`Tanggal tidak valid: ${value}`);
  return Math.floor(ms / 1000);
}

export function defaultAnalysisConfig(input: Partial<WalletAnalysisConfig> & { wallet: string }): WalletAnalysisConfig {
  return {
    wallet: input.wallet,
    chain: input.chain ?? ((env('DEFAULT_CHAIN', 'solana') as ChainId) || 'solana'),
    from: input.from,
    to: input.to,
    mode: input.mode ?? 'both',
    costBasis: input.costBasis ?? 'WAC',
    minBuyUsd: input.minBuyUsd ?? 0,
    includeUnrealized: input.includeUnrealized ?? true,
    currentPriceMode: input.currentPriceMode ?? 'last-trade',
    firstBuyExitFallback: input.firstBuyExitFallback ?? 'highest-sell-then-highest-later-buy'
  };
}
