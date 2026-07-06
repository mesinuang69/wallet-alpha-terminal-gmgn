import { spawn } from 'node:child_process';
import { access } from 'node:fs/promises';
import { constants as fsConstants } from 'node:fs';

export type GmgnChain = 'sol' | 'bsc' | 'base' | 'eth';

export interface GmgnRunOptions {
  timeoutMs?: number;
  env?: NodeJS.ProcessEnv;
  allowDemoKey?: boolean;
}

export interface GmgnPortfolioActivityParams {
  chain: GmgnChain;
  wallet: string;
  limit?: number;
  type?: Array<'buy' | 'sell'>;
  token?: string;
  cursor?: string;
  raw?: boolean;
}

export interface GmgnPortfolioStatsParams {
  chain: GmgnChain;
  wallets: string[];
  period?: string;
  raw?: boolean;
}

export interface GmgnPortfolioHoldingsParams {
  chain: GmgnChain;
  wallet: string;
  limit?: number;
  sellOut?: boolean;
  raw?: boolean;
}

export interface GmgnMarketSignalParams {
  chain: GmgnChain;
  signalType?: string;
  groups?: string;
  limit?: number;
  raw?: boolean;
}

function hasApiKey(env: NodeJS.ProcessEnv): boolean {
  return Boolean(env.GMGN_API_KEY && env.GMGN_API_KEY.trim());
}

function pushFlag(args: string[], name: string, value: string | number | undefined) {
  if (value === undefined || value === null || value === '') return;
  args.push(name, String(value));
}

export class GmgnCliProvider {
  constructor(private readonly binary = process.env.GMGN_CLI_BIN || 'gmgn-cli') {}

  async assertInstalled(): Promise<void> {
    if (this.binary.includes('/') || this.binary.includes('\\')) {
      await access(this.binary, fsConstants.X_OK);
      return;
    }
    await this.run(['--version'], { timeoutMs: 15_000, allowDemoKey: true });
  }

  async run(args: string[], opts: GmgnRunOptions = {}): Promise<string> {
    const env = { ...process.env, ...(opts.env ?? {}) };
    if (!hasApiKey(env) && opts.allowDemoKey) {
      env.GMGN_API_KEY = 'gmgn_solbscbaseethmonadtron';
    }

    return await new Promise((resolve, reject) => {
      const child = spawn(this.binary, args, {
        env,
        stdio: ['ignore', 'pipe', 'pipe'],
        shell: process.platform === 'win32'
      });

      let stdout = '';
      let stderr = '';
      const timer = setTimeout(() => {
        child.kill('SIGTERM');
        reject(new Error(`gmgn-cli timeout setelah ${opts.timeoutMs ?? 120_000}ms: gmgn-cli ${args.join(' ')}`));
      }, opts.timeoutMs ?? 120_000);

      child.stdout.on('data', d => { stdout += String(d); });
      child.stderr.on('data', d => { stderr += String(d); });
      child.on('error', err => {
        clearTimeout(timer);
        reject(err);
      });
      child.on('close', code => {
        clearTimeout(timer);
        if (code === 0) return resolve(stdout.trim());
        reject(new Error(`gmgn-cli exit ${code}: ${stderr || stdout || '(no output)'}`));
      });
    });
  }

  parseJson<T = unknown>(raw: string): T {
    const text = raw.trim();
    if (!text) throw new Error('gmgn-cli tidak mengembalikan output.');
    try {
      return JSON.parse(text) as T;
    } catch {
      const first = text.indexOf('{');
      const last = text.lastIndexOf('}');
      if (first >= 0 && last > first) return JSON.parse(text.slice(first, last + 1)) as T;
      const a = text.indexOf('[');
      const b = text.lastIndexOf(']');
      if (a >= 0 && b > a) return JSON.parse(text.slice(a, b + 1)) as T;
      throw new Error(`Output gmgn-cli bukan JSON valid. Pakai --raw. Output awal: ${text.slice(0, 300)}`);
    }
  }

  async portfolioActivity(params: GmgnPortfolioActivityParams): Promise<unknown> {
    const args = ['portfolio', 'activity', '--chain', params.chain, '--wallet', params.wallet];
    pushFlag(args, '--limit', params.limit);
    pushFlag(args, '--token', params.token);
    pushFlag(args, '--cursor', params.cursor);
    for (const t of params.type ?? []) args.push('--type', t);
    if (params.raw !== false) args.push('--raw');
    const out = await this.run(args);
    return this.parseJson(out);
  }

  async portfolioActivityPages(params: Omit<GmgnPortfolioActivityParams, 'cursor'> & { maxPages?: number }): Promise<unknown[]> {
    const all: unknown[] = [];
    let cursor: string | undefined;
    const maxPages = Math.max(1, params.maxPages ?? 1);

    for (let i = 0; i < maxPages; i++) {
      const page = await this.portfolioActivity({ ...params, cursor });
      all.push(page);
      cursor = extractNextCursor(page);
      if (!cursor) break;
    }
    return all;
  }

  async portfolioStats(params: GmgnPortfolioStatsParams): Promise<unknown> {
    const args = ['portfolio', 'stats', '--chain', params.chain];
    for (const w of params.wallets) args.push('--wallet', w);
    pushFlag(args, '--period', params.period);
    if (params.raw !== false) args.push('--raw');
    const out = await this.run(args);
    return this.parseJson(out);
  }

  async portfolioHoldings(params: GmgnPortfolioHoldingsParams): Promise<unknown> {
    const args = ['portfolio', 'holdings', '--chain', params.chain, '--wallet', params.wallet];
    pushFlag(args, '--limit', params.limit);
    if (params.sellOut) args.push('--sell-out');
    if (params.raw !== false) args.push('--raw');
    const out = await this.run(args);
    return this.parseJson(out);
  }

  async marketSignal(params: GmgnMarketSignalParams): Promise<unknown> {
    const args = ['market', 'signal', '--chain', params.chain];
    pushFlag(args, '--signal-type', params.signalType);
    pushFlag(args, '--groups', params.groups);
    pushFlag(args, '--limit', params.limit);
    if (params.raw !== false) args.push('--raw');
    const out = await this.run(args);
    return this.parseJson(out);
  }
}

function extractNextCursor(payload: unknown): string | undefined {
  if (!payload || typeof payload !== 'object') return undefined;
  const obj = payload as Record<string, unknown>;
  const keys = ['next', 'cursor', 'next_cursor', 'nextCursor', 'next_page_token', 'nextPageToken'];
  for (const k of keys) {
    const v = obj[k];
    if (typeof v === 'string' && v.trim()) return v;
  }
  for (const k of ['data', 'result', 'meta', 'pagination']) {
    const nested = obj[k];
    const found = extractNextCursor(nested);
    if (found) return found;
  }
  return undefined;
}
