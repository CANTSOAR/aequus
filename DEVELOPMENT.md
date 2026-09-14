# Aequus — Development Guide

Monorepo layout:

- `contracts/` — Solidity (Foundry). The whole mechanism: vAMM, vault,
  challenge state machine, commit-reveal validator voting, dispute pools,
  market factory with capital gate + concurrent-challenge cap.
- `backend/` — FastAPI: SIWE auth, chain indexer (web3.py → Postgres),
  read API + validator portal endpoints.
- `frontend/` — Next.js + wagmi/viem + RainbowKit: trade UI, create-market,
  challenge/dispute UI, validator dashboard.
- `deployments/` — per-network address manifests + exported ABIs (source of
  truth for backend & frontend interfaces).
- `docs/` — the specs (`new_idea.md`, `implementation.md`, `mvp_scaffold.md`)
  and `parameters.md` (the concrete numbers this MVP ships with).

## Contracts

```bash
cd contracts
forge build
forge test           # 89 tests: unit, fuzz, and invariant suites
```

Key invariants under fuzz (implementation.md §6): vault ledger conservation,
single challenge per market, platform-wide cap K, dispute-pool payouts
balance exactly, disputed challenges always resolve to the validator median.

### Deploy (Base Sepolia)

Deployer key + RPC live in `contracts/.env` (testnet-only key, generated for
this project). The deployer address is also validator #1.

```bash
cd contracts
source .env
FAST_WINDOWS=true forge script script/Deploy.s.sol:Deploy \
  --rpc-url "$BASE_SEPOLIA_RPC_URL" --broadcast
```

`FAST_WINDOWS=true` deploys with 15m dispute / 10m commit / 10m reveal / 5m
snap windows so a full challenge cycle is walkable in under an hour;
omit it for the production windows in `docs/parameters.md`.

After deploying, paste the printed addresses into
`deployments/base-sepolia.json` and set `"deployed": true` — backend and
frontend both read that manifest.

### End-to-end smoke flow

```bash
cd contracts
./script/smoke.sh anvil     # local rehearsal (time-warped, ~30s)
./script/smoke.sh sepolia   # the real thing (sleeps through windows, ~45min)
```

Drives: deploy → create market (genesis) → resolve genesis → deposit → open
2x long → file challenge → fund + activate dispute pool → commit → reveal →
finalize → resolve to median → close position → withdraw.

## Backend

```bash
cd backend
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
docker-compose up -d        # postgres + redis
uvicorn app.main:app --reload --port 8000
```

## Frontend

```bash
cd frontend
npm install
npm run dev                 # http://localhost:3000
```

## Current deployment status

**Live on Base Sepolia** (redeployed 2026-07-20 after the security audit,
FAST_WINDOWS config — 15m dispute / 10m commit / 10m reveal / 5m snap / 5m
re-challenge cooldown). Current addresses are in
`deployments/base-sepolia.json`:

Redeployed again 2026-07-20 to add one-step trading (`depositAndOpen` /
`closeAndWithdraw`). Current addresses:

| Contract | Address |
|---|---|
| MarketFactory | `0x95a4c414BE79C22AfeB46dAdB497Dc535bf4b64D` |
| MockUSDC (tUSDC) | `0x10E800ffAfC5e62927389A7acb4202FDc15C2639` |
| ValidatorVoting | `0xB6A1B054aBaE152e1ABa822CfC3c3f2443CC75d6` |
| ValidatorRegistry | `0xA1d8f73C9a6AA601b0Cf3017ADE217D24D091EAD` |
| ValidatorToken | `0x07C1B323f7441b35997dDC586ae7f347Af0da0Ab` |
| Demo market (AEQ-DEMO / GOOG) | `0x3fe5069D23be05d8587FCAF1095C709dbA55B5fC` |

Deployer / solo validator: `0x9e454a6773301b1058c216510E89a9cd569131b7`
(key in `contracts/.env`). This deployment carries all the post-audit fixes
(see `AUDIT_FIXES.md`).

Local services (start these to play):
- backend: `cd backend && ./.venv/bin/uvicorn app.main:app --port 8000`
  (needs the `aequus-pg` on :5433 and `aequus-redis` on :6379 containers)
- frontend: `cd frontend && npm run dev` → http://localhost:3000
