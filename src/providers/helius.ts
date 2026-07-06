import { httpJson } from '../utils/http.js';

export interface HeliusRawTransaction {
  description?: string;
  fee?: number;
  feePayer?: string;
  signature: string;
  slot?: number;
  timestamp?: number;
  source?: string;
  type?: string;
  transactionError?: unknown;
  nativeTransfers?: Array<{ fromUserAccount?: string; toUserAccount?: string; amount?: number | string }>;
  tokenTransfers?: Array<{
    fromUserAccount?: string;
    toUserAccount?: string;
    tokenAmount?: number;
    mint?: string;
  }>;
  events?: {
    swap?: {
      nativeInput?: { account?: string; amount?: string | number };
      nativeOutput?: { account?: string; amount?: string | number };
      tokenInputs?: HeliusTokenAmount[];
      tokenOutputs?: HeliusTokenAmount[];
      tokenFees?: HeliusTokenAmount[];
      nativeFees?: Array<{ account?: string; amount?: string | number }>;
      innerSwaps?: Array<{
        tokenInputs?: Array<{ fromUserAccount?: string; toUserAccount?: string; tokenAmount?: number; mint?: string }>;
        tokenOutputs?: Array<{ fromUserAccount?: string; toUserAccount?: string; tokenAmount?: number; mint?: string }>;
        programInfo?: { source?: string; programName?: string; instructionName?: string };
      }>;
    };
  };
}

export interface HeliusTokenAmount {
  userAccount?: string;
  tokenAccount?: string;
  mint?: string;
  rawTokenAmount?: {
    tokenAmount?: string;
    decimals?: number;
  };
}

export interface HeliusFetchParams {
  address: string;
  from?: number;
  to?: number;
  limit?: number;
  maxPages?: number;
  type?: string;
  source?: string;
}

export class HeliusProvider {
  constructor(private readonly apiKey: string, private readonly baseUrl = 'https://mainnet.helius-rpc.com') {}

  async fetchEnhancedTransactions(params: HeliusFetchParams): Promise<HeliusRawTransaction[]> {
    const out: HeliusRawTransaction[] = [];
    let before: string | undefined;
    const limit = Math.min(params.limit ?? 100, 100);
    const maxPages = params.maxPages ?? 20;

    for (let page = 0; page < maxPages; page++) {
      const url = new URL(`${this.baseUrl}/v0/addresses/${params.address}/transactions`);
      url.searchParams.set('api-key', this.apiKey);
      url.searchParams.set('limit', String(limit));
      url.searchParams.set('commitment', 'finalized');
      url.searchParams.set('token-accounts', 'all');
      if (before) url.searchParams.set('before', before);
      if (params.from) url.searchParams.set('gte-time', String(params.from));
      if (params.to) url.searchParams.set('lte-time', String(params.to));
      if (params.type) url.searchParams.set('type', params.type);
      if (params.source) url.searchParams.set('source', params.source);

      const batch = await httpJson<HeliusRawTransaction[]>(url.toString());
      if (!batch.length) break;
      out.push(...batch.filter(tx => !tx.transactionError));
      before = batch[batch.length - 1]?.signature;
      const oldest = batch[batch.length - 1]?.timestamp;
      if (params.from && oldest && oldest < params.from) break;
      if (batch.length < limit) break;
    }

    return out.sort((a, b) => (a.timestamp ?? 0) - (b.timestamp ?? 0));
  }
}
