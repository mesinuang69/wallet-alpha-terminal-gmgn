import { httpJson } from '../utils/http.js';

export interface DexScreenerPair {
  chainId?: string;
  dexId?: string;
  pairAddress?: string;
  baseToken?: { address?: string; name?: string; symbol?: string };
  quoteToken?: { address?: string; name?: string; symbol?: string };
  priceUsd?: string;
  priceNative?: string;
  txns?: Record<string, { buys?: number; sells?: number }>;
  volume?: Record<string, number>;
  liquidity?: { usd?: number; base?: number; quote?: number };
  fdv?: number;
  marketCap?: number;
  pairCreatedAt?: number;
}

export class DexScreenerProvider {
  constructor(private readonly baseUrl = 'https://api.dexscreener.com') {}

  async getTokenPairs(chainId: string, tokenMint: string): Promise<DexScreenerPair[]> {
    const url = `${this.baseUrl}/token-pairs/v1/${chainId}/${tokenMint}`;
    const data = await httpJson<DexScreenerPair[] | { pairs?: DexScreenerPair[] }>(url);
    return Array.isArray(data) ? data : data.pairs ?? [];
  }

  async getBestCurrentPriceUsd(chainId: string, tokenMint: string): Promise<number | undefined> {
    const pairs = await this.getTokenPairs(chainId, tokenMint);
    const sorted = pairs
      .filter(p => p.priceUsd && p.liquidity?.usd)
      .sort((a, b) => (b.liquidity?.usd ?? 0) - (a.liquidity?.usd ?? 0));
    const price = sorted[0]?.priceUsd;
    return price ? Number(price) : undefined;
  }
}
