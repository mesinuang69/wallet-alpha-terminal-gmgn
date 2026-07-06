import { DEFAULT_STABLE_MINTS, SOL_MINT } from '../constants.js';
import { HeliusRawTransaction, HeliusTokenAmount } from '../providers/helius.js';
import { PriceProvider, TradeEvent } from '../types.js';

function rawToUi(t?: HeliusTokenAmount): number {
  const raw = t?.rawTokenAmount?.tokenAmount;
  const decimals = t?.rawTokenAmount?.decimals ?? 0;
  if (!raw) return 0;
  return Number(raw) / 10 ** decimals;
}

function lamportsToSol(n?: string | number): number {
  if (n === undefined || n === null || n === '') return 0;
  return Number(n) / 1_000_000_000;
}

function isWalletAccount(v: string | undefined, wallet: string): boolean {
  return !!v && v === wallet;
}

function isQuoteMint(mint: string | undefined, extraQuoteMints: Set<string>): boolean {
  if (!mint) return false;
  return mint === SOL_MINT || DEFAULT_STABLE_MINTS.has(mint) || extraQuoteMints.has(mint);
}

async function usdValueForQuote(
  mint: string,
  amount: number,
  timestamp: number,
  priceProvider?: PriceProvider
): Promise<number | undefined> {
  if (DEFAULT_STABLE_MINTS.has(mint)) return amount;
  if (mint === SOL_MINT && priceProvider) {
    const sol = await priceProvider.getHistoricalPriceUsd(SOL_MINT, timestamp);
    return sol === undefined ? undefined : sol * amount;
  }
  if (priceProvider) {
    const px = await priceProvider.getHistoricalPriceUsd(mint, timestamp);
    return px === undefined ? undefined : px * amount;
  }
  return undefined;
}

export interface NormalizeOptions {
  wallet: string;
  chain?: 'solana';
  priceProvider?: PriceProvider;
  quoteMints?: string[];
  minQuoteUsd?: number;
}

export async function normalizeHeliusSwaps(txs: HeliusRawTransaction[], opts: NormalizeOptions): Promise<TradeEvent[]> {
  const wallet = opts.wallet;
  const quoteMints = new Set(opts.quoteMints ?? []);
  const out: TradeEvent[] = [];

  for (const tx of txs) {
    const swap = tx.events?.swap;
    const timestamp = tx.timestamp ?? 0;
    if (!swap || !timestamp) continue;

    const tokenInputs = (swap.tokenInputs ?? []).filter(t => isWalletAccount(t.userAccount, wallet));
    const tokenOutputs = (swap.tokenOutputs ?? []).filter(t => isWalletAccount(t.userAccount, wallet));
    const nativeIn = isWalletAccount(swap.nativeInput?.account, wallet) ? lamportsToSol(swap.nativeInput?.amount) : 0;
    const nativeOut = isWalletAccount(swap.nativeOutput?.account, wallet) ? lamportsToSol(swap.nativeOutput?.amount) : 0;

    const quoteTokenInput = tokenInputs.find(t => isQuoteMint(t.mint, quoteMints));
    const quoteTokenOutput = tokenOutputs.find(t => isQuoteMint(t.mint, quoteMints));
    const riskTokenInput = tokenInputs.find(t => t.mint && !isQuoteMint(t.mint, quoteMints));
    const riskTokenOutput = tokenOutputs.find(t => t.mint && !isQuoteMint(t.mint, quoteMints));

    // BUY: wallet spends SOL/stable/quote and receives target token.
    if (riskTokenOutput?.mint && (nativeIn > 0 || quoteTokenInput?.mint)) {
      const tokenAmount = rawToUi(riskTokenOutput);
      if (tokenAmount <= 0) continue;
      let quoteAmountUsd: number | undefined;
      let quoteMint = SOL_MINT;
      let quoteSymbol = 'SOL';

      if (nativeIn > 0) {
        quoteAmountUsd = await usdValueForQuote(SOL_MINT, nativeIn, timestamp, opts.priceProvider);
      } else if (quoteTokenInput?.mint) {
        quoteMint = quoteTokenInput.mint;
        quoteSymbol = DEFAULT_STABLE_MINTS.has(quoteMint) ? 'USD-STABLE' : undefined as unknown as string;
        quoteAmountUsd = await usdValueForQuote(quoteTokenInput.mint, rawToUi(quoteTokenInput), timestamp, opts.priceProvider);
      }

      if (quoteAmountUsd === undefined && opts.priceProvider) {
        const px = await opts.priceProvider.getHistoricalPriceUsd(riskTokenOutput.mint, timestamp);
        if (px !== undefined) quoteAmountUsd = px * tokenAmount;
      }
      if (quoteAmountUsd === undefined || quoteAmountUsd < (opts.minQuoteUsd ?? 0)) continue;

      out.push({
        wallet,
        signature: tx.signature,
        timestamp,
        isoTime: new Date(timestamp * 1000).toISOString(),
        chain: 'solana',
        side: 'BUY',
        tokenMint: riskTokenOutput.mint,
        tokenAmount,
        priceUsd: quoteAmountUsd / tokenAmount,
        quoteAmountUsd,
        quoteMint,
        quoteSymbol,
        source: tx.source ?? 'HELIUS',
        dex: tx.source,
        raw: tx
      });
      continue;
    }

    // SELL: wallet spends target token and receives SOL/stable/quote.
    if (riskTokenInput?.mint && (nativeOut > 0 || quoteTokenOutput?.mint)) {
      const tokenAmount = rawToUi(riskTokenInput);
      if (tokenAmount <= 0) continue;
      let quoteAmountUsd: number | undefined;
      let quoteMint = SOL_MINT;
      let quoteSymbol = 'SOL';

      if (nativeOut > 0) {
        quoteAmountUsd = await usdValueForQuote(SOL_MINT, nativeOut, timestamp, opts.priceProvider);
      } else if (quoteTokenOutput?.mint) {
        quoteMint = quoteTokenOutput.mint;
        quoteSymbol = DEFAULT_STABLE_MINTS.has(quoteMint) ? 'USD-STABLE' : undefined as unknown as string;
        quoteAmountUsd = await usdValueForQuote(quoteTokenOutput.mint, rawToUi(quoteTokenOutput), timestamp, opts.priceProvider);
      }

      if (quoteAmountUsd === undefined && opts.priceProvider) {
        const px = await opts.priceProvider.getHistoricalPriceUsd(riskTokenInput.mint, timestamp);
        if (px !== undefined) quoteAmountUsd = px * tokenAmount;
      }
      if (quoteAmountUsd === undefined || quoteAmountUsd < (opts.minQuoteUsd ?? 0)) continue;

      out.push({
        wallet,
        signature: tx.signature,
        timestamp,
        isoTime: new Date(timestamp * 1000).toISOString(),
        chain: 'solana',
        side: 'SELL',
        tokenMint: riskTokenInput.mint,
        tokenAmount,
        priceUsd: quoteAmountUsd / tokenAmount,
        quoteAmountUsd,
        quoteMint,
        quoteSymbol,
        source: tx.source ?? 'HELIUS',
        dex: tx.source,
        raw: tx
      });
    }
  }

  return out.sort((a, b) => a.timestamp - b.timestamp);
}
