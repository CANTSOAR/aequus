"use client";

import { useMemo } from "react";
import type { Address } from "viem";
import { useAccount, useReadContracts } from "wagmi";
import { marketAbi, marketFactoryAbi, mockUsdcAbi, vaultAbi } from "@/abis";
import { deployment } from "@/lib/deployment";
import type { ChallengeStruct, PositionStruct } from "@/lib/types";

const REFETCH_MS = 5_000;

export interface MarketData {
  assetName?: string;
  status?: number;
  markPrice?: bigint;
  tvl?: bigint;
  vault?: Address;
  vamm?: Address;
  challengeId?: bigint;
  challenge?: ChallengeStruct;
  challengeCount?: bigint;
  disputePool?: Address;
  isLoading: boolean;
  refetch: () => void;
}

/** Bundle of every market-level view the detail page needs (one multicall). */
export function useMarket(market: Address | undefined): MarketData {
  const enabled = deployment.deployed && Boolean(market);

  const query = useReadContracts({
    contracts: market
      ? [
          { abi: marketAbi, address: market, functionName: "assetName" } as const,
          { abi: marketAbi, address: market, functionName: "status" } as const,
          { abi: marketAbi, address: market, functionName: "markPrice" } as const,
          { abi: marketAbi, address: market, functionName: "tvl" } as const,
          { abi: marketAbi, address: market, functionName: "vault" } as const,
          { abi: marketAbi, address: market, functionName: "vamm" } as const,
          {
            abi: marketAbi,
            address: market,
            functionName: "currentChallengeId",
          } as const,
          {
            abi: marketAbi,
            address: market,
            functionName: "getCurrentChallenge",
          } as const,
          {
            abi: marketAbi,
            address: market,
            functionName: "challengeCount",
          } as const,
          {
            abi: marketFactoryAbi,
            address: deployment.factory,
            functionName: "disputePoolOf",
            args: [market],
          } as const,
        ]
      : [],
    allowFailure: true,
    query: { enabled, refetchInterval: REFETCH_MS },
  });

  return useMemo(() => {
    const d = query.data;
    const at = <T,>(i: number) => d?.[i]?.result as T | undefined;
    return {
      assetName: at<string>(0),
      status: d?.[1]?.result !== undefined ? Number(d[1].result) : undefined,
      markPrice: at<bigint>(2),
      tvl: at<bigint>(3),
      vault: at<Address>(4),
      vamm: at<Address>(5),
      challengeId: at<bigint>(6),
      challenge: at<ChallengeStruct>(7),
      challengeCount: at<bigint>(8),
      disputePool: at<Address>(9),
      isLoading: enabled && query.isLoading,
      refetch: () => void query.refetch(),
    };
  }, [query, enabled]);
}

export interface AccountMarketData {
  usdcBalance?: bigint;
  vaultAllowance?: bigint;
  freeCollateral?: bigint;
  position?: PositionStruct;
  insuranceFund?: bigint;
  isLoading: boolean;
  refetch: () => void;
}

/** Per-account state for a market: wallet balance, allowance, vault state. */
export function useAccountMarket(vault: Address | undefined): AccountMarketData {
  const { address: account } = useAccount();
  const enabled = deployment.deployed && Boolean(vault) && Boolean(account);

  const query = useReadContracts({
    contracts:
      vault && account
        ? [
            {
              abi: mockUsdcAbi,
              address: deployment.usdc,
              functionName: "balanceOf",
              args: [account],
            } as const,
            {
              abi: mockUsdcAbi,
              address: deployment.usdc,
              functionName: "allowance",
              args: [account, vault],
            } as const,
            {
              abi: vaultAbi,
              address: vault,
              functionName: "freeCollateral",
              args: [account],
            } as const,
            {
              abi: vaultAbi,
              address: vault,
              functionName: "positions",
              args: [account],
            } as const,
            {
              abi: vaultAbi,
              address: vault,
              functionName: "insuranceFund",
            } as const,
          ]
        : [],
    allowFailure: true,
    query: { enabled, refetchInterval: REFETCH_MS },
  });

  return useMemo(() => {
    const d = query.data;
    const at = <T,>(i: number) => d?.[i]?.result as T | undefined;
    return {
      usdcBalance: at<bigint>(0),
      vaultAllowance: at<bigint>(1),
      freeCollateral: at<bigint>(2),
      position: at<PositionStruct>(3),
      insuranceFund: at<bigint>(4),
      isLoading: enabled && query.isLoading,
      refetch: () => void query.refetch(),
    };
  }, [query, enabled]);
}
