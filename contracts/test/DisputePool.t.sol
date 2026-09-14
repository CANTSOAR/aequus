// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "./utils/BaseTest.sol";
import {Market} from "../src/Market.sol";
import {Vault} from "../src/Vault.sol";
import {DisputePool} from "../src/DisputePool.sol";

/// Phase 4 (implementation.md §4): crowdfunded matching bonds. Verifies the
/// §6 exact-balance invariant: claims sum to exactly pool_total + reward on a
/// win, and exactly 0 on a loss.
contract DisputePoolTest is BaseTest {
    Market internal market;
    Vault internal vault;
    DisputePool internal pool;

    address internal challenger = makeAddr("challenger");
    address[5] internal backers;

    function setUp() public {
        market = deployStandaloneMarket(100e18);
        vault = market.vault();
        pool = new DisputePool(usdc, market);

        fund(market, alice, 100_000e6);
        fund(market, challenger, 100_000e6);
        depositFor(market, alice, 10_000e6);

        for (uint256 i = 0; i < 5; i++) {
            backers[i] = makeAddr(string(abi.encodePacked("backer", i)));
            usdc.mint(backers[i], 10_000e6);
            vm.prank(backers[i]);
            usdc.approve(address(pool), type(uint256).max);
        }
        vm.warp(block.timestamp + 1 hours);
    }

    function _file(uint256 claimWad) internal returns (uint256 id, uint256 bond) {
        vm.prank(challenger);
        market.fileChallenge(claimWad);
        id = market.currentChallengeId();
        bond = market.getCurrentChallenge().bond;
    }

    function _backerDeposit(uint256 i, uint256 amount) internal {
        vm.prank(backers[i]);
        pool.deposit(amount);
    }

    function _resolveVote(uint256 medianWad) internal {
        uint256 voteId = market.getCurrentChallenge().voteId;
        vm.prank(admin);
        resolver.finalize(voteId, medianWad);
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();
    }

    // ------------------------------------------------------------------
    // Filling & activation
    // ------------------------------------------------------------------

    function test_depositsCappedAtBond() public {
        (uint256 id, uint256 bond) = _file(110e18); // bond = 625e6 (6.25% of 10k)
        _backerDeposit(0, bond - 100e6);
        _backerDeposit(1, 500e6); // only 100e6 fits
        (uint256 total,,,,) = pool.roundInfo(id);
        assertEq(total, bond);
        assertEq(pool.depositsOf(id, backers[1]), 100e6);
    }

    function test_cannotActivateUnderfunded() public {
        (, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond - 1);
        vm.expectRevert(DisputePool.PoolNotFull.selector);
        pool.activate();
    }

    function test_activateMatchesDispute() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond);
        pool.activate();
        Market.Challenge memory c = market.getCurrentChallenge();
        assertEq(uint8(c.phase), uint8(Market.ChallengePhase.Disputed));
        assertEq(c.disputer, address(pool));
        assertEq(vault.bondEscrow(), 2 * bond);
        (,, bool activated,,) = pool.roundInfo(id);
        assertTrue(activated);
        assertVaultConservation(market);
    }

    function test_cannotDepositAfterCutoff() public {
        _file(110e18);
        vm.warp(block.timestamp + 24 hours);
        vm.prank(backers[0]);
        vm.expectRevert(DisputePool.PastCutoff.selector);
        pool.deposit(100e6);
    }

    // ------------------------------------------------------------------
    // Win path: exact-balance payouts
    // ------------------------------------------------------------------

    function test_winPayoutsBalanceExactly() public {
        (uint256 id, uint256 bond) = _file(110e18);
        // uneven split among 3 backers
        uint256 d0 = bond / 2;
        uint256 d1 = bond / 3;
        uint256 d2 = bond - d0 - d1;
        _backerDeposit(0, d0);
        _backerDeposit(1, d1);
        _backerDeposit(2, d2);
        pool.activate();

        // validators land far from the claim: challenger loses, pool wins 2x bond
        _resolveVote(98e18);
        assertEq(usdc.balanceOf(address(pool)), 2 * bond, "pool received principal + reward");

        uint256 sum;
        for (uint256 i = 0; i < 3; i++) {
            uint256 before = usdc.balanceOf(backers[i]);
            vm.prank(backers[i]);
            pool.claim(id);
            sum += usdc.balanceOf(backers[i]) - before;
        }
        // §6 invariant: claims sum to exactly pool_total + reward
        assertEq(sum, 2 * bond, "payouts must balance exactly");
        assertEq(usdc.balanceOf(address(pool)), 0, "no dust left behind");
    }

    function test_winPayoutIsPrincipalPlusRewardShare() public {
        (uint256 id, uint256 bond) = _file(110e18);
        uint256 d0 = (bond * 3) / 4;
        uint256 d1 = bond - d0;
        _backerDeposit(0, d0);
        _backerDeposit(1, d1);
        pool.activate();
        _resolveVote(98e18);

        uint256 before = usdc.balanceOf(backers[0]);
        vm.prank(backers[0]);
        pool.claim(id);
        // deposit + (deposit / pool_total) * reward — implementation.md §3's
        // corrected formula (NOT reward-share-only)
        uint256 expected = d0 + (d0 * bond) / bond;
        assertEq(usdc.balanceOf(backers[0]) - before, expected);
        assertGt(usdc.balanceOf(backers[0]) - before, d0, "must profit, not just break even");
    }

    /// Fuzzed §6 invariant: any deposit split, claims in any order, total is
    /// exactly pool_total + reward.
    function testFuzz_winPayoutsBalance(uint256 a, uint256 b, uint256 c, uint256 d) public {
        (uint256 id, uint256 bond) = _file(110e18);
        a = bound(a, 1, bond - 4);
        b = bound(b, 1, bond - a - 3);
        c = bound(c, 1, bond - a - b - 2);
        d = bond - a - b - c;
        _backerDeposit(0, a);
        _backerDeposit(1, b);
        _backerDeposit(2, c);
        _backerDeposit(3, d);
        pool.activate();
        _resolveVote(98e18);

        uint256 sum;
        for (uint256 i = 0; i < 4; i++) {
            uint256 before = usdc.balanceOf(backers[i]);
            vm.prank(backers[i]);
            pool.claim(id);
            sum += usdc.balanceOf(backers[i]) - before;
        }
        assertEq(sum, 2 * bond, "exact balance, no rounding leakage");
        assertEq(usdc.balanceOf(address(pool)), 0);
    }

    // ------------------------------------------------------------------
    // Loss path: total forfeiture
    // ------------------------------------------------------------------

    function test_lossForfeitsEverything() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond);
        pool.activate();

        uint256 challengerBefore = usdc.balanceOf(challenger);
        // median lands within 5% of claim: challenger was right
        _resolveVote(111e18);
        assertEq(usdc.balanceOf(challenger), challengerBefore + 2 * bond, "challenger takes pool's bond");
        assertEq(usdc.balanceOf(address(pool)), 0, "pool got nothing");

        vm.prank(backers[0]);
        vm.expectRevert(DisputePool.PoolLost.selector);
        pool.claim(id);
    }

    // ------------------------------------------------------------------
    // Never-at-risk refunds
    // ------------------------------------------------------------------

    function test_refundWhenPoolNeverFilled() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond / 2);
        vm.warp(block.timestamp + 24 hours);
        market.resolveUndisputed();

        uint256 before = usdc.balanceOf(backers[0]);
        vm.prank(backers[0]);
        pool.refund(id);
        assertEq(usdc.balanceOf(backers[0]) - before, bond / 2, "full refund");
    }

    function test_refundWhenSomeoneElseMatched() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond / 2);
        // a whale matches directly before the pool fills
        address whale = makeAddr("whale");
        usdc.mint(whale, bond);
        vm.startPrank(whale);
        usdc.approve(address(vault), type(uint256).max);
        market.matchDispute();
        vm.stopPrank();

        vm.prank(backers[0]);
        pool.refund(id);
        assertEq(pool.depositsOf(id, backers[0]), 0);
    }

    function test_noRefundWhileChallengeStillOpen() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond / 2);
        vm.prank(backers[0]);
        vm.expectRevert(DisputePool.NotRefundable.selector);
        pool.refund(id);
    }

    function test_noDoubleClaimOrRefund() public {
        (uint256 id, uint256 bond) = _file(110e18);
        _backerDeposit(0, bond);
        pool.activate();
        _resolveVote(98e18);

        vm.prank(backers[0]);
        pool.claim(id);
        vm.prank(backers[0]);
        vm.expectRevert(DisputePool.NothingDeposited.selector);
        pool.claim(id);
    }

    /// The pool works across sequential challenges on the same market.
    function test_poolHandlesSequentialChallenges() public {
        (uint256 id1, uint256 bond1) = _file(110e18);
        _backerDeposit(0, bond1);
        pool.activate();
        _resolveVote(98e18);
        vm.prank(backers[0]);
        pool.claim(id1);

        vm.warp(block.timestamp + 1 hours);
        (uint256 id2, uint256 bond2) = _file(120e18);
        assertNotEq(id1, id2);
        _backerDeposit(1, bond2);
        pool.activate();
        _resolveVote(121e18); // challenger right this time: pool loses
        vm.prank(backers[1]);
        vm.expectRevert(DisputePool.PoolLost.selector);
        pool.claim(id2);
    }
}
