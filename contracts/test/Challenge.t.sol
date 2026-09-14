// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "./utils/BaseTest.sol";
import {Market} from "../src/Market.sol";
import {Vault} from "../src/Vault.sol";
import {IResolver} from "../src/interfaces/IResolver.sol";

/// Phase 2 (implementation.md §4): the challenge/dispute state machine,
/// resolved by the TrustedResolver stand-in instead of real validator voting.
contract ChallengeTest is BaseTest {
    Market internal market;
    Vault internal vault;

    address internal challenger = makeAddr("challenger");
    address internal disputer = makeAddr("disputer");

    function setUp() public {
        market = deployStandaloneMarket(100e18);
        vault = market.vault();
        fund(market, alice, 100_000e6);
        fund(market, challenger, 100_000e6);
        fund(market, disputer, 100_000e6);
        // some TVL so bonds are TVL-scaled, and elapsed time so TWAP is real
        depositFor(market, alice, 10_000e6);
        vm.warp(block.timestamp + 1 hours);
    }

    function _file(uint256 claimWad) internal {
        vm.prank(challenger);
        market.fileChallenge(claimWad);
    }

    // ------------------------------------------------------------------
    // Filing / eligibility
    // ------------------------------------------------------------------

    function test_fileRequiresMinDivergence() public {
        vm.prank(challenger);
        vm.expectRevert(Market.DivergenceTooSmall.selector);
        market.fileChallenge(104e18); // 4% < X=5%

        _file(110e18); // 10% away: fine
        Market.Challenge memory c = market.getCurrentChallenge();
        assertEq(c.challenger, challenger);
        assertEq(c.claimWad, 110e18);
        assertEq(uint8(c.phase), uint8(Market.ChallengePhase.Open));
    }

    function test_bondScalesWithTvlAndDivergence() public {
        // TVL 10_000e6; 10% divergence → bps = 500 + 500*(1000-500)/2000 = 625
        // bond = 10_000e6 * 6.25% = 625e6
        _file(110e18);
        Market.Challenge memory c = market.getCurrentChallenge();
        assertEq(c.bond, 625e6);
        assertEq(vault.bondEscrow(), 625e6);
        assertVaultConservation(market);
    }

    function test_bondFloorOnEmptyMarket() public {
        Market empty = newMarket(IResolver(address(resolver)), "EMPTY", 100e18, false);
        usdc.mint(challenger, 1_000e6);
        address v = address(empty.vault());
        vm.startPrank(challenger);
        usdc.approve(v, type(uint256).max);
        vm.warp(block.timestamp + 1 hours);
        empty.fileChallenge(110e18);
        vm.stopPrank();
        assertEq(empty.getCurrentChallenge().bond, 100e6, "floor bond");
    }

    function test_eligibilityUsesTwapNotSpot() public {
        // push spot up ~20% in this block; TWAP still ~100
        depositFor(market, alice, 40_000e6);
        vm.prank(alice);
        market.openPosition(true, 10_000e6, 50_000);
        assertGt(market.markPrice(), 105e18);

        // a claim of 104 vs spot ~120 looks divergent, but vs TWAP 100 it
        // isn't — must revert
        vm.prank(challenger);
        vm.expectRevert(Market.DivergenceTooSmall.selector);
        market.fileChallenge(104e18);
    }

    /// §3: no concurrent challenges on one market, in any phase.
    function test_noConcurrentChallenges() public {
        _file(110e18);
        vm.prank(alice);
        vm.expectRevert(Market.ChallengeActive.selector);
        market.fileChallenge(120e18);

        // still blocked while disputed
        vm.prank(disputer);
        market.matchDispute();
        vm.prank(alice);
        vm.expectRevert(Market.ChallengeActive.selector);
        market.fileChallenge(120e18);
    }

    /// §3: a challenge does not freeze trading.
    function test_tradingStaysOpenDuringChallenge() public {
        _file(110e18);
        vm.prank(alice);
        market.openPosition(true, 100e6, 10_000);
        vm.prank(alice);
        market.closePosition();
    }

    // ------------------------------------------------------------------
    // Undisputed path (§6)
    // ------------------------------------------------------------------

    function test_resolveUndisputedTooEarlyReverts() public {
        _file(110e18);
        vm.expectRevert(Market.CutoffNotPassed.selector);
        market.resolveUndisputed();
    }

    function test_resolveUndisputedSnapsToClaimAndPartlyRefundsBond() public {
        uint256 balBefore = usdc.balanceOf(challenger);
        _file(110e18); // +10%, under the 20% undisputed move cap
        uint256 bond = market.getCurrentChallenge().bond;
        uint256 insBefore = vault.insuranceFund();
        vm.warp(block.timestamp + 24 hours);
        market.resolveUndisputed();

        assertApproxEqRel(market.markPrice(), 110e18, 1e6, "price snaps to claim");
        // HIGH-2 fix: undisputed repeg is no longer free — 50% of the bond is
        // forfeited to insurance, only the rest refunded.
        uint256 forfeit = bond / 2;
        assertEq(usdc.balanceOf(challenger), balBefore - forfeit, "half the bond forfeited");
        assertEq(vault.insuranceFund(), insBefore + forfeit, "forfeit went to insurance");
        assertEq(vault.bondEscrow(), 0);
        assertEq(uint8(market.getCurrentChallenge().phase), uint8(Market.ChallengePhase.None));
        assertVaultConservation(market);

        // MEDIUM-4 fix: cannot immediately re-file — cooldown blocks it.
        vm.expectRevert(Market.CooldownActive.selector);
        _file(90e18);
        // after the cooldown a fresh challenge is fine
        vm.warp(block.timestamp + 1 hours);
        _file(90e18);
    }

    function test_cannotDisputeAfterCutoff() public {
        _file(110e18);
        vm.warp(block.timestamp + 24 hours);
        vm.prank(disputer);
        vm.expectRevert(Market.CutoffPassed.selector);
        market.matchDispute();
    }

    // ------------------------------------------------------------------
    // Disputed path (§5/§6)
    // ------------------------------------------------------------------

    function _fileAndDispute(uint256 claimWad) internal returns (uint256 voteId) {
        _file(claimWad);
        vm.prank(disputer);
        market.matchDispute();
        return market.getCurrentChallenge().voteId;
    }

    function test_disputeEscrowsMatchingBond() public {
        _fileAndDispute(110e18);
        Market.Challenge memory c = market.getCurrentChallenge();
        assertEq(vault.bondEscrow(), 2 * c.bond);
        assertEq(c.disputer, disputer);
        assertEq(uint8(c.phase), uint8(Market.ChallengePhase.Disputed));
        assertVaultConservation(market);
    }

    function test_cannotResolveBeforeVoteFinalized() public {
        _fileAndDispute(110e18);
        vm.expectRevert(Market.VoteNotReady.selector);
        market.resolveWithVote();
    }

    function test_cannotResolveBeforeSnapBuffer() public {
        uint256 voteId = _fileAndDispute(110e18);
        vm.prank(admin);
        resolver.finalize(voteId, 109e18);
        // B = 2h buffer not elapsed yet
        vm.expectRevert(Market.VoteNotReady.selector);
        market.resolveWithVote();
    }

    /// Median within A% of claim: challenger takes both bonds.
    function test_challengerWinsWhenMedianNearClaim() public {
        uint256 balBefore = usdc.balanceOf(challenger);
        uint256 voteId = _fileAndDispute(110e18);
        uint256 bond = market.getCurrentChallenge().bond;

        vm.prank(admin);
        resolver.finalize(voteId, 112e18); // within 5% of 110
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();

        assertApproxEqRel(market.markPrice(), 112e18, 1e6, "resolves to median, not claim");
        assertEq(usdc.balanceOf(challenger), balBefore + bond, "challenger nets the disputer's bond");
        assertEq(vault.bondEscrow(), 0);
        assertVaultConservation(market);
    }

    /// Median outside A%: challenger forfeits to disputer — but the price
    /// STILL resolves to the median (§6's decoupling).
    function test_disputerWinsWhenMedianFarFromClaim() public {
        uint256 dBalBefore = usdc.balanceOf(disputer);
        uint256 cBalBefore = usdc.balanceOf(challenger);
        uint256 voteId = _fileAndDispute(110e18);
        uint256 bond = market.getCurrentChallenge().bond;

        vm.prank(admin);
        resolver.finalize(voteId, 98e18); // ~11% from 110: challenger overshot
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();

        assertApproxEqRel(market.markPrice(), 98e18, 1e6, "still resolves to median");
        assertEq(usdc.balanceOf(disputer), dBalBefore + bond, "disputer nets challenger's bond");
        assertEq(usdc.balanceOf(challenger), cBalBefore - bond, "challenger lost their bond");
        assertVaultConservation(market);
    }

    /// The §6 invariant, fuzzed: a disputed challenge always resolves to the
    /// validator median, never the raw claim, no matter how far off either is.
    function testFuzz_disputedAlwaysResolvesToMedian(uint256 claimWad, uint256 medianWad) public {
        claimWad = bound(claimWad, 106e18, 1_000e18); // ≥5% above twap 100 (or use below)
        medianWad = bound(medianWad, 1e15, 100_000e18);

        uint256 voteId = _fileAndDispute(claimWad);
        vm.prank(admin);
        resolver.finalize(voteId, medianWad);
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();

        assertApproxEqRel(market.markPrice(), medianWad, 1e8, "must resolve to median");
        assertEq(vault.bondEscrow(), 0, "escrow fully paid out");
        assertVaultConservation(market);
    }

    /// §5 finality: a resolved challenge cannot be re-resolved.
    function test_resolutionIsFinal() public {
        uint256 voteId = _fileAndDispute(110e18);
        vm.prank(admin);
        resolver.finalize(voteId, 110e18);
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();

        vm.expectRevert(Market.NoChallengeActive.selector);
        market.resolveWithVote();
        vm.expectRevert(Market.NoChallengeActive.selector);
        market.resolveUndisputed();
    }

    function test_challengeResultRecorded() public {
        uint256 voteId = _fileAndDispute(110e18);
        uint256 id = market.currentChallengeId();
        vm.prank(admin);
        resolver.finalize(voteId, 112e18);
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();

        (bool resolved, bool wasDisputed, bool challengerWon, uint256 priceWad,) = market.challengeResults(id);
        assertTrue(resolved);
        assertTrue(wasDisputed);
        assertTrue(challengerWon);
        assertEq(priceWad, 112e18);
    }
}
