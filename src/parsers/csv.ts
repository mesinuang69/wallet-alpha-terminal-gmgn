import { readFile } from 'node:fs/promises';
import { TradeEvent, ChainId, TradeSide } from '../types.js';

function splitCsvLine(line: string): string[] {
  const out: string[] = [];
  let cur = '';
  let inQuotes = false;
  for (let i = 0; i < line.length; i++) {
    const ch = line[i];
    const next = line[i + 1];
    if (ch === '"' && inQuotes && next === '"') {
      cur += '"';
      i++;
    } else if (ch === '"') {
      inQuotes = !inQuotes;
    } else if (ch === ',' && !inQuotes) {
      out.push(cur.trim());
      cur = '';
    } else {
      cur += ch;
    }
  }
  out.push(cur.trim());
  return out;
}

function parseTimestamp(value: string): number {
  if (!value) throw new Error('timestamp kosong');
  if (/^\d+$/.test(value)) {
    const n = Number(value);
    return n > 10_000_000_000 ? Math.floor(n / 1000) : n;
  }
  const ms = Date.parse(value);
  if (Number.isNaN(ms)) throw new Error(`timestamp tidak valid: ${value}`);
  return Math.floor(ms / 1000);
}

function requireField(row: Record<string, string>, key: string): string {
  const v = row[key];
  if (v === undefined || v === '') throw new Error(`CSV field wajib hilang: ${key}`);
  return v;
}

function optionalNumber(row: Record<string, string>, key: string): number | undefined {
  const v = row[key];
  if (v === undefined || v === '') return undefined;
  const n = Number(v);
  return Number.isFinite(n) ? n : undefined;
}

export async function parseTradesCsv(path: string): Promise<TradeEvent[]> {
  const raw = await readFile(path, 'utf8');
  const lines = raw.split(/\r?\n/).filter(l => l.trim() && !l.trim().startsWith('#'));
  if (lines.length < 2) return [];
  const header = splitCsvLine(lines[0]).map(h => h.trim());
  const events: TradeEvent[] = [];

  for (let i = 1; i < lines.length; i++) {
    const cols = splitCsvLine(lines[i]);
    const row: Record<string, string> = {};
    header.forEach((h, idx) => (row[h] = cols[idx] ?? ''));

    const tokenAmount = Number(requireField(row, 'tokenAmount'));
    let priceUsd = optionalNumber(row, 'priceUsd');
    let quoteAmountUsd = optionalNumber(row, 'quoteAmountUsd');
    if (priceUsd === undefined && quoteAmountUsd !== undefined && tokenAmount !== 0) {
      priceUsd = quoteAmountUsd / tokenAmount;
    }
    if (quoteAmountUsd === undefined && priceUsd !== undefined) {
      quoteAmountUsd = priceUsd * tokenAmount;
    }
    if (priceUsd === undefined || quoteAmountUsd === undefined) {
      throw new Error(`CSV baris ${i + 1}: wajib isi priceUsd atau quoteAmountUsd`);
    }

    const side = requireField(row, 'side').toUpperCase() as TradeSide;
    if (side !== 'BUY' && side !== 'SELL') throw new Error(`CSV baris ${i + 1}: side harus BUY/SELL`);

    const timestamp = parseTimestamp(requireField(row, 'timestamp'));
    events.push({
      wallet: requireField(row, 'wallet'),
      signature: row.signature || `csv-${i}`,
      timestamp,
      isoTime: new Date(timestamp * 1000).toISOString(),
      chain: (row.chain || 'solana') as ChainId,
      side,
      tokenMint: requireField(row, 'tokenMint'),
      tokenSymbol: row.tokenSymbol || undefined,
      tokenAmount,
      priceUsd,
      quoteAmountUsd,
      quoteMint: row.quoteMint || undefined,
      quoteSymbol: row.quoteSymbol || undefined,
      source: row.source || 'csv',
      dex: row.dex || undefined
    });
  }

  return events.sort((a, b) => a.timestamp - b.timestamp);
}
