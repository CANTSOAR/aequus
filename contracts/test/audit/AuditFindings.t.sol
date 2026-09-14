// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "../utils/BaseTest.sol";
import {Market} from "../../src/Market.sol";
import {Vault} from "../../src/Vault.sol";
import {IResolver} from "../../src/interfaces/IResolver.sol";

/// Regression suite for the audit findings. Each of these started as an
/// exploit the auditor confirmed against the OLD code; they now assert the
/// FIX holds. The "verified good" conservation tests are kept as-is.
contract AuditFindingsTest is BaseTest {
    Market internal market;
    Vault internal vault;

    address internal attacker = makeAddr("attacker");
    address internal victim = makeAddr("victim");
    address internal disputer = makeAddr("disputer");

    function setUp() public {
        market = deployStandaloneMarket(100e18); // price = 100
        vault = market.vault();
        fund(market, attacker, 1_000_000e6);
        fund(market, victim, 1_000_000e6);
        fund(market, disputer, 1_000_000e6);
    }

    // ------------------------------------------------------------------
    // HIGH-1 (FIXED): a large adverse repeg used to shrink baseReserve below
    // an open short's size, making buyBaseExactOut revert and freezing the
    // short forever. Big repegs are now only reachable via a validator vote
    // (the undisputed path is capped, HIGH-2); the short must stay closeable
    // and liquidatable at any repegged price via mark-price settlement.
    // ------------------------------------------------------------------
    function test_HIGH1_bigDisputedRepeg_shortStaysCloseableAndLiquidatable() public {
        depositFor(market, victim, 20_000e6);
        depositFor(market, attacker, 20_000e6);
        // local clock: via-IR CSEs repeated block.timestamp reads in a function
        uint256 t = block.timestamp + 2 hours;
        vm.warp(t);

        vm.prank(victim);
        market.openPosition(false, 4_000e6, 50_000); // 5x short at ~100

        // Attacker files a challenge and disputes it; the validator sets a 50x
        // price (a vote is not move-capped, unlike the undisputed path).
        t += 30 minutes;
        vm.warp(t);
        vm.prank(attacker);
        market.fileChallenge(5_000e18);
        vm.prank(disputer);
        market.matchDispute();
        uint256 voteId = market.getCurrentChallenge().voteId;
        vm.prank(admin);
        resolver.finalize(voteId, 5_000e18);
        t += 2 hours;
        vm.warp(t);
        market.resolveWithVote();

        assertApproxEqRel(market.markPrice(), 5_000e18, 1e12, "repegged to validator median");
        // the curve is now far too shallow to buy the short back on the curve
        assertLt(market.vamm().baseReserve(), uint256(-vault.positions(victim).baseSize), "curve too shallow");

        // FIXED: the deeply-underwater short liquidates instead of reverting.
        market.liquidate(victim);
        assertEq(vault.positions(victim).baseSize, 0, "short liquidated, not frozen");
        assertVaultConservation(market);
    }

    /// A short can also self-close after a big repeg (loses its margin, but is
    /// never frozen).
    function test_HIGH1_shortCanSelfCloseAfterBigRepeg() public {
        depositFor(market, victim, 20_000e6);
        depositFor(market, attacker, 20_000e6);
        uint256 t = block.timestamp + 2 hours;
        vm.warp(t);
        vm.prank(victim);
        market.openPosition(false, 4_000e6, 50_000);

        t += 30 minutes;
        vm.warp(t);
        vm.prank(attacker);
        market.fileChallenge(4_000e18);
        vm.prank(disputer);
        market.matchDispute();
        uint256 voteId = market.getCurrentChallenge().voteId;
        vm.prank(admin);
        resolver.finalize(voteId, 4_000e18);
        t += 2 hours;
        vm.warp(t);
        market.resolveWithVote();

        vm.prank(victim);
        market.closePosition(); // must not revert
        assertEq(vault.positions(victim).baseSize, 0, "short closed");
        assertVaultConservation(market);
    }

    // ------------------------------------------------------------------
    // HIGH-2 (FIXED): the undisputed path let a challenger repeg to their own
    // claim at zero cost and unbounded size. It now (a) forfeits part of the
    // bond and (b) caps the move — so a self-determined repeg is neither free
    // nor able to reach an arbitrary price in one shot.
    // ------------------------------------------------------------------
    function test_HIGH2_undisputedRepeg_isNotFree_andCapped() public {
        depositFor(market, attacker, 20_000e6);
        depositFor(market, victim, 20_000e6);
        vm.warp(block.timestamp + 2 hours);

        vm.prank(victim);
        market.openPosition(false, 4_000e6, 50_000); // short
        vm.prank(attacker);
        market.openPosition(true, 4_000e6, 50_000); // long

        uint256 walletBefore = usdc.balanceOf(attacker);
        vm.warp(block.timestamp + 30 minutes);
        vm.prank(attacker);
        market.fileChallenge(160e18); // claims +60%
        uint256 bond = market.getCurrentChallenge().bond;

        vm.warp(block.timestamp + 24 hours + 1);
        uint256 priceBefore = market.markPrice();
        market.resolveUndisputed();

        // (a) move is capped at +20%, well short of the +60% claim
        assertLe(market.markPrice(), priceBefore * 120 / 100 + 1, "undisputed move capped at 20%");
        assertLt(market.markPrice(), 160e18, "did not reach the manufactured claim");
        // (b) the repeg cost the attacker half the bond (forfeited to insurance)
        assertEq(usdc.balanceOf(attacker), walletBefore - bond / 2, "self-repeg cost half the bond");
        assertEq(vault.bondEscrow(), 0);
        assertVaultConservation(market);
    }

    // ------------------------------------------------------------------
    // MEDIUM-4 (FIXED): a market could be kept permanently under challenge and
    // walked cycle after cycle. A re-challenge cooldown now rate-limits this.
    // ------------------------------------------------------------------
    function test_MEDIUM4_cooldownBlocksRepeatedRepegs() public {
        depositFor(market, attacker, 50_000e6);
        vm.warp(block.timestamp + 2 hours);

        vm.prank(attacker);
        market.fileChallenge(115e18);
        vm.warp(block.timestamp + 24 hours + 1);
        market.resolveUndisputed();

        // immediately re-filing is blocked
        vm.prank(attacker);
        vm.expectRevert(Market.CooldownActive.selector);
        market.fileChallenge(140e18);

        // only after the cooldown can another challenge start
        vm.warp(block.timestamp + 1 hours);
        vm.prank(attacker);
        market.fileChallenge(140e18);
    }

    // ------------------------------------------------------------------
    // MEDIUM-3 (documented limitation, partially mitigated): an honest winner
    // can still be shorted if the pnlPool is empty, but the repeg is now both
    // capped and insurance-seeded by the forfeit. Conservation always holds.
    // ------------------------------------------------------------------
    function test_MEDIUM3_honestWinner_conservationHolds_insuranceSeeded() public {
        depositFor(market, attacker, 20_000e6);
        depositFor(market, victim, 20_000e6);
        vm.warp(block.timestamp + 2 hours);

        vm.prank(victim);
        market.openPosition(false, 4_000e6, 50_000);
        vm.prank(attacker);
        market.openPosition(true, 4_000e6, 50_000);

        vm.warp(block.timestamp + 30 minutes);
        vm.prank(attacker);
        market.fileChallenge(140e18);
        uint256 insBefore = vault.insuranceFund();
        vm.warp(block.timestamp + 24 hours + 1);
        market.resolveUndisputed();
        assertGt(vault.insuranceFund(), insBefore, "forfeit seeded insurance to back winners");

        vm.prank(attacker);
        market.closePosition();
        assertVaultConservation(market);
    }

    // ------------------------------------------------------------------
    // Verified-good: ledger conservation through a full DISPUTED cycle with
    // trading interleaved, dust amounts, and a repeg.
    // ------------------------------------------------------------------
    function test_conservationThroughDisputedCycleWithTrading() public {
        depositFor(market, attacker, 33_333e6 + 7); // dusty
        depositFor(market, victim, 12_345e6 + 1);
        vm.warp(block.timestamp + 2 hours);
        assertVaultConservation(market);

        vm.prank(attacker);
        market.openPosition(true, 3_001e6, 33_333); // odd leverage
        assertVaultConservation(market);
        vm.prank(victim);
        market.openPosition(false, 2_002e6, 41_000);
        assertVaultConservation(market);

        vm.warp(block.timestamp + 31 minutes);
        vm.prank(attacker);
        market.fileChallenge(133e18); // ~33% divergence
        assertVaultConservation(market);

        vm.prank(victim);
        market.matchDispute();
        assertVaultConservation(market);

        vm.prank(attacker);
        market.openPosition(true, 500e6, 20_000); // trade while disputed
        assertVaultConservation(market);

        uint256 voteId = market.getCurrentChallenge().voteId;
        vm.prank(admin);
        resolver.finalize(voteId, 127e18); // median, not the claim
        vm.warp(block.timestamp + 2 hours + 1);
        market.resolveWithVote();
        assertVaultConservation(market);

        vm.prank(attacker);
        market.closePosition();
        assertVaultConservation(market);
        vm.prank(victim);
        market.closePosition();
        assertVaultConservation(market);
    }
}
