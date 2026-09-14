"use client";

import { useEffect, useState } from "react";

function nowSeconds() {
  return Math.floor(Date.now() / 1000);
}

/**
 * Ticks once per second. Returns seconds remaining until `target`
 * (a unix timestamp in seconds) and whether it has passed.
 */
export function useCountdown(target: number | undefined) {
  const [now, setNow] = useState(nowSeconds);

  useEffect(() => {
    const t = setInterval(() => setNow(nowSeconds()), 1000);
    return () => clearInterval(t);
  }, []);

  const remaining = target ? Math.max(0, target - now) : 0;
  return {
    now,
    remaining,
    expired: target !== undefined && target > 0 && remaining === 0,
  };
}
