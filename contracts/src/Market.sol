// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {mulDiv} from "@prb/math/src/Common.sol";

import {Vamm} from "./Vamm.sol";
import {Vault} from "./Vault.sol";
import {IResolver, IMarketFactory} from "./interfaces/IResolver.sol";
import {IVammDeployer, IVaultDeployer} from "./interfaces/IDeployers.sol";

/// One synthetic market: owns a Vamm + Vault pair, exposes trade entrypoints,
/// and holds the challenge state machine (new_idea.md §3, §4, §6).
///
/// Numbers this deployment uses for the spec's named placeholders are in
/// docs/parameters.md; every one is a constructor parameter here, not a
/// hardcode.
contract Market is ReentrancyGuard {
    uint256 internal constant WAD = 1e18;
    uint256 internal constant USDC_TO_WAD = 1e12;
    uint256 internal constant BPS = 10_000;

    // ------------------------------------------------------------------
    // Types
    // ------------------------------------------------------------------

    enum Status {
        Genesis, // starting-price proposal pending (new_idea.md §1) — no trading yet
        Live // trading open (challenges do NOT pause trading, §3)
    }

    enum ChallengePhase {
        None,
        Open, // filed, waiting for a dispute or the cutoff
        Disputed // bond matched, validator vote in flight
    }

    struct Params {
        uint16 tradeFeeBps; // 10 = 0.1% of notional, to insurance fund
        uint16 initialMarginBps; // 2000 = min 20% margin (max 5x leverage)
        uint16 maintenanceMarginBps; // 1000 = liquidatable under 10%
        uint16 liqFeeBps; // 250 = 2.5% of notional to liquidator
        uint16 minDivergenceBps; // X% = 500
        uint16 accuracyBps; // A% = 500
        uint16 baseBondBps; // Y% base = 500
        uint16 maxBondBps; // Y% max = 1000
        uint16 maxBondDivergenceBps; // divergence where bond hits max = 2500
        uint64 disputeWindow; // C = 24h: dispute cutoff & undisputed acceptance
        uint96 bondFloor; // 100e6 — challenges on empty markets aren't free
        uint16 depthFactor; // vAMM quote depth = 10 x TVL
        uint96 minQuoteDepth; // 10_000e18 wad floor for brand-new markets
        uint32 twapWindow; // 30 min — eligibility reads TWAP, not spot
        // --- anti-extraction controls on the optimistic/undisputed path
        // (audit HIGH-2 / MEDIUM-4): the undisputed path lets the challenger
        // set price to their own claim, so it must not be free, unbounded, or
        // repeatable at will.
        uint16 maxUndisputedMoveBps; // cap on how far ONE undisputed resolution may move price (e.g. 2000 = 20%)
        uint16 undisputedForfeitBps; // portion of the bond forfeited to insurance on any undisputed repeg (e.g. 5000 = 50%)
        uint32 challengeCooldown; // min seconds between one challenge resolving and the next being fileable
    }

    struct Challenge {
        address challenger;
        uint256 claimWad; // claimed fair price
        uint256 priceAtFile; // TWAP when filed (recorded for validators/UI)
        uint256 bond; // 6-dec USDC, escrowed
        uint64 filedAt;
        uint64 disputeCutoff;
        bool isGenesis;
        ChallengePhase phase;
        address disputer; // EOA or DisputePool that matched the bond
        uint256 voteId; // resolver vote id once disputed
    }

    struct ChallengeResult {
        bool resolved;
        bool wasDisputed;
        bool challengerWon; // undisputed counts as a win
        uint256 resolvedPriceWad;
        uint256 payout; // 6-dec paid to the winning side (both bonds if disputed)
    }

    // ------------------------------------------------------------------
    // State
    // ------------------------------------------------------------------

    error NotLive();
    error NotGenesis();
    error BadArgument();
    error PositionDirection();
    error UnderMargined();
    error NoPosition();
    error NotLiquidatable();
    error ChallengeActive();
    error NoChallengeActive();
    error DivergenceTooSmall();
    error CutoffPassed();
    error CutoffNotPassed();
    error VoteNotReady();
    error NotionalTooLarge();
    error OnlyFactory();
    error CooldownActive();

    IERC20 public immutable token;
    Vamm public immutable vamm;
    Vault public immutable vault;
    IResolver public immutable resolver;
    address public immutable factory; // address(0) when standalone (tests)
    Params public params;
    string public assetName; // what real-world thing this market pegs

    Status public status;
    uint256 public challengeCount; // ids are 1-based; 1 is genesis when factory-created
    Challenge public currentChallenge;
    uint256 public currentChallengeId;
    mapping(uint256 => ChallengeResult) public challengeResults;
    uint64 public lastResolvedAt; // when the most recent (non-genesis) challenge resolved — gates the cooldown

    // ------------------------------------------------------------------
    // Events (indexer-facing)
    // ------------------------------------------------------------------

    event Deposited(address indexed trader, uint256 amount);
    event Withdrawn(address indexed trader, uint256 amount);
    event PositionOpened(
        address indexed trader, bool isLong, uint256 margin, uint256 notionalWad, int256 newBaseSize, uint256 price
    );
    event PositionClosed(address indexed trader, int256 pnlWad, uint256 price);
    event MarginAdded(address indexed trader, uint256 amount);
    event Liquidated(address indexed trader, address indexed liquidator, int256 pnlWad, uint256 price);
    event ChallengeFiled(
        uint256 indexed challengeId, address indexed challenger, uint256 claimWad, uint256 priceAtFile, uint256 bond, uint64 disputeCutoff, bool isGenesis
    );
    event ChallengeDisputed(uint256 indexed challengeId, address indexed disputer, uint256 voteId);
    event ChallengeResolved(
        uint256 indexed challengeId, bool wasDisputed, bool challengerWon, uint256 resolvedPriceWad, uint256 payout
    );
    event MarketWentLive(uint256 startingPriceWad);

    constructor(
        IERC20 token_,
        Params memory params_,
        IResolver resolver_,
        address factory_,
        string memory assetName_,
        uint256 initialPriceWad,
        bool genesis_,
        address vammDeployer_,
        address vaultDeployer_
    ) {
        if (initialPriceWad == 0) revert BadArgument();
        token = token_;
        params = params_;
        resolver = resolver_;
        factory = factory_;
        assetName = assetName_;
        // deploy Vamm/Vault via external helpers so their creation bytecode
        // stays out of this contract's initcode (keeps MarketDeployer under
        // the EIP-170 limit). Both are bound to address(this) as the market.
        vamm = Vamm(IVammDeployer(vammDeployer_).deploy(address(this), initialPriceWad, params_.minQuoteDepth));
        vault = Vault(IVaultDeployer(vaultDeployer_).deploy(address(token_), address(this)));
        if (genesis_) {
            status = Status.Genesis;
            // the genesis challenge itself is filed by the factory via
            // initGenesis(), which escrows the creation gate as the bond
        } else {
            status = Status.Live;
            emit MarketWentLive(initialPriceWad);
        }
    }

    // ------------------------------------------------------------------
    // Genesis (new_idea.md §1: creation reuses the challenge machinery)
    // ------------------------------------------------------------------

    /// Factory-only: file the genesis price proposal as challenge #1, bonded
    /// by the creation gate (already approved from factory to the vault).
    function initGenesis(address creator, uint256 gateAmount) external {
        if (msg.sender != factory) revert OnlyFactory();
        if (status != Status.Genesis || currentChallengeId != 0) revert NotGenesis();
        vault.escrowBond(factory, gateAmount);
        uint256 priceWad = vamm.price();
        uint256 id = ++challengeCount;
        currentChallengeId = id;
        currentChallenge = Challenge({
            challenger: creator,
            claimWad: priceWad,
            priceAtFile: priceWad,
            bond: gateAmount,
            filedAt: uint64(block.timestamp),
            disputeCutoff: uint64(block.timestamp) + params.disputeWindow,
            isGenesis: true,
            phase: ChallengePhase.Open,
            disputer: address(0),
            voteId: 0
        });
        emit ChallengeFiled(id, creator, priceWad, priceWad, gateAmount, currentChallenge.disputeCutoff, true);
    }

    // ------------------------------------------------------------------
    // Collateral
    // ------------------------------------------------------------------

    function deposit(uint256 amount) external nonReentrant {
        if (amount == 0) revert BadArgument();
        vault.deposit(msg.sender, amount);
        _syncDepth();
        emit Deposited(msg.sender, amount);
    }

    function withdraw(uint256 amount) external nonReentrant {
        if (amount == 0) revert BadArgument();
        vault.withdraw(msg.sender, amount);
        _syncDepth();
        emit Withdrawn(msg.sender, amount);
    }

    // ------------------------------------------------------------------
    // Trading (open during challenges by design, §3)
    // ------------------------------------------------------------------

    /// Open or increase a position using margin already sitting in free
    /// collateral. `leverageBps` is notional/margin in bps (10_000 = 1x).
    function openPosition(bool isLong, uint256 margin, uint256 leverageBps) external nonReentrant {
        if (status != Status.Live) revert NotLive();
        if (margin == 0 || leverageBps < BPS) revert BadArgument();
        _executeOpen(msg.sender, isLong, margin, leverageBps);
    }

    /// One-step trade: pull `margin` (plus the trade fee) straight from the
    /// wallet and open the position in a single transaction — no separate
    /// deposit step. Needs a one-time token approval to the vault. This is the
    /// "just go long/short" path; `openPosition` remains for trading against
    /// already-deposited collateral.
    function depositAndOpen(bool isLong, uint256 margin, uint256 leverageBps) external nonReentrant {
        if (status != Status.Live) revert NotLive();
        if (margin == 0 || leverageBps < BPS) revert BadArgument();
        // pull exactly margin + fee so nothing is left stranded in free
        uint256 notional = mulDiv(margin * USDC_TO_WAD, leverageBps, BPS);
        uint256 fee = _ceilTo6(mulDiv(notional, params.tradeFeeBps, BPS));
        vault.deposit(msg.sender, margin + fee);
        _syncDepth();
        emit Deposited(msg.sender, margin + fee);
        _executeOpen(msg.sender, isLong, margin, leverageBps);
    }

    /// Shared open logic. Assumes `trader` already has `margin` + fee in free
    /// collateral. Fee → insurance, margin → position; opens/increases against
    /// the curve and enforces the initial-margin ratio on the merged position.
    function _executeOpen(address trader, bool isLong, uint256 margin, uint256 leverageBps) internal {
        uint256 maxLeverageBps = BPS * BPS / params.initialMarginBps;
        if (leverageBps > maxLeverageBps) revert UnderMargined();

        uint256 notional = mulDiv(margin * USDC_TO_WAD, leverageBps, BPS);
        // single-trade size cap: <= 10% of quote depth, bounds slippage and
        // keeps exact-out swaps well away from draining virtual reserves
        if (notional > vamm.quoteReserve() / 10) revert NotionalTooLarge();

        uint256 fee = _ceilTo6(mulDiv(notional, params.tradeFeeBps, BPS));
        vault.chargeFee(trader, fee);
        vault.lockMargin(trader, margin);

        Vault.Position memory p = vault.positions(trader);
        if (p.baseSize != 0 && (p.baseSize > 0) != isLong) revert PositionDirection();

        int256 newSize;
        if (isLong) {
            uint256 baseOut = vamm.buyBase(notional);
            newSize = p.baseSize + int256(baseOut);
        } else {
            uint256 baseIn = vamm.sellBaseExactOut(notional);
            newSize = p.baseSize - int256(baseIn);
        }
        uint256 newNotional = p.openNotional + notional;

        // initial-margin check on the merged position
        if (p.margin * USDC_TO_WAD < mulDiv(newNotional, params.initialMarginBps, BPS)) {
            revert UnderMargined();
        }
        vault.setPosition(trader, newSize, newNotional);
        _syncDepth(); // the fee left TVL; keep depth tracking real collateral
        emit PositionOpened(trader, isLong, margin, notional, newSize, vamm.price());
    }

    /// Close the full position at the curve price; realized PnL settles
    /// through the vault's pnl pool. Proceeds land in free collateral.
    function closePosition() external nonReentrant {
        if (status != Status.Live) revert NotLive();
        _closeAndSettle(msg.sender);
    }

    /// One-step exit: close the position AND withdraw all free collateral
    /// (proceeds + anything previously deposited) back to the wallet.
    function closeAndWithdraw() external nonReentrant {
        if (status != Status.Live) revert NotLive();
        _closeAndSettle(msg.sender);
        uint256 free = vault.freeCollateral(msg.sender);
        if (free > 0) {
            vault.withdraw(msg.sender, free);
            emit Withdrawn(msg.sender, free);
        }
    }

    function _closeAndSettle(address trader) internal {
        (int256 pnlWad, uint256 closeNotional) = _closeOnCurve(trader);
        uint256 fee = _ceilTo6(mulDiv(closeNotional, params.tradeFeeBps, BPS));
        vault.settleClose(trader, pnlWad, fee, 0, address(0));
        _syncDepth();
        emit PositionClosed(trader, pnlWad, vamm.price());
    }

    /// Top up a position's margin from free collateral (avoid liquidation).
    function addMargin(uint256 amount) external nonReentrant {
        if (amount == 0) revert BadArgument();
        Vault.Position memory p = vault.positions(msg.sender);
        if (p.baseSize == 0) revert NoPosition();
        vault.lockMargin(msg.sender, amount);
        emit MarginAdded(msg.sender, amount);
    }

    /// Anyone may liquidate a position whose equity is under maintenance
    /// margin at the current curve price. Liquidator earns liqFeeBps of the
    /// close notional out of the position's remaining equity.
    function liquidate(address trader) external nonReentrant {
        if (status != Status.Live) revert NotLive();
        if (!vault.isLiquidatable(trader, vamm.price(), uint256(params.maintenanceMarginBps) * WAD / BPS)) {
            revert NotLiquidatable();
        }
        (int256 pnlWad, uint256 closeNotional) = _closeOnCurve(trader);
        uint256 fee = _ceilTo6(mulDiv(closeNotional, params.tradeFeeBps, BPS));
        uint256 liqFee = _ceilTo6(mulDiv(closeNotional, params.liqFeeBps, BPS));
        vault.settleClose(trader, pnlWad, fee, liqFee, msg.sender);
        _syncDepth();
        emit Liquidated(trader, msg.sender, pnlWad, vamm.price());
    }

    // ------------------------------------------------------------------
    // Challenge state machine (§3, §4, §6)
    // ------------------------------------------------------------------

    /// File a price challenge: claim a fair value >= X% away from the TWAP,
    /// bond Y% of TVL (divergence-scaled, floored). At most one open
    /// challenge per market; the market keeps trading.
    function fileChallenge(uint256 claimWad) external nonReentrant {
        if (status != Status.Live) revert NotLive();
        if (currentChallenge.phase != ChallengePhase.None) revert ChallengeActive();
        if (claimWad == 0) revert BadArgument();
        // MEDIUM-4 fix: rate-limit challenges so a market can't be kept
        // permanently under challenge and walked cycle after cycle.
        if (block.timestamp < lastResolvedAt + params.challengeCooldown) revert CooldownActive();

        // TWAP, not spot: a flash manipulation this block can't create
        // eligibility (implementation.md §5)
        uint256 refPrice = vamm.twap(params.twapWindow);
        uint256 divergenceBps = _divergenceBps(claimWad, refPrice);
        if (divergenceBps < params.minDivergenceBps) revert DivergenceTooSmall();

        uint256 bond = _bondFor(divergenceBps);
        if (factory != address(0)) IMarketFactory(factory).onChallengeOpened();
        vault.escrowBond(msg.sender, bond);

        uint256 id = ++challengeCount;
        currentChallengeId = id;
        currentChallenge = Challenge({
            challenger: msg.sender,
            claimWad: claimWad,
            priceAtFile: refPrice,
            bond: bond,
            filedAt: uint64(block.timestamp),
            disputeCutoff: uint64(block.timestamp) + params.disputeWindow,
            isGenesis: false,
            phase: ChallengePhase.Open,
            disputer: address(0),
            voteId: 0
        });
        emit ChallengeFiled(id, msg.sender, claimWad, refPrice, bond, currentChallenge.disputeCutoff, false);
    }

    /// Match the challenge bond, sending the decision to the validators.
    /// Callable by an individual or by a DisputePool that filled up.
    function matchDispute() external nonReentrant {
        Challenge storage c = currentChallenge;
        if (c.phase != ChallengePhase.Open) revert NoChallengeActive();
        if (block.timestamp >= c.disputeCutoff) revert CutoffPassed();
        vault.escrowBond(msg.sender, c.bond);
        c.phase = ChallengePhase.Disputed;
        c.disputer = msg.sender;
        c.voteId = resolver.startVote(currentChallengeId, c.claimWad, c.priceAtFile, c.filedAt);
        emit ChallengeDisputed(currentChallengeId, msg.sender, c.voteId);
    }

    /// Optimistic path (§6 "Undisputed"): nobody matched the bond before the
    /// cutoff — the market snaps to the claimed price after C hours.
    function resolveUndisputed() external nonReentrant {
        Challenge storage c = currentChallenge;
        if (c.phase != ChallengePhase.Open) revert NoChallengeActive();
        if (block.timestamp < c.disputeCutoff) revert CutoffNotPassed();

        // HIGH-2 fix: the challenger controls this price (it snaps to their
        // own claim), so bound how far a single undisputed resolution may move
        // the mark. A claim beyond the cap resolves to the capped price, not
        // the raw claim — a bigger correction must go through a validator vote.
        // Genesis has claim == current price, so this is a no-op there.
        uint256 resolvedPrice = _capUndisputedMove(c.claimWad);

        vamm.repegPrice(resolvedPrice);
        uint256 payout;
        if (c.isGenesis) {
            // accepted genesis: the gate is not refunded — it converts into
            // this market's insurance fund (docs/parameters.md)
            vault.escrowToInsurance(c.bond);
        } else {
            // HIGH-2 fix: an undisputed repeg is no longer free. A portion of
            // the bond is forfeited to the insurance fund (which backs the
            // counterparties this repeg re-marks); the rest is refunded. This
            // makes self-determined price extraction cost real money every
            // cycle instead of nothing.
            uint256 forfeit = mulDiv(c.bond, params.undisputedForfeitBps, BPS);
            if (forfeit > 0) vault.escrowToInsurance(forfeit);
            payout = c.bond - forfeit;
            if (payout > 0) vault.payFromEscrow(c.challenger, payout);
        }
        _finalizeChallenge(true, false, resolvedPrice, payout);
    }

    /// Clamp `claimWad` to within `maxUndisputedMoveBps` of the current mark.
    function _capUndisputedMove(uint256 claimWad) internal view returns (uint256) {
        uint256 current = vamm.price();
        uint256 maxMove = mulDiv(current, params.maxUndisputedMoveBps, BPS);
        if (claimWad > current) {
            uint256 ceiling = current + maxMove;
            return claimWad > ceiling ? ceiling : claimWad;
        } else {
            uint256 floorPrice = current > maxMove ? current - maxMove : 1;
            return claimWad < floorPrice ? floorPrice : claimWad;
        }
    }

    /// Disputed path (§5/§6): once the vote is finalized and the B-hour
    /// buffer has passed, snap to the validator median — always the median,
    /// never the raw claim. Bond outcome depends on whether the median landed
    /// within A% of the claim.
    function resolveWithVote() external nonReentrant {
        Challenge storage c = currentChallenge;
        if (c.phase != ChallengePhase.Disputed) revert NoChallengeActive();
        if (!resolver.isFinalized(c.voteId) || block.timestamp < resolver.effectiveAt(c.voteId)) {
            revert VoteNotReady();
        }
        uint256 medianWad = resolver.median(c.voteId);

        vamm.repegPrice(medianWad); // the invariant: disputed always resolves to the median

        bool challengerWon = _divergenceBps(medianWad, c.claimWad) <= params.accuracyBps;
        uint256 payout = 2 * c.bond; // winner takes own bond back + loser's
        if (challengerWon) {
            if (c.isGenesis) {
                // creator was right: gate still converts to insurance, and the
                // disputer's forfeited bond is the creator's reward
                vault.escrowToInsurance(c.bond);
                vault.payFromEscrow(c.challenger, c.bond);
                payout = c.bond;
            } else {
                vault.payFromEscrow(c.challenger, payout);
            }
        } else {
            vault.payFromEscrow(c.disputer, payout);
        }
        _finalizeChallenge(challengerWon, true, medianWad, payout);
    }

    function _finalizeChallenge(bool challengerWon, bool wasDisputed, uint256 priceWad, uint256 payout) internal {
        challengeResults[currentChallengeId] = ChallengeResult({
            resolved: true,
            wasDisputed: wasDisputed,
            challengerWon: challengerWon,
            resolvedPriceWad: priceWad,
            payout: payout
        });
        bool wasGenesis = currentChallenge.isGenesis;
        delete currentChallenge;
        emit ChallengeResolved(currentChallengeId, wasDisputed, challengerWon, priceWad, payout);
        if (wasGenesis) {
            status = Status.Live;
            emit MarketWentLive(priceWad);
            if (factory != address(0)) IMarketFactory(factory).onMarketLive();
        } else {
            lastResolvedAt = uint64(block.timestamp); // starts the re-challenge cooldown
            if (factory != address(0)) IMarketFactory(factory).onChallengeClosed();
        }
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------

    function markPrice() external view returns (uint256) {
        return vamm.price();
    }

    function tvl() public view returns (uint256) {
        return vault.totalFree() + vault.totalMargin();
    }

    /// Bond required to challenge at a given claim, for UIs.
    function requiredBond(uint256 claimWad) external view returns (uint256) {
        uint256 divergenceBps = _divergenceBps(claimWad, vamm.twap(params.twapWindow));
        if (divergenceBps < params.minDivergenceBps) revert DivergenceTooSmall();
        return _bondFor(divergenceBps);
    }

    function getCurrentChallenge() external view returns (Challenge memory) {
        return currentChallenge;
    }

    // ------------------------------------------------------------------
    // Internals
    // ------------------------------------------------------------------

    function _closeOnCurve(address trader) internal returns (int256 pnlWad, uint256 closeNotional) {
        Vault.Position memory p = vault.positions(trader);
        if (p.baseSize == 0) revert NoPosition();
        if (p.baseSize > 0) {
            // Longs close by selling base in; sellBase can never revert on
            // liquidity (quote out is asymptotically bounded by the reserve).
            uint256 quoteOut = vamm.sellBase(uint256(p.baseSize));
            pnlWad = int256(quoteOut) - int256(p.openNotional);
            closeNotional = quoteOut;
        } else {
            uint256 shortSize = uint256(-p.baseSize);
            // HIGH-1 fix: a large adverse (upward) repeg shrinks baseReserve,
            // and buyBaseExactOut reverts once shortSize >= baseReserve — which
            // would freeze the short's margin forever (unclosable AND
            // un-liquidatable). When the curve is too shallow to buy the size
            // back, settle at the mark price directly instead of swapping. This
            // only ever triggers when price has risen far enough that the short
            // is deeply underwater, so it always resolves to a full-margin loss
            // (settleClose caps the loss at margin) — never a path a winning
            // short can take, so there's nothing to game.
            if (shortSize >= vamm.baseReserve()) {
                uint256 markNotional = mulDiv(shortSize, vamm.price(), WAD);
                pnlWad = int256(p.openNotional) - int256(markNotional);
                closeNotional = markNotional;
            } else {
                uint256 quoteIn = vamm.buyBaseExactOut(shortSize);
                pnlWad = int256(p.openNotional) - int256(quoteIn);
                closeNotional = quoteIn;
            }
        }
    }

    /// Divergence of `a` from reference `b`, in bps of `b`.
    function _divergenceBps(uint256 a, uint256 b) internal pure returns (uint256) {
        uint256 diff = a > b ? a - b : b - a;
        return mulDiv(diff, BPS, b);
    }

    /// Divergence-scaled bond (implementation.md §3): baseBondBps at the
    /// eligibility threshold, rising linearly to maxBondBps at
    /// maxBondDivergenceBps, floored at bondFloor.
    function _bondFor(uint256 divergenceBps) internal view returns (uint256) {
        Params memory pr = params;
        uint256 bps;
        if (divergenceBps >= pr.maxBondDivergenceBps) {
            bps = pr.maxBondBps;
        } else {
            bps = pr.baseBondBps
                + mulDiv(
                    uint256(pr.maxBondBps) - pr.baseBondBps,
                    divergenceBps - pr.minDivergenceBps,
                    uint256(pr.maxBondDivergenceBps) - pr.minDivergenceBps
                );
        }
        uint256 bond = mulDiv(tvl(), bps, BPS);
        return bond < pr.bondFloor ? pr.bondFloor : bond;
    }

    /// vAMM quote depth tracks TVL (new_idea.md §1): depthFactor x TVL,
    /// floored so a brand-new market still has a usable curve.
    function _syncDepth() internal {
        uint256 target = uint256(params.depthFactor) * tvl() * USDC_TO_WAD;
        if (target < params.minQuoteDepth) target = params.minQuoteDepth;
        vamm.rerateDepth(target);
    }

    function _ceilTo6(uint256 wad) internal pure returns (uint256) {
        return (wad + USDC_TO_WAD - 1) / USDC_TO_WAD;
    }
}
