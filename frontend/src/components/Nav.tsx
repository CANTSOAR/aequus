"use client";

import { ConnectButton } from "@rainbow-me/rainbowkit";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useAccount } from "wagmi";
import { shortAddress } from "@/lib/format";
import { useAuth } from "./Providers";

const LINKS = [
  { href: "/", label: "Markets" },
  { href: "/create", label: "Create" },
  { href: "/validator", label: "Validator" },
];

function SiweChip() {
  const { status, backendUp, signedInAddress } = useAuth();
  const { isConnected } = useAccount();

  if (backendUp === false) {
    return (
      <span
        className="hidden rounded-full border border-ink-600 px-2.5 py-1 text-xs text-ink-400 sm:inline-block"
        title="The Aequus API is unreachable — sign-in is disabled, chain reads still work."
      >
        api offline
      </span>
    );
  }
  if (status === "authenticated") {
    return (
      <span className="hidden items-center gap-1.5 rounded-full border border-long/50 bg-long/10 px-2.5 py-1 text-xs text-long sm:flex">
        <span className="h-1.5 w-1.5 rounded-full bg-long" />
        {signedInAddress ? `${shortAddress(signedInAddress)} · signed in` : "signed in"}
      </span>
    );
  }
  if (isConnected && status === "unauthenticated") {
    return (
      <span className="hidden rounded-full border border-warn/50 bg-warn/10 px-2.5 py-1 text-xs text-warn sm:inline-block">
        not signed in
      </span>
    );
  }
  return null;
}

export function Nav() {
  const pathname = usePathname();
  return (
    <header className="sticky top-0 z-40 border-b border-ink-700/60 bg-ink-950/80 backdrop-blur-md">
      <div className="mx-auto flex h-16 max-w-6xl items-center gap-6 px-4 sm:px-6">
        <Link href="/" className="flex items-center gap-2.5">
          <span className="grid h-8 w-8 place-items-center rounded-lg bg-gradient-to-br from-accent to-accent-dim text-sm font-black text-white shadow-glow">
            Æ
          </span>
          <span className="text-lg font-bold tracking-tight text-ink-100">Aequus</span>
          <span className="hidden rounded-md bg-warn/15 px-1.5 py-0.5 text-[10px] font-semibold uppercase tracking-wider text-warn sm:inline-block">
            testnet
          </span>
        </Link>
        <nav className="flex items-center gap-1 text-sm">
          {LINKS.map((l) => {
            const active =
              l.href === "/" ? pathname === "/" : pathname.startsWith(l.href);
            return (
              <Link
                key={l.href}
                href={l.href}
                className={`rounded-lg px-3 py-1.5 font-medium transition-colors ${
                  active
                    ? "bg-ink-800 text-ink-100"
                    : "text-ink-300 hover:bg-ink-850 hover:text-ink-100"
                }`}
              >
                {l.label}
              </Link>
            );
          })}
        </nav>
        <div className="ml-auto flex items-center gap-3">
          <SiweChip />
          <ConnectButton
            showBalance={false}
            chainStatus="icon"
            accountStatus={{ smallScreen: "avatar", largeScreen: "full" }}
          />
        </div>
      </div>
    </header>
  );
}
