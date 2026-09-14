// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IResolver} from "./interfaces/IResolver.sol";

/// Phase-2 stand-in for validator voting (implementation.md §4 step 2): the
/// owner posts the median directly. Exists to prove the Market's challenge
/// state machine in isolation; phase 3 swaps in ValidatorVoting under the
/// same IResolver interface. Also usable on testnet before real voting ships.
contract TrustedResolver is Ownable, IResolver {
    struct Vote {
        address market;
        uint256 challengeId;
        uint256 claimWad;
        uint256 refPriceWad;
        uint64 filedAt;
        bool finalized;
        uint256 medianWad;
        uint64 effectiveAt_;
    }

    uint64 public immutable snapBuffer; // B hours between finalize and snap

    uint256 public voteCount;
    mapping(uint256 => Vote) public votes;

    event VoteStarted(uint256 indexed voteId, address indexed market, uint256 challengeId, uint256 claimWad);
    event VoteFinalized(uint256 indexed voteId, uint256 medianWad, uint64 effectiveAt);

    constructor(address owner_, uint64 snapBuffer_) Ownable(owner_) {
        snapBuffer = snapBuffer_;
    }

    /// The trusted stand-in doesn't gate vote starters; no-op.
    function authorizeMarket(address) external {}

    function startVote(uint256 challengeId, uint256 claimWad, uint256 refPriceWad, uint64 filedAt)
        external
        returns (uint256 voteId)
    {
        voteId = ++voteCount;
        votes[voteId] = Vote({
            market: msg.sender,
            challengeId: challengeId,
            claimWad: claimWad,
            refPriceWad: refPriceWad,
            filedAt: filedAt,
            finalized: false,
            medianWad: 0,
            effectiveAt_: 0
        });
        emit VoteStarted(voteId, msg.sender, challengeId, claimWad);
    }

    /// Owner-only stand-in for the validator median.
    function finalize(uint256 voteId, uint256 medianWad) external onlyOwner {
        Vote storage v = votes[voteId];
        require(v.market != address(0), "no vote");
        require(!v.finalized, "finalized");
        require(medianWad > 0, "zero median");
        v.finalized = true;
        v.medianWad = medianWad;
        v.effectiveAt_ = uint64(block.timestamp) + snapBuffer;
        emit VoteFinalized(voteId, medianWad, v.effectiveAt_);
    }

    function isFinalized(uint256 voteId) external view returns (bool) {
        return votes[voteId].finalized;
    }

    function median(uint256 voteId) external view returns (uint256) {
        Vote storage v = votes[voteId];
        require(v.finalized, "not finalized");
        return v.medianWad;
    }

    function effectiveAt(uint256 voteId) external view returns (uint64) {
        return votes[voteId].effectiveAt_;
    }
}
