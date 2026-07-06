import { ChainId, TradeEvent } from '../types.js';

const CHAIN_MAP: Record<string, ChainId> = {
  sol: 'solana',
  solana: 'solana',
  base: 'base',
  bsc: 'bsc',
  eth: 'ethereum',
  ethereum: 'ethereum'
};

export interface GmgnActivityNormalizeOptions {
  wallet: string;
  chain?: string;
  minQuoteUsd?: number;
  source?: string;
}

function isObject(v: unknown): v is Record<string, unknown> {
  return Boolean(v && typeof v === 'object' && !Array.isArray(v));
}

function asNumber(v: unknown): number | undefined {
  if (typeof v === 'number' && Number.isFinite(v)) return v;
  if (typeof v === 'string') {
    const cleaned = v.replace(/[$,%x,]/g, '').trim();
    if (!cleaned) return undefined;
    const n = Number(cleaned);
    if (Number.isFinite(n)) return n;
  }
  return undefined;
}

function asString(v: unknown): string | undefined {
  if (typeof v === 'string' && v.trim()) return v.trim();
  if (typeof v === 'number' && Number.isFinite(v)) return String(v);
  return undefined;
}

function getAny(obj: Record<string, unknown>, keys: string[]): unknown {
  for (const key of keys) {
    if (obj[key] !== undefined && obj[key] !== null && obj[key] !== '') return obj[key];
  }
  return undefined;
}

function getNestedString(obj: Record<string, unknown>, paths: string[][]): string | undefined {
  for (const path of paths) {
    let cur: unknown = obj;
    for (const key of path) {
      if (!isObject(cur)) { cur = undefined; break; }
      cur = cur[key];
    }
    const s = asString(cur);
    if (s) return s;
  }
  return undefined;
}

function getNestedNumber(obj: Record<string, unknown>, paths: string[][]): number | undefined {
  for (const path of paths) {
    let cur: unknown = obj;
    for (const key of path) {
      if (!isObject(cur)) { cur = undefined; break; }
      cur = cur[key];
    }
    const n = asNumber(cur);
    if (n !== undefined) return n;
  }
  return undefined;
}

function detectSide(obj: Record<string, unknown>): 'BUY' | 'SELL' | undefined {
  const v = asString(getAny(obj, [
    'side', 'type', 'event_type', 'eventType', 'trade_type', 'tradeType', 'action', 'tx_type', 'txType', 'swap_type', 'swapType', 'is_buy'
  ]));
  if (v) {
    const s = v.toLowerCase();
    if (s === 'true' || s.includes('buy') || s.includes('bought') || s.includes('open')) return 'BUY';
    if (s === 'false' || s.includes('sell') || s.includes('sold') || s.includes('close')) return 'SELL';
  }
  const num = asNumber(getAny(obj, ['side', 'is_buy', 'isBuy', 'buy_sell', 'buySell']));
  if (num !== undefined) {
    if (num === 1) return 'BUY';
    if (num === 2 || num === 0) return 'SELL';
  }
  return undefined;
}

function parseTimestamp(obj: Record<string, unknown>): number | undefined {
  const raw = getAny(obj, [
    'timestamp', 'time', 'block_timestamp', 'blockTimestamp', 'block_time', 'blockTime',
    'created_at', 'createdAt', 'trade_timestamp', 'tradeTimestamp', 'date'
  ]);
  const n = asNumber(raw);
  if (n !== undefined) return n > 1_000_000_000_000 ? Math.floor(n / 1000) : Math.floor(n);
  const s = asString(raw);
  if (s) {
    const ms = Date.parse(s);
    if (!Number.isNaN(ms)) return Math.floor(ms / 1000);
  }
  return undefined;
}

function extractRecords(payload: unknown): Record<string, unknown>[] {
  const seen = new Set<unknown>();
  const out: Record<string, unknown>[] = [];
  const arrayKeys = ['data', 'result', 'list', 'items', 'records', 'rows', 'activities', 'activity', 'history', 'histories', 'transactions', 'txs'];

  function walk(v: unknown, depth: number) {
    if (depth > 6 || !v || seen.has(v)) return;
    if (typeof v === 'object') seen.add(v);
    if (Array.isArray(v)) {
      for (const item of v) walk(item, depth + 1);
      return;
    }
    if (!isObject(v)) return;

    const side = detectSide(v);
    const mint = getTokenMint(v);
    const ts = parseTimestamp(v);
    if (side && mint && ts) out.push(v);

    for (const key of arrayKeys) {
      if (v[key] !== undefined) walk(v[key], depth + 1);
    }
  }

  walk(payload, 0);
  return dedupeObjects(out);
}

