"use client";

import { useMemo } from "react";
import type { Address } from "viem";
import { useReadContract, useReadContracts } from "wagmi";
import { marketAbi, marketFactoryAbi } from "@/abis";
import { deployment } from "@/lib/deployment";
import type { ChallengeStruct } from "@/lib/types";

export interface MarketRow {
  address: Address;
  assetName: string;
  status: number;
  markPrice: bigint;
  tvl: bigint;
  /** current challenge phase: 0 none, 1 open, 2 disputed */
  phase: number;
}

const REFETCH_MS = 12_000;

/**
 * Market list, read straight from the chain: factory.getMarkets() plus a
 * multicall of per-market views. Works with or without the backend.
 */
export function useMarkets() {
  const enabled = deployment.deployed;

  const addressesQuery = useReadContract({
    abi: marketFactoryAbi,
    address: deployment.factory,
    functionName: "getMarkets",
    query: { enabled, refetchInterval: REFETCH_MS },
  });
  const addresses = addressesQuery.data as readonly Address[] | undefined;

  const contracts = useMemo(
    () =>
      (addresses ?? []).flatMap((m) => [
        { abi: marketAbi, address: m, functionName: "assetName" } as const,
        { abi: marketAbi, address: m, functionName: "status" } as const,
        { abi: marketAbi, address: m, functionName: "markPrice" } as const,
        { abi: marketAbi, address: m, functionName: "tvl" } as const,
        {
          abi: marketAbi,
          address: m,
          functionName: "getCurrentChallenge",
        } as const,
      ]),
    [addresses],
  );

  const detailsQuery = useReadContracts({
    contracts,
    allowFailure: true,
    query: {
      enabled: enabled && contracts.length > 0,
      refetchInterval: REFETCH_MS,
    },
  });

  const rows = useMemo<MarketRow[]>(() => {
    if (!addresses || !detailsQuery.data) return [];
    const out: MarketRow[] = [];
    for (let i = 0; i < addresses.length; i++) {
      const chunk = detailsQuery.data.slice(i * 5, i * 5 + 5);
      const challenge = chunk[4]?.result as ChallengeStruct | undefined;
      out.push({
        address: addresses[i],
        assetName: (chunk[0]?.result as string | undefined) ?? "…",
        status: Number((chunk[1]?.result as number | undefined) ?? 0),
        markPrice: (chunk[2]?.result as bigint | undefined) ?? 0n,
        tvl: (chunk[3]?.result as bigint | undefined) ?? 0n,
        phase: Number(challenge?.phase ?? 0),
      });
    }
    return out;
  }, [addresses, detailsQuery.data]);

  return {
    markets: rows,
    isLoading:
      enabled &&
      (addressesQuery.isLoading ||
        (contracts.length > 0 && detailsQuery.isLoading)),
    error: addressesQuery.error ?? detailsQuery.error ?? null,
    refetch: () => {
      void addressesQuery.refetch();
      void detailsQuery.refetch();
    },
  };
}
