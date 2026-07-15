# MVP Scaffold

Full scope of `new_idea.md` implemented for MVP: markets, trading, market
creation (with a capital gate), challenges, disputes, and validator voting —
all of it, not just the phase-1 subset. Testnet only (no audit/mainnet yet,
per `implementation.md` §8's checklist).

## Decided

- **Chain: Base.** Build and test on **Base Sepolia** (testnet), deploy to
  **Base mainnet** later. Reasoning:
  - It's an OP Stack chain — same tooling, docs, and RPC conventions as the
    rest of the Ethereum L2 ecosystem, so nothing here is Base-specific
    lock-in.
  - Cheapest gas among the major L2s in practice, which matters once you're
    paying for it on mainnet.
  - Best faucet/tooling support for testnet ETH right now, which matters
    while you're the one testing everything.
  - **Switching testnet → mainnet is not a rewrite**: same contracts, same
    Foundry deploy scripts, same ABI. You change the RPC URL, the chain ID,
    and fund the deployer wallet with real ETH instead of faucet ETH. No
    code changes required.
- **Validator set: just you, to start.** `ValidatorRegistry` is deployed
  with an allowlist containing a single address (yours). The commit-reveal
  voting contract still works correctly with one validator — the "median"
  of one vote is just that vote — so no special-cased code path is needed
  for solo mode; it's the same contract you'd use with 10 validators, just
  under-populated for now. Adding validators later is an allowlist update,
  not a redeploy.
  - Practical effect: the "blind, simultaneous vote" and "aggregate
    corruption" arguments in `new_idea.md` §5/§8 don't do real work yet —
    there's no one to be blind *from*, and there's no majority to corrupt
    other than you. Treat this phase as "prove the mechanism plumbing
    works," not "prove the mechanism resists collusion" — that claim only
    starts to mean something once a second, independent validator joins.
- **Capital gate for market creation scales with platform activity,
  not a flat number.** Formula: `gate = 100 USDC * (existing live markets +
  1)`. So:
  | Market # | Gate (USDC) |
  |---|---|
  | 1st | 100 |
  | 2nd | 200 |
  | 5th | 500 |
  | 10th | 1,000 |
  | 25th | 2,500 |

  Using *number of live markets* as the scaling variable (rather than
  literally summing every market's TVL on every call) is a cheap on-chain
  read and a reasonable proxy for "how much capital is already deployed on
  the platform" — more markets generally means more total capital at stake.
  Enforced in `MarketFactory` at creation time, so it can't be bypassed by
  calling `Vault`/`Market` directly.
- **Concurrent-challenge cap `K`: not meaningfully constrained yet.** The
  formula from `implementation.md` §3 (`K * max_single_market_exposure <
  cost_to_corrupt_validator_majority`) is about bounding what a *corrupted
  majority* can extract — with one validator (you), that scenario doesn't
  apply the same way. Set `K` generously (or unbounded) for now, and
  revisit this the moment a second validator is added — that's the point at
  which "majority" becomes a real concept and the formula needs to bind.

## What's in

- Wallet-based sign-up/log-in (Sign-In With Ethereum).
- Deposit collateral, open/close trades against a vAMM.
- Create a market, gated by the scaling capital requirement above.
- Genesis price proposal reuses the challenge machinery (`new_idea.md` §1).
- Full challenge → dispute → validator-vote → resolution flow (§3–§6).
- Dispute pools — anyone can back a dispute without fronting the bond
  themselves (§4).
- Validator voting — commit-reveal blind vote, stake-weighted median (§5),
  built from scratch (not UMA), deployed with a single validator initially.
- Concurrent-challenge cap `K`, present in the contract but set loose for
  the solo-validator phase (see above).
- Validator token, transfer-restricted for the private/vetted phase (§7).
- Asset pegged is **arbitrary / user-defined** — whoever creates a market
  names the asset it tracks; no fixed price-feed API. The validator (you,
  for now) references whatever public source seems appropriate when voting
  on fair value.

## Components

**Contracts** (Foundry/Solidity, Base Sepolia → Base mainnet)
- `Vamm.sol` — constant-product curve.
- `Vault.sol` — collateral accounting, equity/liquidation.
- `Market.sol` — trade entrypoints + full challenge state machine
  (`canChallenge`, `fileChallenge`, `matchDispute`, `resolveWithVote`,
  `resolveUndisputed`).
- `DisputePool.sol` — crowdfunded matching bonds, proportional payout.
- `ValidatorRegistry.sol` — stake accounting for validators (starts with 1).
- `ValidatorVoting.sol` — commit-reveal blind vote, stake-weighted median.
- `MarketFactory.sol` — creates markets, enforces the scaling capital gate
  and the concurrent-challenge cap `K`.
- `ValidatorToken.sol` — allowlist-restricted token for the private/vetted
  validator set.

**Off-chain / backend (Python)**
- SIWE auth: nonce issuance + signature verification.
- Chain indexer: polls contract events (`web3.py`) into Postgres — market
  list, prices, challenge/dispute history, validator stakes.
- Validator portal API: surfaces open challenges awaiting a vote and
  challenge-time snapshots to reference; actual commit/reveal transactions
  are signed and sent from the validator's own wallet, not proxied through
  the backend.

**Frontend**
- Market list, trade UI, create-market form (surfacing the current capital
  gate before submission).
- Challenge/dispute UI: file a challenge, deposit into a dispute pool, view
  challenge status and timers.
- Validator dashboard: view pending votes, commit a vote, reveal it once the
  window closes.

## External dependencies

**Contracts / chain**
- **Foundry** — Solidity dev, build, fuzz/invariant test, deploy tooling.
- **OpenZeppelin Contracts** — `ReentrancyGuard`, access control, ERC-20
  interfaces.
- **PRBMath** (or similar fixed-point lib) — Solidity has no native floats
  or `sqrt`; needed for the vAMM's `rerate` and all percentage math (bond
  sizing, A/X/Y% thresholds).
- **Base Sepolia** (testnet) → **Base mainnet** (later).
- **RPC provider** — Alchemy, Infura, or QuickNode (all support Base).
- **Testnet collateral token** — testnet USDC faucet on Base Sepolia, or a
  mock ERC-20 you deploy yourself.
- **Basescan API key** — contract verification.

**Backend (Python)**
- **FastAPI** — API framework.
- **web3.py** — reads chain state, listens for/polls contract events.
- **siwe** (Python package) — verifies Sign-In With Ethereum signatures.
- **PostgreSQL** (+ SQLAlchemy/asyncpg, Alembic for migrations) — indexed
  market/challenge/dispute/validator data.
- **Redis** — SIWE nonce tracking (replay protection); also useful for
  caching indexed reads.

**Frontend**
- **Next.js / React** — app framework.
- **wagmi + viem** (or ethers.js) — wallet connection and contract calls.
- **RainbowKit or ConnectKit** — wallet-connect UI.
- **siwe** (npm package) — constructs the SIWE message client-side for the
  wallet to sign.

**Hosting**
- Frontend hosting (Vercel or similar).
- Backend hosting, Python-friendly (Render, Fly.io, Railway).
- Managed Postgres (Supabase, Neon, or your hosting provider's).
- Managed Redis (Upstash or your hosting provider's).
- Domain + SSL.

## Still open (fine to leave until they actually matter)

- Exact voting window `Z`, resolution buffer `B`, undisputed-acceptance
  window `C`, and the divergence thresholds `X%`/`A%`/bond `Y%` from
  `new_idea.md` §3–§6 — all placeholders in the spec, need real numbers
  before contracts are written.
- Process for adding the 2nd+ validator, and at what point `K` gets
  tightened using the real formula instead of left loose.
