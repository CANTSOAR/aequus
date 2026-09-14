"use client";

import { useAccount, useReadContract } from "wagmi";
import { mockUsdcAbi } from "@/abis";
import { useTx } from "@/hooks/useTx";
import { deployment } from "@/lib/deployment";
import { formatUsdc } from "@/lib/format";

/** Wallet tUSDC balance + one-click faucet (mints 10,000 tUSDC). */
export function FaucetButton() {
  const { address } = useAccount();
  const { send, busy } = useTx();

  const balance = useReadContract({
    abi: mockUsdcAbi,
    address: deployment.usdc,
    functionName: "balanceOf",
    args: address ? [address] : undefined,
    query: {
      enabled: deployment.deployed && Boolean(address),
      refetchInterval: 8_000,
    },
  });

  const disabled = !deployment.deployed || !address || busy;

  return (
    <div className="flex items-center gap-3">
      {address && deployment.deployed && (
        <span className="num text-sm text-ink-300">
          {formatUsdc(balance.data)}{" "}
          <span className="text-ink-400">tUSDC</span>
        </span>
      )}
      <button
        type="button"
        className="btn btn-sm"
        disabled={disabled}
        title={
          !deployment.deployed
            ? "Contracts not yet deployed"
            : !address
              ? "Connect a wallet first"
              : "Mint 10,000 test USDC to your wallet"
        }
        onClick={async () => {
          if (!deployment.usdc) return;
          const ok = await send("Faucet (10,000 tUSDC)", {
            abi: mockUsdcAbi,
            address: deployment.usdc,
            functionName: "faucet",
          });
          if (ok) void balance.refetch();
        }}
      >
        Faucet · 10k tUSDC
      </button>
    </div>
  );
}
