// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IResolver} from "./interfaces/IResolver.sol";
import {ValidatorRegistry} from "./ValidatorRegistry.sol";

/// Blind, simultaneous validator vote (new_idea.md §5), as commit-reveal —
/// a vote submitted as a plain transaction is mempool-visible, so "blind"
/// requires committing keccak256(voteId, price, salt, voter) during the
/// commit window and revealing only after it closes (implementation.md §5).
///
/// Resolution value is the stake-weighted median of revealed votes. With one
/// validator (the MVP configuration) the median is just that validator's
/// vote — same code path, under-populated set (mvp_scaffold.md).
///
/// What validators vote on: the fair value of the asset AT THE MOMENT THE
/// CHALLENGE WAS FILED (`filedAt`), not the live price at vote time — see
/// new_idea.md §5 for why that is the only stable version of the question.
contract ValidatorVoting is Ownable, IResolver {
    error NotAuthorizedMarket();
    error NotValidator();
    error NoStake();
    error CommitClosed();
    error RevealNotOpen();
    error RevealClosed();
    error AlreadyCommitted();
    error NoCommit();
    error BadReveal();
    error AlreadyFinalized();
    error NotFinalized();
    error TooEarlyToFinalize();
    error TooManyVoters();

    struct Reveal {
        uint256 priceWad;
        uint256 stake;
    }

    struct Round {
        address market;
        uint256 challengeId;
        uint256 claimWad;
        uint256 refPriceWad; // zero-reveal fallback: status quo at file time
        uint64 filedAt;
        uint64 commitDeadline;
        uint64 revealDeadline;
        uint64 effectiveAt_; // finalize time + snap buffer B
        bool finalized;
        uint256 medianWad;
        uint256 commitCount;
        uint256 revealCount;
        address[] voters;
    }

    uint256 public constant MAX_VOTERS = 100;

    ValidatorRegistry public immutable registry;
    uint64 public immutable commitWindow; // Z/2 = 12h
    uint64 public immutable revealWindow; // Z/2 = 12h
    uint64 public immutable snapBuffer; // B = 2h

    mapping(address => bool) public authorizedMarket;
    mapping(address => bool) public marketAuthorizer; // the factory

    uint256 public roundCount;
    mapping(uint256 => Round) internal rounds;
    // roundId => validator => commitment hash
    mapping(uint256 => mapping(address => bytes32)) public commitments;
    // roundId => validator => stake snapshotted at commit time. Weighting by
    // reveal-time stake would let a validator watch others reveal, then top
    // up stake before revealing to overweight their own vote.
    mapping(uint256 => mapping(address => uint256)) public commitStakes;
    // roundId => validator => reveal
    mapping(uint256 => mapping(address => Reveal)) public reveals;

    event RoundStarted(
        uint256 indexed roundId,
        address indexed market,
        uint256 indexed challengeId,
        uint256 claimWad,
        uint64 filedAt,
        uint64 commitDeadline,
        uint64 revealDeadline
    );
    event Committed(uint256 indexed roundId, address indexed validator);
    event Revealed(uint256 indexed roundId, address indexed validator, uint256 priceWad, uint256 stake);
    event Finalized(uint256 indexed roundId, uint256 medianWad, uint256 revealCount, uint64 effectiveAt);

    constructor(
        address owner_,
        ValidatorRegistry registry_,
        uint64 commitWindow_,
        uint64 revealWindow_,
        uint64 snapBuffer_
    ) Ownable(owner_) {
        registry = registry_;
        commitWindow = commitWindow_;
        revealWindow = revealWindow_;
        snapBuffer = snapBuffer_;
    }

    // ------------------------------------------------------------------
    // Market authorization (spam prevention on validator attention)
    // ------------------------------------------------------------------

    function setMarketAuthorizer(address authorizer, bool allowed) external onlyOwner {
        marketAuthorizer[authorizer] = allowed;
    }

    function authorizeMarket(address market) external {
        if (msg.sender != owner() && !marketAuthorizer[msg.sender]) revert NotAuthorizedMarket();
        authorizedMarket[market] = true;
    }

    // ------------------------------------------------------------------
    // IResolver
    // ------------------------------------------------------------------

    function startVote(uint256 challengeId, uint256 claimWad, uint256 refPriceWad, uint64 filedAt)
        external
        returns (uint256 voteId)
    {
        if (!authorizedMarket[msg.sender]) revert NotAuthorizedMarket();
        voteId = ++roundCount;
        Round storage r = rounds[voteId];
        r.market = msg.sender;
        r.challengeId = challengeId;
        r.claimWad = claimWad;
        r.refPriceWad = refPriceWad;
        r.filedAt = filedAt;
        r.commitDeadline = uint64(block.timestamp) + commitWindow;
        r.revealDeadline = r.commitDeadline + revealWindow;
        emit RoundStarted(
            voteId, msg.sender, challengeId, claimWad, filedAt, r.commitDeadline, r.revealDeadline
        );
    }

    function isFinalized(uint256 voteId) external view returns (bool) {
        return rounds[voteId].finalized;
    }

    function median(uint256 voteId) external view returns (uint256) {
        Round storage r = rounds[voteId];
        if (!r.finalized) revert NotFinalized();
        return r.medianWad;
    }

    function effectiveAt(uint256 voteId) external view returns (uint64) {
        return rounds[voteId].effectiveAt_;
    }

    // ------------------------------------------------------------------
    // Commit / reveal
    // ------------------------------------------------------------------

    /// Commit hash: keccak256(abi.encode(voteId, priceWad, salt, voter)).
    /// Including the voter address stops commitment-copying; the salt keeps
    /// the price un-brute-forceable during the commit window.
    function commit(uint256 voteId, bytes32 commitment) external {
        Round storage r = rounds[voteId];
        if (!registry.isValidator(msg.sender)) revert NotValidator();
        uint256 stake = registry.stakeOf(msg.sender);
        if (stake == 0) revert NoStake();
        if (r.market == address(0) || block.timestamp >= r.commitDeadline) revert CommitClosed();
        if (commitments[voteId][msg.sender] != bytes32(0)) revert AlreadyCommitted();
        if (r.commitCount >= MAX_VOTERS) revert TooManyVoters();
        commitments[voteId][msg.sender] = commitment;
        commitStakes[voteId][msg.sender] = stake;
        r.commitCount++;
        registry.lockForVote(msg.sender);
        emit Committed(voteId, msg.sender);
    }

    function reveal(uint256 voteId, uint256 priceWad, bytes32 salt) external {
        Round storage r = rounds[voteId];
        if (block.timestamp < r.commitDeadline) revert RevealNotOpen();
        if (block.timestamp >= r.revealDeadline) revert RevealClosed();
        bytes32 c = commitments[voteId][msg.sender];
        if (c == bytes32(0)) revert NoCommit();
        if (keccak256(abi.encode(voteId, priceWad, salt, msg.sender)) != c || priceWad == 0) {
            revert BadReveal();
        }
        delete commitments[voteId][msg.sender];
        reveals[voteId][msg.sender] = Reveal({priceWad: priceWad, stake: commitStakes[voteId][msg.sender]});
        delete commitStakes[voteId][msg.sender];
        r.voters.push(msg.sender);
        r.revealCount++;
        registry.releaseVoteLock(msg.sender);
        emit Revealed(voteId, msg.sender, priceWad, reveals[voteId][msg.sender].stake);
    }

    /// A validator who committed but missed the reveal window unlocks their
    /// stake here; their commitment simply doesn't count.
    function releaseUnrevealed(uint256 voteId) external {
        Round storage r = rounds[voteId];
        if (block.timestamp < r.revealDeadline) revert RevealClosed();
        if (commitments[voteId][msg.sender] == bytes32(0)) revert NoCommit();
        delete commitments[voteId][msg.sender];
        registry.releaseVoteLock(msg.sender);
    }

    /// Compute the stake-weighted median once the reveal window closes.
    /// V_med is public from this moment (new_idea.md §5); the market snaps
    /// the price only after the B-hour buffer (`effectiveAt`).
    ///
    /// Zero reveals: fall back to the challenge-time reference price so the
    /// challenge still resolves deterministically — the status-quo outcome.
    /// (Quorum-failure policy must be revisited before open validator
    /// distribution, per new_idea.md §5/§9.)
    function finalize(uint256 voteId) external {
        Round storage r = rounds[voteId];
        if (r.market == address(0)) revert NotFinalized();
        if (r.finalized) revert AlreadyFinalized();
        // may finalize early if every committed validator has revealed
        if (block.timestamp < r.revealDeadline && (r.commitCount == 0 || r.revealCount < r.commitCount)) {
            revert TooEarlyToFinalize();
        }
        r.medianWad = r.revealCount == 0 ? r.refPriceWad : _stakeWeightedMedian(voteId);
        r.finalized = true;
        r.effectiveAt_ = uint64(block.timestamp) + snapBuffer;
        emit Finalized(voteId, r.medianWad, r.revealCount, r.effectiveAt_);
    }

    function getRound(uint256 voteId)
        external
        view
        returns (
            address market,
            uint256 challengeId,
            uint256 claimWad,
            uint64 filedAt,
            uint64 commitDeadline,
            uint64 revealDeadline,
            bool finalized,
            uint256 medianWad,
            uint256 commitCount,
            uint256 revealCount
        )
    {
        Round storage r = rounds[voteId];
        return (
            r.market,
            r.challengeId,
            r.claimWad,
            r.filedAt,
            r.commitDeadline,
            r.revealDeadline,
            r.finalized,
            r.medianWad,
            r.commitCount,
            r.revealCount
        );
    }

    /// Smallest revealed price at which cumulative stake reaches half of the
    /// total revealed stake — the value a >50% honest stake majority controls
    /// (the sharp threshold implementation.md §3's simulations confirmed).
    function _stakeWeightedMedian(uint256 voteId) internal view returns (uint256) {
        Round storage r = rounds[voteId];
        uint256 n = r.voters.length;
        uint256[] memory prices = new uint256[](n);
        uint256[] memory stakes = new uint256[](n);
        uint256 totalStake;
        for (uint256 i = 0; i < n; i++) {
            Reveal memory rv = reveals[voteId][r.voters[i]];
            // insertion sort by price
            uint256 j = i;
            while (j > 0 && prices[j - 1] > rv.priceWad) {
                prices[j] = prices[j - 1];
                stakes[j] = stakes[j - 1];
                j--;
            }
            prices[j] = rv.priceWad;
            stakes[j] = rv.stake;
            totalStake += rv.stake;
        }
        uint256 cum;
        for (uint256 i = 0; i < n; i++) {
            cum += stakes[i];
            if (2 * cum >= totalStake) return prices[i];
        }
        return prices[n - 1]; // unreachable, defensive
    }
}
