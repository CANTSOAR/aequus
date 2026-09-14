# Audit fixes (2026-07-20)

Response to the security audit. Everything below is implemented, tested, and
live on the redeployed Base Sepolia stack (`deployments/base-sepolia.json`).
Contract suite: **95 tests green** (89 original + 6 audit regression tests in
`contracts/test/audit/AuditFindings.t.sol`, which now assert the fixes hold).
Backend: **18 tests green**. Frontend: `npm run build` clean.

## Fixed

**HIGH-1 — large adverse repeg froze short positions.**
`Market._closeOnCurve` now detects when the curve is too shallow to buy a
short back (`shortSize >= baseReserve`, which only happens when price has risen
far past the short) and settles that short at the mark price directly instead
of reverting in `Vamm.buyBaseExactOut`. Shorts stay closeable and liquidatable
at any repegged price. Only ever triggers on a deeply-underwater short, so
there's nothing to game.
Test: `test_HIGH1_bigDisputedRepeg_shortStaysCloseableAndLiquidatable`,
`test_HIGH1_shortCanSelfCloseAfterBigRepeg`.

**HIGH-2 — undisputed path was a free, unbounded, self-determined repeg.**
Three controls on the undisputed path (`Market.resolveUndisputed`), all
constructor params in `docs/parameters.md`:
- `maxUndisputedMoveBps` (20%): the resolution price is clamped to within 20%
  of the current mark — a bigger correction must go through a validator vote.
- `undisputedForfeitBps` (50%): half the bond is forfeited to the insurance
  fund on any undisputed repeg, so a self-repeg costs real money each cycle
  (and seeds the fund that backs the re-marked counterparties).
- Disputed resolutions are unchanged (still resolve to the validator median,
  uncapped) — the validator is the attested source of truth.
Test: `test_HIGH2_undisputedRepeg_isNotFree_andCapped`.

**MEDIUM-4 — free perpetual-challenge griefing / price DoS.**
`challengeCooldown` (6h prod / 5m fast-mode): a market can't be re-challenged
until the cooldown after the previous challenge resolves. Genesis is exempt.
Test: `test_MEDIUM4_cooldownBlocksRepeatedRepegs`.

**MEDIUM-5 — indexer had no reorg/finality handling.**
The indexer now scans only up to `head - CONFIRMATIONS` (default 5), so a
shallow Base Sepolia reorg can't leave orphaned rows.

**MEDIUM-6 — live backend shipped a placeholder JWT secret + wrong SIWE domain.**
Auth now **fails closed**: `/auth/nonce` and `/auth/verify` return 503 while
`SESSION_SECRET` is the placeholder or under 32 chars (a public secret can no
longer sign forgeable sessions). A strong secret is set in `backend/.env`;
`SIWE_DOMAIN` must match the frontend host (documented in `.env.example`).
`/healthz` now reports `auth_enabled`. Tests: `test_auth_secure_flag`,
`test_auth_endpoints_fail_closed_with_default_secret`.

**Low/informational:** `openPosition` now re-syncs vAMM depth after the fee
leaves TVL; `Vamm` rejects prices above `MAX_PRICE` (1e42 wad) so the uint192
price accumulator can't truncate; new custom errors (`CooldownActive`,
`PriceOutOfRange`) are surfaced with human messages in the frontend.

## Deliberately deferred (documented, not a close-circle blocker)

**MEDIUM-3 — honest winners can be under-paid when the pnl pool is empty**
(vAMM path-dependent PnL; residual gain dropped as `BadDebt`, never minted).
The auditor scoped this to "before mainnet," and a rushed counterparty-
settlement redesign would be riskier than the documented limitation. The
HIGH-2 forfeit now seeds insurance to partially cover it. A real
socialized-loss / counterparty-settlement model is still required before real
collateral. Conservation always holds regardless (fuzz + invariant tested).

## Also deferred (unchanged from before — mainnet gates, per the specs)

Independent audit + bug bounty, multi-validator economics (the solo validator
is still fully trusted, so the §5/§8 collusion arguments do no work), and K
recalibration with the real cost-to-corrupt formula when validator #2 joins.

## One structural change worth noting

Adding the anti-extraction logic pushed `MarketDeployer` past the EIP-170
contract-size limit (it embeds Market's initcode). Fixed durably by extracting
Vamm/Vault creation into standalone `VammDeployer`/`VaultDeployer`
(`contracts/src/deployers/CoreDeployers.sol`) that Market calls from its
constructor — `MarketDeployer` now has ~6.8KB of headroom.
