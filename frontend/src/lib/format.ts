import { formatUnits, parseUnits } from "viem";

export const WAD = 10n ** 18n;
export const USDC_DECIMALS = 6;
export const LEVERAGE_ONE_X_BPS = 10_000;
export const LEVERAGE_MAX_BPS = 50_000;

/** Format an 18-decimal wad price with 2–4 significant decimals. */
export function formatPrice(wad: bigint | undefined | null): string {
  if (wad === undefined || wad === null) return "—";
  const n = Number(formatUnits(wad, 18));
  if (!Number.isFinite(n)) return formatUnits(wad, 18);
  if (n === 0) return "0.00";
  const abs = Math.abs(n);
  if (abs >= 100)
    return n.toLocaleString("en-US", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 2,
    });
  if (abs >= 1)
    return n.toLocaleString("en-US", {
      minimumFractionDigits: 2,
      maximumFractionDigits: 4,
    });
  return n.toLocaleString("en-US", {
    minimumSignificantDigits: 2,
    maximumSignificantDigits: 4,
  });
}

/** Format a 6-decimal USDC amount, default 2 decimal places. */
export function formatUsdc(
  amount: bigint | undefined | null,
  maxDecimals = 2,
): string {
  if (amount === undefined || amount === null) return "—";
  const n = Number(formatUnits(amount, USDC_DECIMALS));
  return n.toLocaleString("en-US", {
    minimumFractionDigits: Math.min(2, maxDecimals),
    maximumFractionDigits: maxDecimals,
  });
}

/** Format an 18-decimal wad as a tUSDC amount (e.g. PnL / notional). */
export function formatWadUsd(
  wad: bigint | undefined | null,
  maxDecimals = 2,
): string {
  if (wad === undefined || wad === null) return "—";
  const n = Number(formatUnits(wad, 18));
  return n.toLocaleString("en-US", {
    minimumFractionDigits: 2,
    maximumFractionDigits: maxDecimals,
  });
}

/** Parse a user-typed tUSDC amount into 6-decimal units. null if invalid. */
export function parseUsdc(input: string): bigint | null {
  const s = input.trim().replace(/,/g, "");
  if (!/^\d*\.?\d*$/.test(s) || s === "" || s === ".") return null;
  try {
    return parseUnits(s, USDC_DECIMALS);
  } catch {
    return null;
  }
}

/** Parse a user-typed price into an 18-decimal wad. null if invalid. */
export function parseWad(input: string): bigint | null {
  const s = input.trim().replace(/,/g, "");
  if (!/^\d*\.?\d*$/.test(s) || s === "" || s === ".") return null;
  try {
    return parseUnits(s, 18);
  } catch {
    return null;
  }
}

export function shortAddress(addr: string | undefined): string {
  if (!addr) return "—";
  return `${addr.slice(0, 6)}…${addr.slice(-4)}`;
}

/** "2d 4h", "1h 02m", "4m 09s", "32s" */
export function formatDuration(totalSeconds: number): string {
  const s = Math.max(0, Math.floor(totalSeconds));
  const d = Math.floor(s / 86400);
  const h = Math.floor((s % 86400) / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  if (d > 0) return `${d}d ${h}h`;
  if (h > 0) return `${h}h ${String(m).padStart(2, "0")}m`;
  if (m > 0) return `${m}m ${String(sec).padStart(2, "0")}s`;
  return `${sec}s`;
}

export function formatLeverage(bps: number): string {
  return `${(bps / LEVERAGE_ONE_X_BPS).toFixed(1).replace(/\.0$/, "")}x`;
}

export function formatTimestamp(ts: bigint | number | undefined): string {
  if (!ts) return "—";
  return new Date(Number(ts) * 1000).toLocaleString("en-US", {
    month: "short",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
  });
}
