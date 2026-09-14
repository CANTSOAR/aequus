"use client";

import Link from "next/link";
import { useState } from "react";
import type { Address } from "viem";
import { useAccount, useReadContract } from "wagmi";
import { marketFactoryAbi, mockUsdcAbi } from "@/abis";
import { useTx } from "@/hooks/useTx";
import { deployment } from "@/lib/deployment";
import {
  formatDuration,
  formatPrice,
  formatUsdc,
  parseUsdc,
  parseWad,
} from "@/lib/format";

export default function CreateMarketPage() {
  const { address: account } = useAccount();
  const { send, busy } = useTx();

  const [name, setName] = useState("");
  const [priceInput, setPriceInput] = useState("");
  const [createdMarket, setCreatedMarket] = useState<Address | null>(null);

  const priceWad = parseWad(priceInput);
  const validPrice = priceWad !== null && priceWad > 0n;
  const validName = name.trim().length > 0;

  const gateQuery = useReadContract({
    abi: marketFactoryAbi,
    address: deployment.factory,
    functionName: "currentGate",
    query: { enabled: deployment.deployed, refetchInterval: 10_000 },
  });
  const gate = gateQuery.data;

  const allowanceQuery = useReadContract({
    abi: mockUsdcAbi,
    address: deployment.usdc,
    functionName: "allowance",
    args:
      account && deployment.factory ? [account, deployment.factory] : undefined,
    query: {
      enabled: deployment.deployed && Boolean(account),
      refetchInterval: 8_000,
    },
  });

  const marketsQuery = useReadContract({
    abi: marketFactoryAbi,
    address: deployment.factory,
    functionName: "getMarkets",
    query: { enabled: deployment.deployed },
  });

  const needsApproval =
    gate !== undefined && gate > 0n && (allowanceQuery.data ?? 0n) < gate;
  const disabled = !deployment.deployed || !account || busy;
  const genesisWindow = deployment.windows.disputeWindow;

  return (
    <div className="mx-auto max-w-xl space-y-5">
      <div>
        <h1 className="text-xl font-bold">Create a market</h1>
        <p className="mt-0.5 text-sm text-ink-400">
          Peg a market to anything you can name a price for — a stock, a stat,
          an index, a claim about the world.
        </p>
      </div>

      {!deployment.deployed && (
        <div className="surface-pad text-sm text-ink-300">
          Market creation is disabled until the contracts are deployed to Base
          Sepolia.
        </div>
      )}

      <div className="surface-pad space-y-4">
        <div>
          <span className="label">Asset name</span>
          <input
            className="input mt-1"
            placeholder='e.g. "NVDA close", "Tokyo rainfall index"'
            value={name}
            onChange={(e) => setName(e.target.value)}
            maxLength={100}
          />
        </div>
        <div>
          <span className="label">Proposed starting price</span>
          <input
            className="input mt-1"
            placeholder="e.g. 123.45"
            inputMode="decimal"
            value={priceInput}
            onChange={(e) => setPriceInput(e.target.value)}
          />
          <p className="mt-1 text-xs text-ink-400">
            This is a public claim, not a guess — it can be disputed (see
            below).
          </p>
        </div>

        <div className="rounded-md border border-warn/40 bg-warn/10 px-3 py-2.5 text-sm text-warn">
          <p className="font-semibold">
            Genesis bond:{" "}
            <span className="num">
              {gate !== undefined ? `${formatUsdc(gate)} tUSDC` : "…"}
            </span>
          </p>
          <p className="mt-1 text-xs leading-relaxed">
            Creating this market locks{" "}
            {gate !== undefined ? formatUsdc(gate) : "N"} tUSDC as your genesis
            bond — it becomes the market&apos;s insurance fund if your price
            stands, and is forfeited if a dispute proves it wrong. The gate
            scales with the number of live markets to keep spam out.
          </p>
        </div>

        <div className="rounded-md border border-ink-700 bg-ink-850 px-3 py-2.5 text-xs leading-relaxed text-ink-300">
          <p className="font-semibold text-ink-200">
            What happens after you create
          </p>
          <p className="mt-1">
            Your market opens in a <strong>genesis challenge window</strong> (
            {formatDuration(genesisWindow)} on this testnet): anyone who thinks
            your starting price is wrong can dispute it by matching your bond,
            sending it to a validator vote. If nobody disputes, the market goes
            live at your price and your bond converts into its insurance fund.
            The live countdown appears on the market page right after creation.
          </p>
        </div>

        {needsApproval ? (
          <button
            type="button"
            className="btn w-full"
            disabled={disabled || gate === undefined}
            onClick={async () => {
              if (!deployment.factory || !deployment.usdc || gate === undefined)
                return;
              const ok = await send(
                `Approve ${formatUsdc(gate)} tUSDC genesis bond`,
                {
                  abi: mockUsdcAbi,
                  address: deployment.usdc,
                  functionName: "approve",
                  args: [deployment.factory, gate],
                },
              );
              if (ok) void allowanceQuery.refetch();
            }}
          >
            1. Approve genesis bond (
            {gate !== undefined ? formatUsdc(gate) : "…"} tUSDC)
          </button>
        ) : (
          <button
            type="button"
            className="btn btn-primary w-full"
            disabled={disabled || !validName || !validPrice || gate === undefined}
            onClick={async () => {
              if (!deployment.factory || priceWad === null) return;
              const ok = await send(`Create market "${name.trim()}"`, {
                abi: marketFactoryAbi,
                address: deployment.factory,
                functionName: "createMarket",
                args: [name.trim(), priceWad],
              });
              if (ok) {
                const res = await marketsQuery.refetch();
                const markets = res.data as readonly Address[] | undefined;
                if (markets && markets.length > 0) {
                  setCreatedMarket(markets[markets.length - 1]);
                }
              }
            }}
          >
            Create market
            {validPrice ? ` @ ${formatPrice(priceWad)}` : ""}
          </button>
        )}
        {needsApproval && (
          <p className="text-xs text-ink-400">
            Two steps: approve the factory to pull the bond, then create.
          </p>
        )}
      </div>

      {createdMarket && (
        <div className="surface-pad border-long/40 bg-long/5 text-sm">
          <p className="font-semibold text-long">Market created.</p>
          <p className="mt-1 text-ink-300">
            The genesis challenge window is now open —{" "}
            <Link
              href={`/market/${createdMarket}`}
              className="text-accent hover:underline"
            >
              open your market
            </Link>{" "}
            to watch the countdown and its dispute status.
          </p>
        </div>
      )}
    </div>
  );
}