function dedupeObjects(xs: Record<string, unknown>[]) {
  const seen = new Set<string>();
  const out: Record<string, unknown>[] = [];
  for (const x of xs) {
    const sig = asString(getAny(x, ['tx_hash', 'txHash', 'hash', 'signature', 'txid', 'transaction_hash'])) ?? '';
    const mint = getTokenMint(x) ?? '';
    const side = detectSide(x) ?? '';
    const ts = parseTimestamp(x) ?? '';
    const key = `${sig}:${mint}:${side}:${ts}`;
    if (seen.has(key)) continue;
    seen.add(key);
    out.push(x);
  }
  return out;
}

function getTokenMint(obj: Record<string, unknown>): string | undefined {
  return getNestedString(obj, [
    ['token', 'address'], ['token', 'token_address'], ['token', 'mint'], ['token', 'ca'],
    ['base_token', 'address'], ['baseToken', 'address'], ['token_info', 'address'], ['tokenInfo', 'address']
  ]) || asString(getAny(obj, [
    'token_address', 'tokenAddress', 'token_mint', 'tokenMint', 'address', 'base_token_address',
    'baseTokenAddress', 'mint', 'ca', 'contract_address', 'contractAddress'
  ]));
}

function getTokenSymbol(obj: Record<string, unknown>): string | undefined {
  return getNestedString(obj, [
    ['token', 'symbol'], ['base_token', 'symbol'], ['baseToken', 'symbol'], ['token_info', 'symbol'], ['tokenInfo', 'symbol']
  ]) || asString(getAny(obj, ['token_symbol', 'tokenSymbol', 'symbol', 'base_token_symbol', 'baseTokenSymbol']));
}

function getUsd(obj: Record<string, unknown>): number | undefined {
  const n = getNestedNumber(obj, [
    ['quote', 'usd'], ['quote', 'amount_usd'], ['amount', 'usd'], ['value', 'usd'], ['volume', 'usd']
  ]) ?? asNumber(getAny(obj, [
    'amount_usd', 'amountUsd', 'usd_amount', 'usdAmount', 'quote_amount_usd', 'quoteAmountUsd',
    'quote_usd', 'quoteUsd', 'value_usd', 'valueUsd', 'volume_usd', 'volumeUsd', 'cost',
    'total_cost', 'totalCost', 'usd_value', 'usdValue', 'realized_profit_cost'
  ]));
  return n !== undefined ? Math.abs(n) : undefined;
}

function getTokenAmount(obj: Record<string, unknown>): number | undefined {
  const n = getNestedNumber(obj, [
    ['token', 'amount'], ['base_token', 'amount'], ['baseToken', 'amount'], ['amount', 'token']
  ]) ?? asNumber(getAny(obj, [
    'token_amount', 'tokenAmount', 'base_amount', 'baseAmount', 'amount', 'qty', 'quantity', 'balance_amount', 'balanceAmount'
  ]));
  return n !== undefined ? Math.abs(n) : undefined;
}

function getPrice(obj: Record<string, unknown>): number | undefined {
  const n = getNestedNumber(obj, [
    ['price', 'usd'], ['token', 'price_usd'], ['token', 'priceUsd'], ['base_token', 'price_usd'], ['token_info', 'price']
  ]) ?? asNumber(getAny(obj, [
    'price_usd', 'priceUsd', 'price', 'token_price_usd', 'tokenPriceUsd', 'avg_price', 'avgPrice'
  ]));
  return n !== undefined ? Math.abs(n) : undefined;
}

