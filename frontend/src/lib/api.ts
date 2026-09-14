import { API_URL } from "./deployment";

/**
 * Fetch from the Aequus backend. The backend is optional — any network
 * failure or non-2xx response resolves to null so callers can fall back to
 * chain reads (or an empty state) without try/catch noise.
 */
export async function apiGet<T>(path: string): Promise<T | null> {
  try {
    const res = await fetch(`${API_URL}${path}`, {
      credentials: "include",
      signal: AbortSignal.timeout(5000),
    });
    if (!res.ok) return null;
    return (await res.json()) as T;
  } catch {
    return null;
  }
}

export async function apiPost<T>(path: string, body: unknown): Promise<T | null> {
  try {
    const res = await fetch(`${API_URL}${path}`, {
      method: "POST",
      credentials: "include",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(8000),
    });
    if (!res.ok) return null;
    const text = await res.text();
    try {
      return JSON.parse(text) as T;
    } catch {
      return text as unknown as T;
    }
  } catch {
    return null;
  }
}

/** A trade row from GET /markets/{address}/trades — fields are best-effort. */
export interface ApiTrade {
  trader?: string;
  isLong?: boolean;
  side?: string;
  notional?: string | number;
  margin?: string | number;
  price?: string | number;
  timestamp?: string | number;
  txHash?: string;
  [key: string]: unknown;
}

export function normalizeList(data: unknown): Record<string, unknown>[] {
  if (Array.isArray(data)) return data as Record<string, unknown>[];
  if (data && typeof data === "object") {
    for (const key of ["items", "results", "data", "markets", "trades", "challenges", "rounds", "pending"]) {
      const v = (data as Record<string, unknown>)[key];
      if (Array.isArray(v)) return v as Record<string, unknown>[];
    }
  }
  return [];
}
