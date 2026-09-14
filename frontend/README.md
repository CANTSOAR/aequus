# Aequus frontend

Next.js app for Aequus — synthetic markets pegged to anything, traded against
a vAMM with tUSDC collateral, priced honest by a challenge → dispute →
validator-vote flow. **Testnet only (Base Sepolia, chain id 84532) — practice
mode, no real money.**

## Stack

- Next.js 14 (app router, TypeScript)
- wagmi v2 + viem — all live market state is read straight from the chain
- RainbowKit — wallet connect + SIWE sign-in (authentication adapter + `siwe`)
- Tailwind CSS

## Setup

```bash
npm install
cp .env.example .env.local   # then edit as needed
npm run dev                  # http://localhost:3000
```

Other scripts: `npm run build` (production build, type-checked),
`npm run typecheck` (tsc only), `npm start` (serve the production build).

## Environment variables

All optional — the app runs with zero configuration.

| Variable | Default | Purpose |
| --- | --- | --- |
| `NEXT_PUBLIC_WC_PROJECT_ID` | _(unset)_ | WalletConnect Cloud project id. Without it, only injected wallets (MetaMask etc.) are offered — connect still works. |
| `NEXT_PUBLIC_API_URL` | `http://localhost:8000` | Aequus backend base URL. If unreachable, SIWE sign-in is disabled and lists/history fall back to chain reads or empty states. |
| `NEXT_PUBLIC_RPC_URL` | `https://sepolia.base.org` | Base Sepolia RPC endpoint. |

## Contract addresses & ABIs

- Addresses are imported **at build time** from
  `../deployments/base-sepolia.json`. While that manifest has
  `"deployed": false` (or empty addresses), the app renders a global
  "contracts not yet deployed" banner and disables on-chain actions instead
  of crashing. Fill in the manifest and rebuild/restart to go live.
- ABIs live in `src/abis/*.ts` as `as const` exports (full viem/wagmi type
  inference). They are generated from `../deployments/abis/*.json`; if those
  change, regenerate the `.ts` files to match.

## Units (important)

- tUSDC (MockUSDC) has **6 decimals**.
- All prices and notionals from contracts are **18-decimal wads**.
- Leverage is in **basis points** (10000 = 1x, max 50000 = 5x).

## Pages

- `/` — market list (name, status badge, mark price, TVL), tUSDC faucet.
- `/market/[address]` — trade panel (deposit/withdraw with two-step
  approve → deposit, open/close/add-margin, live PnL) and challenge panel
  (file challenge with simulated bond quote, dispute pool with progress bar,
  direct match-dispute, resolve buttons, vote-round countdowns), plus
  challenge and trade history.
- `/create` — create a market (approve → create; shows the current genesis
  gate and explains the genesis challenge window).
- `/validator` — vote rounds with commit (auto-generated salt, persisted to
  localStorage keyed by voter + voteId — it must survive until reveal),
  reveal (prefilled from localStorage, manual fallback), finalize.

Approvals go to the right spender per flow: the market's **vault** for
deposits/bonds, the **factory** for the creation gate, and the **dispute
pool** for pool deposits.
