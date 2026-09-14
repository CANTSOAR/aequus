"use client";

import { useQuery } from "@tanstack/react-query";
import type { Address } from "viem";
import { apiGet, normalizeList } from "@/lib/api";
import { formatPrice, formatWadUsd, shortAddress } from "@/lib/format";

/** Safe string → bigint (indexer returns big integers as decimal strings). */
function big(v: unknown): bigint | undefined {
  if (v === undefined || v === null || v === "") return undefined;
  try {
    return BigInt(String(v));
  } catch {
    return undefined;
  }
}

function timeAgo(iso: unknown): string {
  if (!iso) return "—";
  const t = new Date(String(iso)).getTime();
  if (Number.isNaN(t)) return "—";
  const s = Math.max(0, Math.floor((Date.now() - t) / 1000));
  if (s < 60) return `${s}s ago`;
  if (s < 3600) return `${Math.floor(s / 60)}m ago`;
  if (s < 86400) return `${Math.floor(s / 3600)}h ago`;
  return `${Math.floor(s / 86400)}d ago`;
}

const KIND_LABEL: Record<string, string> = {
  open: "Open",
  close: "Close",
  liquidation: "Liquidated",
  deposit: "Deposit",
  withdraw: "Withdraw",
};

/** Recent on-chain activity from the backend indexer. Renders a soft empty
 *  state when the API is offline — live market state still comes from chain. */
export function TradesHistory({ market }: { market: Address }) {
  const query = useQuery({
    queryKey: ["trades", market],
    queryFn: () => apiGet<unknown>(`/markets/${market}/trades`),
    refetchInterval: 12_000,
  });

  const trades = query.data === null ? null : normalizeList(query.data);

  return (
    <section className="panel">
      <div className="panel-head">
        <h2 className="panel-title">Recent activity</h2>
        {trades && trades.length > 0 && (
          <span className="text-xs text-ink-500">{trades.length} events</span>
        )}
      </div>
      <div className="panel-body">
        {query.isLoading ? (
          <p className="help">Loading…</p>
        ) : trades === null ? (
          <p className="help">
            Activity feed unavailable — the Aequus indexer is offline. Live
            prices and positions still read straight from the chain.
          </p>
        ) : trades.length === 0 ? (
          <p className="help">No trades yet. Be the first to open a position.</p>
        ) : (
          <div className="-mx-2 overflow-x-auto">
            <table className="w-full text-sm">
              <thead>
                <tr className="text-left text-ink-500">
                  <th className="px-2 py-2 text-[11px] font-semibold uppercase tracking-wider">
                    Action
                  </th>
                  <th className="px-2 py-2 text-right text-[11px] font-semibold uppercase tracking-wider">
                    Price
                  </th>
                  <th className="px-2 py-2 text-right text-[11px] font-semibold uppercase tracking-wider">
                    Size
                  </th>
                  <th className="px-2 py-2 text-right text-[11px] font-semibold uppercase tracking-wider">
                    Trader
                  </th>
                  <th className="px-2 py-2 text-right text-[11px] font-semibold uppercase tracking-wider">
                    When
                  </th>
                </tr>
              </thead>
              <tbody>
                {trades.slice(0, 20).map((t, i) => {
                  const row = t as Record<string, unknown>;
                  const kind = String(row.kind ?? "");
                  const isLong = row.is_long;
                  const price = big(row.price_wad);
                  const notional = big(row.notional_wad);
                  const pnl = big(row.pnl_wad);
                  const sideLabel =
                    isLong === true ? "long" : isLong === false ? "short" : null;
                  return (
                    <tr
                      key={i}
                      className="border-t border-ink-800/70 last:border-b-0"
                    >
                      <td className="px-2 py-2.5">
                        <span className="font-medium text-ink-100">
                          {KIND_LABEL[kind] ?? kind}
                        </span>
                        {sideLabel && (
                          <span
                            className={`ml-1.5 text-xs ${sideLabel === "long" ? "text-long" : "text-short"}`}
                          >
                            {sideLabel}
                          </span>
                        )}
                        {kind === "close" && pnl !== undefined && (
                          <span
                            className={`num ml-1.5 text-xs ${pnl >= 0n ? "text-long" : "text-short"}`}
                          >
                            {pnl >= 0n ? "+" : ""}
                            {formatWadUsd(pnl)}
                          </span>
                        )}
                      </td>
                      <td className="num px-2 py-2.5 text-right text-ink-100">
                        {price !== undefined ? formatPrice(price) : "—"}
                      </td>
                      <td className="num px-2 py-2.5 text-right text-ink-300">
                        {notional !== undefined
                          ? `${formatWadUsd(notional)}`
                          : "—"}
                      </td>
                      <td className="num px-2 py-2.5 text-right text-ink-400">
                        {shortAddress(String(row.trader ?? ""))}
                      </td>
                      <td className="px-2 py-2.5 text-right text-xs text-ink-500">
                        {timeAgo(row.created_at)}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </div>
    </section>
  );
}