export function normalizeGmgnPortfolioActivity(payloads: unknown | unknown[], opts: GmgnActivityNormalizeOptions): TradeEvent[] {
  const chain = CHAIN_MAP[(opts.chain ?? 'sol').toLowerCase()] ?? 'solana';
  const source = opts.source ?? 'GMGN';
  const records = Array.isArray(payloads) ? payloads.flatMap(extractRecords) : extractRecords(payloads);
  const out: TradeEvent[] = [];

  for (const r of records) {
    const side = detectSide(r);
    const timestamp = parseTimestamp(r);
    const tokenMint = getTokenMint(r);
    const tokenAmount = getTokenAmount(r);
    const usd = getUsd(r);
    const price = getPrice(r) ?? (usd !== undefined && tokenAmount ? usd / tokenAmount : undefined);

    if (!side || !timestamp || !tokenMint || !tokenAmount || tokenAmount <= 0) continue;
    if (usd === undefined && price === undefined) continue;
    const quoteAmountUsd = usd ?? price! * tokenAmount;
    if (quoteAmountUsd < (opts.minQuoteUsd ?? 0)) continue;

    out.push({
      wallet: opts.wallet,
      signature: asString(getAny(r, ['signature', 'tx_hash', 'txHash', 'hash', 'txid', 'transaction_hash'])) ?? `${source}-${tokenMint}-${timestamp}-${side}-${out.length}`,
      timestamp,
      isoTime: new Date(timestamp * 1000).toISOString(),
      chain,
      side,
      tokenMint,
      tokenSymbol: getTokenSymbol(r),
      tokenAmount,
      priceUsd: price ?? quoteAmountUsd / tokenAmount,
      quoteAmountUsd,
      quoteMint: asString(getAny(r, ['quote_token_address', 'quoteTokenAddress', 'quote_mint', 'quoteMint'])),
      quoteSymbol: asString(getAny(r, ['quote_symbol', 'quoteSymbol'])) ?? 'USD',
      source,
      dex: asString(getAny(r, ['dex', 'exchange', 'source', 'platform'])),
      raw: r
    });
  }

  return out.sort((a, b) => a.timestamp - b.timestamp);
}

export function extractGmgnSummary(statsPayload: unknown, holdingsPayload?: unknown): Record<string, unknown> {
  return {
    stats: pickSummary(statsPayload, ['winrate', 'realized_profit', 'pnl', 'buy_count', 'sell_count', 'total_cost', 'period']),
    holdings: pickHoldingsSummary(holdingsPayload)
  };
}

function pickSummary(payload: unknown, keys: string[]): unknown {
  if (Array.isArray(payload)) return payload.map(x => pickSummary(x, keys));
  if (!isObject(payload)) return payload;
  const obj = findObjectWithAnyKey(payload, keys) ?? payload;
  const out: Record<string, unknown> = {};
  for (const k of keys) if (obj[k] !== undefined) out[k] = obj[k];
  return Object.keys(out).length ? out : payload;
}

function findObjectWithAnyKey(payload: unknown, keys: string[], depth = 0): Record<string, unknown> | undefined {
  if (depth > 5 || !isObject(payload)) return undefined;
  if (keys.some(k => payload[k] !== undefined)) return payload;
  for (const v of Object.values(payload)) {
    const found = findObjectWithAnyKey(v, keys, depth + 1);
    if (found) return found;
  }
  return undefined;
}

function pickHoldingsSummary(payload: unknown): unknown {
  const records = extractHoldingRecords(payload).slice(0, 10).map(h => ({
    token: getTokenSymbol(h) ?? getTokenMint(h),
    usd_value: asNumber(getAny(h, ['usd_value', 'usdValue', 'value_usd', 'valueUsd'])),
    cost: asNumber(getAny(h, ['cost', 'history_bought_cost', 'historyBoughtCost'])),
    unrealized_profit: asNumber(getAny(h, ['unrealized_profit', 'unrealizedProfit'])),
    profit_change: asNumber(getAny(h, ['profit_change', 'profitChange']))
  }));
  return records;
}

function extractHoldingRecords(payload: unknown): Record<string, unknown>[] {
  const out: Record<string, unknown>[] = [];
  function walk(v: unknown, depth: number) {
    if (depth > 5) return;
    if (Array.isArray(v)) {
      for (const item of v) walk(item, depth + 1);
      return;
    }
    if (!isObject(v)) return;
    const mint = getTokenMint(v);
    if (mint) out.push(v);
    for (const key of ['data', 'result', 'list', 'items', 'records', 'holdings']) {
      if (v[key] !== undefined) walk(v[key], depth + 1);
    }
  }
  walk(payload, 0);
  return out;
}
