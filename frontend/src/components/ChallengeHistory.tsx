"use client";

import { useMemo } from "react";
import type { Address } from "viem";
import { useAccount, useReadContracts } from "wagmi";
import { disputePoolAbi, marketAbi } from "@/abis";
import { useTx } from "@/hooks/useTx";
import { deployment } from "@/lib/deployment";
import { formatPrice, formatUsdc } from "@/lib/format";
import type { ChallengeResult } from "@/lib/types";

const MAX_HISTORY = 20;

interface Props {
  market: Address;
  disputePool: Address | undefined;
  challengeCount: bigint | undefined;
}

/** Past challenges (from challengeResults), plus pool claim/refund actions. */
export function ChallengeHistory({ market, disputePool, challengeCount }: Props) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();

  // Challenge ids are enumerated 0..count inclusive to be robust to either
  // 0- or 1-based numbering; unresolved slots are filtered out below.
  const ids = useMemo(() => {
    const count = Number(challengeCount ?? 0n);
    if (count <= 0) return [] as bigint[];
    const start = Math.max(0, count - MAX_HISTORY);
    const out: bigint[] = [];
    for (let i = count; i >= start; i--) out.push(BigInt(i));
    return out;
  }, [challengeCount]);

  const resultReads = useReadContracts({
    contracts: ids.map(
      (id) =>
        ({
          abi: marketAbi,
          address: market,
          functionName: "challengeResults",
          args: [id],
        }) as const,
    ),
    allowFailure: true,
    query: {
      enabled: deployment.deployed && ids.length > 0,
      refetchInterval: 15_000,
    },
  });

  const depositReads = useReadContracts({
    contracts:
      account && disputePool
        ? ids.map(
            (id) =>
              ({
                abi: disputePoolAbi,
                address: disputePool,
                functionName: "depositsOf",
                args: [id, account],
              }) as const,
          )
        : [],
    allowFailure: true,
    query: {
      enabled:
        deployment.deployed &&
        ids.length > 0 &&
        Boolean(account && disputePool),
      refetchInterval: 15_000,
    },
  });

  const rows = useMemo(() => {
    const out: { result: ChallengeResult; myDeposit: bigint }[] = [];
    ids.forEach((id, i) => {
      const t = resultReads.data?.[i]?.result as
        | readonly [boolean, boolean, boolean, bigint, bigint]
        | undefined;
      if (!t || !t[0]) return; // unresolved or empty slot
      out.push({
        result: {
          id,
          resolved: t[0],
          wasDisputed: t[1],
          challengerWon: t[2],
          resolvedPriceWad: t[3],
          payout: t[4],
        },
        myDeposit: (depositReads.data?.[i]?.result as bigint | undefined) ?? 0n,
      });
    });
    return out;
  }, [ids, resultReads.data, depositReads.data]);

  if (!deployment.deployed) return null;

  return (
    <section className="surface-pad">
      <h2 className="text-sm font-bold uppercase tracking-wider text-ink-300">
        Challenge history
      </h2>
      {rows.length === 0 ? (
        <p className="mt-2 text-sm text-ink-400">No resolved challenges yet.</p>
      ) : (
        <div className="mt-3 overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b border-ink-700 text-left">
                <th className="label py-2 pr-4">#</th>
                <th className="label py-2 pr-4">Outcome</th>
                <th className="label py-2 pr-4 text-right">Resolved price</th>
                <th className="label py-2 pr-4 text-right">Payout</th>
                <th className="label py-2 text-right">Your pool funds</th>
              </tr>
            </thead>
            <tbody>
              {rows.map(({ result: r, myDeposit }) => (
                <tr
                  key={r.id.toString()}
                  className="border-b border-ink-800 last:border-0"
                >
                  <td className="num py-2 pr-4 text-ink-400">
                    {r.id.toString()}
                  </td>
                  <td className="py-2 pr-4">
                    {r.wasDisputed ? (
                      r.challengerWon ? (
                        <span className="text-long">
                          disputed — challenger won
                        </span>
                      ) : (
                        <span className="text-short">
                          disputed — challenger lost
                        </span>
                      )
                    ) : (
                      <span className="text-ink-300">undisputed — accepted</span>
                    )}
                  </td>
                  <td className="num py-2 pr-4 text-right">
                    {formatPrice(r.resolvedPriceWad)}
                  </td>
                  <td className="num py-2 pr-4 text-right text-ink-300">
                    {formatUsdc(r.payout)} tUSDC
                  </td>
                  <td className="py-2 text-right">
                    {myDeposit > 0n && disputePool ? (
                      <span className="inline-flex gap-1.5">
                        <span className="num text-ink-300">
                          {formatUsdc(myDeposit)}
                        </span>
                        <button
                          type="button"
                          className="btn btn-sm"
                          disabled={busy}
                          title="Claim your share of the reward (if the pool's side won)"
                          onClick={async () => {
                            const ok = await send(
                              `Claim pool reward (round ${r.id})`,
                              {
                                abi: disputePoolAbi,
                                address: disputePool,
                                functionName: "claim",
                                args: [r.id],
                              },
                            );
                            if (ok) void depositReads.refetch();
                          }}
                        >
                          Claim
                        </button>
                        <button
                          type="button"
                          className="btn btn-sm"
                          disabled={busy}
                          title="Refund your deposit (if the pool never activated)"
                          onClick={async () => {
                            const ok = await send(
                              `Refund pool deposit (round ${r.id})`,
                              {
                                abi: disputePoolAbi,
                                address: disputePool,
                                functionName: "refund",
                                args: [r.id],
                              },
                            );
                            if (ok) void depositReads.refetch();
                          }}
                        >
                          Refund
                        </button>
                      </span>
                    ) : (
                      <span className="text-ink-500">—</span>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
