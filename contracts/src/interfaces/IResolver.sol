// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// Resolution backend for disputed challenges. Phase 2 uses a trusted
/// stand-in (owner sets the median directly); phase 3 swaps in commit-reveal
/// validator voting under this same interface (implementation.md §4).
interface IResolver {
    /// Called by a Market when a challenge is disputed. Starts a vote and
    /// returns its id. `refPriceWad` is the challenge-time TWAP — the neutral
    /// fallback price if a vote round ends with zero reveals (so a dead vote
    /// can never brick a market).
    function startVote(uint256 challengeId, uint256 claimWad, uint256 refPriceWad, uint64 filedAt)
        external
        returns (uint256 voteId);

    /// True once a final median is available.
    function isFinalized(uint256 voteId) external view returns (bool);

    /// The stake-weighted median vote (wad price). Reverts if not finalized.
    function median(uint256 voteId) external view returns (uint256);

    /// Earliest timestamp at which the market may snap to the median — vote
    /// close + the B-hour mechanical buffer (new_idea.md §5/§6).
    function effectiveAt(uint256 voteId) external view returns (uint64);

    /// Allow `market` to start votes. Called by the factory at market
    /// creation; resolvers that don't gate callers may no-op.
    function authorizeMarket(address market) external;
}

/// Factory hooks: platform-wide concurrent-challenge cap K (new_idea.md §8)
/// and live-market counting for the capital gate.
interface IMarketFactory {
    function onChallengeOpened() external; // reverts when the cap K is full
    function onChallengeClosed() external;
    function onMarketLive() external;
}
