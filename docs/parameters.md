# Concrete MVP Parameters

`new_idea.md` §3–§6 leaves several parameters as named placeholders, and
`mvp_scaffold.md` says to pick real numbers before contracts are written.
These are the numbers this MVP ships with, and why. All of them are
constructor/immutable parameters in the contracts, so changing them for a
future deployment is a redeploy with different arguments, not a code change.

| Placeholder | Meaning | Chosen value | Reasoning |
|---|---|---|---|
| `X%` | Min divergence between claim and current price to file a challenge | **5%** | Below ~5% is ordinary vAMM noise/slippage territory; challenges should target real dislocations, not spread. |
| `Y%` | Challenge bond as % of market TVL | **5% of TVL, scaling to 10%, floor 100 USDC** | `implementation.md` §3 validated divergence-scaled bonds: bond% = 5% at the 5% eligibility threshold, rising linearly to 10% at ≥25% divergence. The 100 USDC floor keeps challenges on near-empty markets from being free. |
| `A%` | Accuracy band: challenger wins if validator median is within A% of the claim | **5%** | Symmetric with X%: a challenger who can't call the price to within the same tolerance that made them eligible shouldn't collect. |
| `C` | Dispute cutoff / undisputed-acceptance window | **24 hours** | Long enough for a global audience to notice and crowdfund a dispute pool, short enough to bound price staleness (`new_idea.md` §5 wants these windows short). |
| `Z` | Validator voting window | **24h total: 12h commit + 12h reveal** | Commit-reveal needs two sub-windows on a public chain. 12h each spans all time zones once, without stretching resolution past ~2 days end-to-end. |
| `B` | Buffer between vote close (median public) and mechanical price snap | **2 hours** | Per §5 this is a mechanical buffer, not a secrecy period — the arbitrage convergence happens during it. Kept short to bound staleness. |
| `K` | Platform-wide concurrent-challenge cap | **100 (loose)** | Per `mvp_scaffold.md`: with one validator the corrupted-majority formula doesn't bind. Present and enforced in `MarketFactory`, deliberately loose; tighten via the real formula when validator #2 joins. |

### Anti-extraction controls on the undisputed path (added after the security audit)

The audit found that the optimistic/undisputed path (`new_idea.md` §6) let a
challenger repeg the market to their own claim at zero cost and unbounded
size — a challenger holding a position could self-determine the price and
extract the counterparty's margin. These three controls make that attack
costly, bounded, and rate-limited. They apply **only to the undisputed path**;
a disputed challenge still resolves to the validator median with no cap
(the validator is the attested source of truth).

| Parameter | Meaning | Chosen value | Reasoning |
|---|---|---|---|
| `maxUndisputedMoveBps` | Max price move a single undisputed resolution may apply (clamped, not reverted) | **20%** | A challenger can't snap the mark to an arbitrary price in one shot; a larger correction must go through a validator vote. Undisputed moves land between the 5% eligibility floor and this 20% ceiling. |
| `undisputedForfeitBps` | Portion of the bond forfeited to the insurance fund on any undisputed repeg | **50%** | An undisputed repeg is no longer free — it costs half the bond every time, which both deters self-repeg extraction and seeds the insurance fund that backs the re-marked counterparties. |
| `challengeCooldown` | Min time between one challenge resolving and the next being fileable on a market | **6 hours** (5 min in fast-windows testnet mode) | Rate-limits the "keep a market permanently under challenge and walk it every window" griefing vector. Genesis is exempt (it doesn't set the cooldown clock). |

Deferred (audit MEDIUM-3, scoped to before mainnet): the vAMM's
path-dependent PnL still means an honest winner can be under-paid when the
pnl pool is empty (residual gain is dropped as `BadDebt`, never minted). The
forfeit above now seeds insurance to partially cover this, but a real
counterparty-settlement / socialized-loss model is still needed before real
collateral. Documented, not yet built.

## Trading/margin parameters (not in the spec, needed for `Vault`/`Market`)

| Parameter | Value | Reasoning |
|---|---|---|
| Trading fee | **0.1% of notional** (open and close), paid to the market's insurance fund | Gives the insurance fund ongoing income to absorb the vAMM's path-dependent PnL drift and liquidation shortfalls. |
| Max leverage | **5x** (initial margin ≥ 20% of notional) | Conservative for an MVP with no insurance backstop beyond the creation gate. |
| Maintenance margin | **10% of notional** | Half the initial requirement — standard shape; gives liquidators room before equity hits zero. |
| Liquidation fee | **2.5% of notional**, paid from remaining equity to the liquidator | Enough to make liquidation bots profitable on testnet-scale positions. |
| vAMM depth | **quote reserve = 10 × TVL, floor 10,000 (virtual) USDC** | `new_idea.md` §1: depth must scale with TVL. 10× TVL means a trade of the whole market's collateral moves price ~10%, keeping price responsive but not trivially manipulable; the floor gives brand-new markets a usable curve. Depth rerates on deposit/withdraw (price-preserving scale of both reserves). |

## Capital gate → insurance fund

The market-creation gate (`100 USDC × (existing live markets + 1)`, per
`mvp_scaffold.md`) doubles as the **genesis bond** during the creation
challenge window. If the genesis proposal survives (undisputed, or vote
within A% of the proposal), the gate is **not refunded** — it converts into
the market's insurance fund, backing bad debt from liquidations. Refunding
it would make market-spam nearly free again (create, wait, withdraw), which
defeats the gate's purpose; converting it keeps the anti-spam property and
gives each market a bad-debt backstop. If the genesis dispute is lost (vote
outside A% of the proposal), the bond is forfeited to disputers and the
market still opens at the validator median (`new_idea.md` §6: always use
the best available information).
