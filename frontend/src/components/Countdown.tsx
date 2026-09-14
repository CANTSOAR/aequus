"use client";

import { formatDuration } from "@/lib/format";
import { useCountdown } from "@/hooks/useCountdown";

/**
 * Client-side ticking countdown to a unix timestamp (seconds).
 * Shows `expiredLabel` once the deadline passes.
 */
export function Countdown({
  target,
  expiredLabel = "ended",
  className = "",
}: {
  target: number | bigint | undefined;
  expiredLabel?: string;
  className?: string;
}) {
  const t = target === undefined ? undefined : Number(target);
  const { remaining } = useCountdown(t);
  if (!t) return <span className={className}>—</span>;
  return (
    <span className={`font-mono tabular-nums ${className}`}>
      {remaining > 0 ? formatDuration(remaining) : expiredLabel}
    </span>
  );
}
