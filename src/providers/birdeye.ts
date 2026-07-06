import { PriceProvider } from '../types.js';
import { httpJson } from '../utils/http.js';

interface BirdeyePriceResponse {
  success?: boolean;
  data?: {
    value?: number;
    price?: number;
  };
}

export class BirdeyeProvider implements PriceProvider {
  private cache = new Map<string, number | undefined>();

  constructor(private readonly apiKey: string, private readonly chain = 'solana') {}

  async getHistoricalPriceUsd(tokenMint: string, unixTime: number): Promise<number | undefined> {
    const bucket = Math.floor(unixTime / 60) * 60;
    const key = `hist:${this.chain}:${tokenMint}:${bucket}`;
    if (this.cache.has(key)) return this.cache.get(key);
    const url = new URL('https://public-api.birdeye.so/defi/historical_price_unix');
    url.searchParams.set('address', tokenMint);
    url.searchParams.set('unixtime', String(unixTime));
    url.searchParams.set('ui_amount_mode', 'scaled');
    const json = await httpJson<BirdeyePriceResponse>(url.toString(), {
      headers: {
        'X-API-KEY': this.apiKey,
        'x-chain': this.chain,
        accept: 'application/json'
      }
    });
    const value = json.data?.value ?? json.data?.price;
    const result = Number.isFinite(value) ? Number(value) : undefined;
    this.cache.set(key, result);
    return result;
  }

  async getCurrentPriceUsd(tokenMint: string): Promise<number | undefined> {
    const key = `current:${this.chain}:${tokenMint}`;
    if (this.cache.has(key)) return this.cache.get(key);
    const url = new URL('https://public-api.birdeye.so/defi/price');
    url.searchParams.set('address', tokenMint);
    url.searchParams.set('include_liquidity', 'true');
    url.searchParams.set('ui_amount_mode', 'scaled');
    const json = await httpJson<BirdeyePriceResponse>(url.toString(), {
      headers: {
        'X-API-KEY': this.apiKey,
        'x-chain': this.chain,
        accept: 'application/json'
      }
    });
    const value = json.data?.value ?? json.data?.price;
    const result = Number.isFinite(value) ? Number(value) : undefined;
    this.cache.set(key, result);
    return result;
  }
}
