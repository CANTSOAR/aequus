import type { Address } from "viem";
import manifest from "../../../deployments/base-sepolia.json";

const raw = manifest.contracts as Record<string, string>;

function addr(name: keyof typeof manifest.contracts): Address | undefined {
  const v = raw[name];
  return v && v.startsWith("0x") && v.length === 42 ? (v as Address) : undefined;
}

/**
 * Deployment manifest, resolved at build time from deployments/base-sepolia.json.
 * `deployed` is false until the manifest is filled in — the app renders a
 * "contracts not yet deployed" banner in that state instead of querying
 * empty addresses.
 */
export const deployment = {
  chainId: manifest.chainId,
  rpcUrl: process.env.NEXT_PUBLIC_RPC_URL || manifest.rpcUrl,
  deployed:
    manifest.deployed === true &&
    Boolean(addr("MarketFactory")) &&
    Boolean(addr("MockUSDC")) &&
    Boolean(addr("ValidatorVoting")),
  usdc: addr("MockUSDC"),
  factory: addr("MarketFactory"),
  voting: addr("ValidatorVoting"),
  validatorRegistry: addr("ValidatorRegistry"),
  validatorToken: addr("ValidatorToken"),
  windows: manifest.windows,
} as const;

export const API_URL =
  process.env.NEXT_PUBLIC_API_URL || "http://localhost:8000";
