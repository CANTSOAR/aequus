// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {mulDiv} from "@prb/math/src/Common.sol";

import {Market} from "./Market.sol";

/// Crowdfunded matching bonds (new_idea.md §4): anyone can back a dispute
/// without fronting the whole bond. One pool serves one market, across all of
/// its (strictly sequential) challenges.
///
/// Lifecycle per challenge:
///  - while the challenge is Open, deposits accumulate (capped at the bond);
///  - at 100%, `activate()` matches the bond — the pool becomes the disputer
///    and depositors now bear real loss risk;
///  - validators against the challenger → claims pay `deposit + (deposit /
///    pool_total) * reward` — principal PLUS reward share, the exact formula
///    implementation.md §3 flags (an early sim paid reward-only and silently
///    destroyed the incentive);
///  - validators with the challenger → the pool's stake is forfeit, claims 0;
///  - never reached 100% (or someone else matched first) → deposits were
///    never at risk and are refundable in full.
///
/// Exact-balance property (implementation.md §6): total claims on a win are
/// exactly pool_total + reward (the last claimant sweeps rounding dust), and
/// exactly 0 on a loss.
contract DisputePool is ReentrancyGuard {
    using SafeERC20 for IERC20;

    error NothingToDo();
    error ChallengeNotOpen();
    error PastCutoff();
    error PoolNotFull();
    error AlreadyActivated();
    error NotActivated();
    error StillAtRisk();
    error NothingDeposited();
    error PoolLost();
    error NotRefundable();

    IERC20 public immutable token;
    Market public immutable market;

    struct Round {
        uint256 total; // deposits collected (== bond when activated)
        uint256 bond; // bond required, snapshotted at first deposit
        bool activated;
        uint256 rewardRemaining; // on a win: loser's bond left to distribute
        uint256 unclaimedDeposits; // principal not yet claimed/refunded
        bool payoutReceived;
        mapping(address => uint256) deposits;
    }

    mapping(uint256 => Round) internal rounds; // challengeId => round

    event Deposited(uint256 indexed challengeId, address indexed backer, uint256 amount, uint256 total, uint256 bond);
    event Activated(uint256 indexed challengeId, uint256 bond);
    event Claimed(uint256 indexed challengeId, address indexed backer, uint256 payout);
    event Refunded(uint256 indexed challengeId, address indexed backer, uint256 amount);

    constructor(IERC20 token_, Market market_) {
        token = token_;
        market = market_;
        // the pool escrows bonds into the market's vault when it activates
        token_.forceApprove(address(market_.vault()), type(uint256).max);
    }

    function depositsOf(uint256 challengeId, address backer) external view returns (uint256) {
        return rounds[challengeId].deposits[backer];
    }

    function roundInfo(uint256 challengeId)
        external
        view
        returns (uint256 total, uint256 bond, bool activated, uint256 rewardRemaining, uint256 unclaimedDeposits)
    {
        Round storage r = rounds[challengeId];
        return (r.total, r.bond, r.activated, r.rewardRemaining, r.unclaimedDeposits);
    }

    /// Back the dispute of the market's current open challenge. Contributions
    /// past 100% of the bond are trimmed.
    function deposit(uint256 amount) external nonReentrant {
        Market.Challenge memory c = market.getCurrentChallenge();
        uint256 id = market.currentChallengeId();
        if (c.phase != Market.ChallengePhase.Open) revert ChallengeNotOpen();
        if (block.timestamp >= c.disputeCutoff) revert PastCutoff();

        Round storage r = rounds[id];
        if (r.bond == 0) r.bond = c.bond;
        uint256 room = r.bond - r.total;
        if (room == 0) revert AlreadyActivated();
        if (amount > room) amount = room;
        if (amount == 0) revert NothingToDo();

        r.deposits[msg.sender] += amount;
        r.total += amount;
        r.unclaimedDeposits += amount;
        token.safeTransferFrom(msg.sender, address(this), amount);
        emit Deposited(id, msg.sender, amount, r.total, r.bond);
    }

    /// Once the pool holds 100% of the bond, anyone may trip it to actually
    /// match the dispute. From this point deposits are at risk.
    function activate() external nonReentrant {
        uint256 id = market.currentChallengeId();
        Round storage r = rounds[id];
        if (r.activated) revert AlreadyActivated();
        if (r.bond == 0 || r.total < r.bond) revert PoolNotFull();
        r.activated = true;
        market.matchDispute(); // escrows r.bond from this pool into the vault
        emit Activated(id, r.bond);
    }

    /// After a won dispute: deposit + proportional share of the challenger's
    /// forfeited bond. The final claimant receives all remaining reward, so
    /// payouts sum to exactly pool_total + reward.
    function claim(uint256 challengeId) external nonReentrant {
        Round storage r = rounds[challengeId];
        if (!r.activated) revert NotActivated();
        (bool resolved,, bool challengerWon,, uint256 payout) = market.challengeResults(challengeId);
        if (!resolved) revert StillAtRisk();
        if (challengerWon) revert PoolLost();

        uint256 d = r.deposits[msg.sender];
        if (d == 0) revert NothingDeposited();
        if (!r.payoutReceived) {
            // market paid us 2 x bond when it resolved; reward = payout - principal
            r.rewardRemaining = payout - r.total;
            r.payoutReceived = true;
        }

        r.deposits[msg.sender] = 0;
        r.unclaimedDeposits -= d;
        uint256 rewardShare = r.unclaimedDeposits == 0
            ? r.rewardRemaining // last claimant sweeps the rounding dust
            : mulDiv(d, payout - r.total, r.total); // (deposit / pool_total) * reward
        r.rewardRemaining -= rewardShare;
        uint256 out = d + rewardShare;
        token.safeTransfer(msg.sender, out);
        emit Claimed(challengeId, msg.sender, out);
    }

    /// Deposits that were never put at risk come back in full: the pool never
    /// filled before the cutoff, someone else matched the dispute directly,
    /// or the challenge resolved undisputed.
    function refund(uint256 challengeId) external nonReentrant {
        Round storage r = rounds[challengeId];
        if (r.activated) revert NotRefundable();

        bool over;
        if (market.currentChallengeId() != challengeId) {
            over = true; // market has moved on to a later challenge
        } else {
            Market.Challenge memory c = market.getCurrentChallenge();
            (bool resolved,,,,) = market.challengeResults(challengeId);
            // resolved (undisputed path), matched by someone else, or expired
            over = resolved || c.phase == Market.ChallengePhase.Disputed
                || block.timestamp >= c.disputeCutoff;
        }
        if (!over) revert NotRefundable();

        uint256 d = r.deposits[msg.sender];
        if (d == 0) revert NothingDeposited();
        r.deposits[msg.sender] = 0;
        r.unclaimedDeposits -= d;
        token.safeTransfer(msg.sender, d);
        emit Refunded(challengeId, msg.sender, d);
    }
}
