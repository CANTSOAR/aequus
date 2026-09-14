"use client";

import { useAccount, useSwitchChain } from "wagmi";
import { deployment } from "@/lib/deployment";
import { chain } from "@/lib/wagmi";

export function DeploymentBanner() {
  if (deployment.deployed) return null;
  return (
    <div className="border-b border-warn/40 bg-warn/10">
      <div className="mx-auto flex max-w-6xl items-center gap-3 px-4 py-2.5 text-sm text-warn">
        <span className="text-base leading-none">⚠</span>
        <span>
          <strong>Contracts not yet deployed.</strong> The Base Sepolia
          deployment manifest is empty — everything below is a preview and
          on-chain actions are disabled until the contracts land.
        </span>
      </div>
    </div>
  );
}

export function NetworkGuard() {
  const { isConnected, chainId } = useAccount();
  const { switchChain, isPending } = useSwitchChain();

  if (!isConnected || chainId === chain.id) return null;
  return (
    <div className="border-b border-short/40 bg-short/10">
      <div className="mx-auto flex max-w-6xl items-center gap-3 px-4 py-2.5 text-sm text-short">
        <span>
          Wrong network — Aequus lives on <strong>Base Sepolia</strong> (chain
          id {deployment.chainId}).
        </span>
        <button
          type="button"
          disabled={isPending}
          onClick={() => switchChain({ chainId: chain.id })}
          className="rounded-md border border-short/60 px-2.5 py-1 text-xs font-semibold hover:bg-short/20 disabled:opacity-50"
        >
          {isPending ? "Switching…" : "Switch to Base Sepolia"}
        </button>
      </div>
    </div>
  );
}

export function Footer() {
  return (
    <footer className="mt-12 border-t border-ink-700">
      <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-2 px-4 py-4 text-xs text-ink-400">
        <span>
          Aequus · practice mode — this is a testnet deployment; no real money
          is at risk.
        </span>
        <span className="font-mono">
          Base Sepolia · chain {deployment.chainId}
        </span>
      </div>
    </footer>
  );
}
