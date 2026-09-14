export type MarketBadge = "genesis" | "live" | "challenged" | "disputed";

const STYLES: Record<MarketBadge, string> = {
  genesis: "bg-warn/12 text-warn ring-1 ring-inset ring-warn/30",
  live: "bg-long/12 text-long ring-1 ring-inset ring-long/30",
  challenged: "bg-accent/15 text-accent ring-1 ring-inset ring-accent/40",
  disputed: "bg-short/12 text-short ring-1 ring-inset ring-short/30",
};

const LABELS: Record<MarketBadge, string> = {
  genesis: "Genesis pending",
  live: "Live",
  challenged: "Challenged",
  disputed: "Disputed",
};

const DOT: Record<MarketBadge, string> = {
  genesis: "bg-warn",
  live: "bg-long",
  challenged: "bg-accent",
  disputed: "bg-short",
};

/**
 * Derive the display badge from on-chain state: market status
 * (0 = genesis pending, 1 = live) and current challenge phase
 * (0 = none, 1 = open, 2 = disputed).
 */
export function badgeFor(status: number | undefined, phase: number | undefined): MarketBadge {
  if (phase === 2) return "disputed";
  if (phase === 1) return "challenged";
  if (status === 1) return "live";
  return "genesis";
}

export function StatusBadge({ badge, size = "sm" }: { badge: MarketBadge; size?: "sm" | "md" }) {
  const animate = badge === "challenged" || badge === "disputed";
  return (
    <span
      className={`pill ${STYLES[badge]} ${size === "md" ? "px-3 py-1.5 text-[13px]" : ""}`}
    >
      <span className={`h-1.5 w-1.5 rounded-full ${DOT[badge]} ${animate ? "animate-pulse-ring" : ""}`} />
      {LABELS[badge]}
    </span>
  );
}
