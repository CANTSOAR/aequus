"use client";

import Link from "next/link";
import { isAddress, type Address } from "viem";
import { ChallengeHistory } from "@/components/ChallengeHistory";
import { ChallengePanel } from "@/components/ChallengePanel";
import { Countdown } from "@/components/Countdown";
import { badgeFor, StatusBadge } from "@/components/StatusBadge";
import { TradePanel } from "@/components/TradePanel";
import { TradesHistory } from "@/components/TradesHistory";
import { useMarket } from "@/hooks/useMarket";
import { deployment } from "@/lib/deployment";
import { CHALLENGE_PHASE } from "@/lib/types";
import { formatPrice, formatUsdc, shortAddress } from "@/lib/format";

export default function MarketPage({ params }: { params: { address: string } }) {
  const valid = isAddress(params.address);
  const market = valid ? (params.address as Address) : undefined;
  const m = useMarket(market);

  if (!valid) {
    return (
      <Notice>
        That doesn&apos;t look like a market address.{" "}
        <Link href="/" className="text-accent hover:underline">
          Back to markets
        </Link>
      </Notice>
    );
  }
  if (!deployment.deployed) {
    return (
      <Notice>
        <span className="font-semibold text-ink-100">
          Contracts not yet deployed.
        </span>{" "}
        This market page lights up once the Base Sepolia deployment is live.{" "}
        <Link href="/" className="text-accent hover:underline">
          Back to markets
        </Link>
      </Notice>
    );
  }

  const phase = Number(m.challenge?.phase ?? 0);
  const badge = badgeFor(m.status, phase);
  const challengeActive =
    phase === CHALLENGE_PHASE.OPEN || phase === CHALLENGE_PHASE.DISPUTED;

  return (
    <div className="space-y-6">
      <Link
        href="/"
        className="inline-flex items-center gap-1.5 text-sm text-ink-400 transition-colors hover:text-ink-200"
      >
        ← All markets
      </Link>

      {/* ---- hero ---- */}
      <section className="surface relative overflow-hidden px-6 py-6 sm:px-8">
        <div className="relative z-10 flex flex-wrap items-end justify-between gap-6">
          <div>
            <div className="flex flex-wrap items-center gap-3">
              <h1 className="text-2xl font-bold tracking-tight">
                {m.assetName ?? (m.isLoading ? "Loading…" : shortAddress(market))}
              </h1>
              <StatusBadge badge={badge} size="md" />
            </div>
            <p className="num mt-1 text-xs text-ink-500">{market}</p>
          </div>
          <div className="flex items-end gap-8">
            <div>
              <span className="label">Mark price</span>
              <div className="num text-4xl font-bold leading-none text-ink-100">
                {formatPrice(m.markPrice)}
              </div>
            </div>
            <div className="text-right">
              <span className="label">Liquidity (TVL)</span>
              <div className="num text-lg text-ink-200">
                {formatUsdc(m.tvl)}{" "}
                <span className="text-sm text-ink-400">tUSDC</span>
              </div>
            </div>
          </div>
        </div>
        <div className="pointer-events-none absolute -right-20 -top-20 h-56 w-56 rounded-full bg-accent/10 blur-3xl" />
      </section>

      {/* ---- prominent challenge alert ---- */}
      {challengeActive && m.challenge && (
        <ChallengeAlert
          phase={phase}
          claim={m.challenge.claimWad}
          cutoff={Number(m.challenge.disputeCutoff)}
        />
      )}

      {/* ---- trade + challenge ---- */}
      <div className="grid gap-6 lg:grid-cols-2">
        {market && (
          <TradePanel
            market={market}
            vault={m.vault}
            markPrice={m.markPrice}
            status={m.status}
            onChanged={m.refetch}
          />
        )}
        {market && (
          <ChallengePanel
            market={market}
            vault={m.vault}
            disputePool={m.disputePool}
            challengeId={m.challengeId}
            challenge={m.challenge}
            markPrice={m.markPrice}
            onChanged={m.refetch}
          />
        )}
      </div>

      {/* ---- history ---- */}
      <div className="grid gap-6 lg:grid-cols-2">
        {market && <TradesHistory market={market} />}
        {market && (
          <ChallengeHistory
            market={market}
            disputePool={m.disputePool}
            challengeCount={m.challengeCount}
          />
        )}
      </div>
    </div>
  );
}

function ChallengeAlert({
  phase,
  claim,
  cutoff,
}: {
  phase: number;
  claim: bigint;
  cutoff: number;
}) {
  const disputed = phase === CHALLENGE_PHASE.DISPUTED;
  return (
    <section
      className={`animate-slide-up flex flex-wrap items-center gap-x-6 gap-y-2 rounded-2xl border px-5 py-4 ${
        disputed
          ? "border-short/40 bg-short/10"
          : "border-accent/40 bg-accent/10"
      }`}
    >
      <span
        className={`flex items-center gap-2 text-sm font-semibold ${
          disputed ? "text-short" : "text-accent"
        }`}
      >
        <span
          className={`h-2 w-2 animate-pulse-ring rounded-full ${
            disputed ? "bg-short" : "bg-accent"
          }`}
        />
        {disputed ? "Price disputed" : "Price challenged"}
      </span>
      <span className="text-sm text-ink-200">
        Someone claims the fair price is{" "}
        <span className="num font-semibold text-ink-100">
          {formatPrice(claim)}
        </span>
        .{" "}
        {disputed
          ? "Validators are now voting on the fair value."
          : "Anyone can dispute it before the window closes."}
      </span>
      {!disputed && (
        <span className="num ml-auto text-sm text-ink-300">
          closes in{" "}
          <Countdown target={cutoff} expiredLabel="window closed" />
        </span>
      )}
      <a
        href="#challenge"
        className={`btn btn-sm ${disputed ? "btn-short" : "btn-primary"}`}
      >
        View details
      </a>
    </section>
  );
}

function Notice({ children }: { children: React.ReactNode }) {
  return <div className="surface-pad text-sm text-ink-300">{children}</div>;
}
