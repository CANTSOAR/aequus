"use client";

import Link from "next/link";
import { FaucetButton } from "@/components/FaucetButton";
import { badgeFor, StatusBadge } from "@/components/StatusBadge";
import { useMarkets } from "@/hooks/useMarkets";
import { deployment } from "@/lib/deployment";
import { formatPrice, formatUsdc } from "@/lib/format";

export default function MarketsPage() {
  const { markets, isLoading } = useMarkets();

  return (
    <div className="space-y-8">
      {/* ---- hero ---- */}
      <section className="surface relative overflow-hidden px-6 py-8 sm:px-8 sm:py-10">
        <div className="relative z-10 flex flex-wrap items-end justify-between gap-6">
          <div className="max-w-xl">
            <p className="eyebrow">Synthetic markets</p>
            <h1 className="mt-2 text-3xl font-bold tracking-tight text-ink-100">
              Trade a market pegged to anything
            </h1>
            <p className="mt-3 text-[15px] leading-relaxed text-ink-300">
              Go long or short against a pricing curve — no order book, no
              waiting for a price feed. Prices are kept honest by challenges and
              validator votes, not an oracle.
            </p>
          </div>
          <div className="flex items-center gap-3">
            <FaucetButton />
            <Link href="/create" className="btn btn-primary">
              + Create market
            </Link>
          </div>
        </div>
        <div className="pointer-events-none absolute -right-16 -top-16 h-56 w-56 rounded-full bg-accent/10 blur-3xl" />
      </section>

      {/* ---- markets ---- */}
      <section className="space-y-4">
        <div className="flex items-baseline justify-between">
          <h2 className="text-lg font-semibold text-ink-100">Markets</h2>
          {markets.length > 0 && (
            <span className="text-sm text-ink-400">{markets.length} live</span>
          )}
        </div>

        {!deployment.deployed ? (
          <EmptyCard title="No markets to show yet">
            The contracts haven&apos;t been deployed to Base Sepolia — once the
            deployment manifest is filled in, live markets appear here
            automatically.
          </EmptyCard>
        ) : isLoading ? (
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {[0, 1, 2].map((i) => (
              <div key={i} className="surface h-40 animate-pulse" />
            ))}
          </div>
        ) : markets.length === 0 ? (
          <EmptyCard title="No markets yet">
            Be the first —{" "}
            <Link href="/create" className="text-accent hover:underline">
              create a market
            </Link>{" "}
            pegged to anything you can name a price for.
          </EmptyCard>
        ) : (
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {markets.map((m) => (
              <Link
                key={m.address}
                href={`/market/${m.address}`}
                className="group surface flex flex-col gap-4 p-5 transition-all hover:-translate-y-0.5 hover:border-accent/40 hover:shadow-glow"
              >
                <div className="flex items-start justify-between gap-3">
                  <h3 className="font-semibold leading-tight text-ink-100 group-hover:text-accent">
                    {m.assetName}
                  </h3>
                  <StatusBadge badge={badgeFor(m.status, m.phase)} />
                </div>
                <div className="mt-auto flex items-end justify-between">
                  <div>
                    <span className="label">Mark price</span>
                    <div className="num text-2xl font-bold text-ink-100">
                      {formatPrice(m.markPrice)}
                    </div>
                  </div>
                  <div className="text-right">
                    <span className="label">TVL</span>
                    <div className="num text-sm text-ink-300">
                      {formatUsdc(m.tvl)}{" "}
                      <span className="text-ink-500">tUSDC</span>
                    </div>
                  </div>
                </div>
              </Link>
            ))}
          </div>
        )}
      </section>
    </div>
  );
}

function EmptyCard({
  title,
  children,
}: {
  title: string;
  children: React.ReactNode;
}) {
  return (
    <div className="surface-pad">
      <p className="font-semibold text-ink-100">{title}</p>
      <p className="mt-1.5 help">{children}</p>
    </div>
  );
}
