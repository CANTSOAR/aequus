// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "./utils/BaseTest.sol";
import {Market} from "../src/Market.sol";
import {Vault} from "../src/Vault.sol";

contract TradingTest is BaseTest {
    Market internal market;
    Vault internal vault;

    function setUp() public {
        market = deployStandaloneMarket(100e18); // price 100 USDC
        vault = market.vault();
        fund(market, alice, 100_000e6);
        fund(market, bob, 100_000e6);
        fund(market, carol, 100_000e6);
    }

    // ------------------------------------------------------------------
    // Collateral
    // ------------------------------------------------------------------

    function test_depositWithdraw() public {
        depositFor(market, alice, 1_000e6);
        assertEq(vault.freeCollateral(alice), 1_000e6);
        assertEq(usdc.balanceOf(address(vault)), 1_000e6);

        vm.prank(alice);
        market.withdraw(400e6);
        assertEq(vault.freeCollateral(alice), 600e6);
        assertEq(usdc.balanceOf(alice), 100_000e6 - 600e6);
        assertVaultConservation(market);
    }

    function test_cannotWithdrawMoreThanFree() public {
        depositFor(market, alice, 100e6);
        vm.prank(alice);
        vm.expectRevert(Vault.InsufficientFree.selector);
        market.withdraw(101e6);
    }

    function test_depthTracksTvl() public {
        // floor depth for an empty market
        assertEq(market.vamm().quoteReserve(), 10_000e18);
        depositFor(market, alice, 5_000e6);
        // 10x TVL = 50_000e18 > floor
        assertEq(market.vamm().quoteReserve(), 50_000e18);
        vm.prank(alice);
        market.withdraw(4_900e6);
        // back under the floor
        assertEq(market.vamm().quoteReserve(), 10_000e18);
    }

    // ------------------------------------------------------------------
    // Opening / closing
    // ------------------------------------------------------------------

    function test_openLongMovesPriceUp() public {
        depositFor(market, alice, 10_000e6);
        uint256 p0 = market.markPrice();
        vm.prank(alice);
        market.openPosition(true, 1_000e6, 20_000); // 2x long, 2000 notional
        assertGt(market.markPrice(), p0);

        Vault.Position memory pos = vault.positions(alice);
        assertGt(pos.baseSize, 0);
        assertEq(pos.openNotional, 2_000e18);
        assertEq(pos.margin, 1_000e6);
        assertVaultConservation(market);
    }

    function test_openShortMovesPriceDown() public {
        depositFor(market, bob, 10_000e6);
        uint256 p0 = market.markPrice();
        vm.prank(bob);
        market.openPosition(false, 1_000e6, 30_000); // 3x short
        assertLt(market.markPrice(), p0);
        Vault.Position memory pos = vault.positions(bob);
        assertLt(pos.baseSize, 0);
        assertEq(pos.openNotional, 3_000e18);
        assertVaultConservation(market);
    }

    function test_feeGoesToInsurance() public {
        depositFor(market, alice, 10_000e6);
        vm.prank(alice);
        market.openPosition(true, 1_000e6, 10_000); // 1x, notional 1000
        // 0.1% of 1000 = 1 USDC
        assertEq(vault.insuranceFund(), 1e6);
    }

    function test_closeRoundtripSmallLossOnly() public {
        depositFor(market, alice, 10_000e6);
        vm.startPrank(alice);
        market.openPosition(true, 1_000e6, 10_000);
        market.closePosition();
        vm.stopPrank();
        Vault.Position memory pos = vault.positions(alice);
        assertEq(pos.baseSize, 0);
        // lost only fees + own-impact rounding: >= 99.5% back
        assertGe(vault.freeCollateral(alice), 9_950e6);
        assertLe(vault.freeCollateral(alice), 10_000e6);
        assertVaultConservation(market);
    }

    function test_pnlNetsBetweenTraders() public {
        depositFor(market, alice, 10_000e6);
        depositFor(market, bob, 10_000e6);

        // bob shorts big, pushing price down; alice was long from before
        vm.prank(alice);
        market.openPosition(true, 2_000e6, 20_000); // 4000 notional long
        vm.prank(bob);
        market.openPosition(false, 4_000e6, 30_000); // 12000 notional short

        // alice closes at a loss (price pushed below her entry)
        vm.prank(alice);
        market.closePosition();
        uint256 alicePnlPool = vault.pnlPool();
        assertGt(alicePnlPool, 0, "alice's realized loss should fill the pnl pool");

        // bob closes at a gain, paid out of the pool alice's loss filled
        uint256 bobFreeBefore = vault.freeCollateral(bob);
        vm.prank(bob);
        market.closePosition();
        assertGt(vault.freeCollateral(bob), bobFreeBefore + 4_000e6, "bob should collect margin plus profit");
        assertLt(vault.pnlPool(), alicePnlPool, "bob's gain should drain the pnl pool");
        assertVaultConservation(market);
    }

    function test_depositAndOpen_oneStep() public {
        depositFor(market, bob, 20_000e6); // existing market depth
        // no prior deposit for alice — margin (+fee) comes straight from wallet
        uint256 walletBefore = usdc.balanceOf(alice);
        vm.prank(alice);
        market.depositAndOpen(true, 1_000e6, 20_000); // 2x long

        Vault.Position memory pos = vault.positions(alice);
        assertGt(pos.baseSize, 0, "long opened");
        assertEq(pos.margin, 1_000e6, "margin locked");
        assertEq(pos.openNotional, 2_000e18);
        assertEq(vault.freeCollateral(alice), 0, "nothing stranded in free collateral");
        // wallet debited margin + fee (fee = 0.1% of 2000 = 2)
        assertEq(walletBefore - usdc.balanceOf(alice), 1_000e6 + 2e6, "pulled margin + fee");
        assertVaultConservation(market);
    }

    function test_closeAndWithdraw_oneStep() public {
        uint256 walletBefore = usdc.balanceOf(alice);
        vm.startPrank(alice);
        market.depositAndOpen(true, 1_000e6, 10_000); // 1x long
        market.closeAndWithdraw();
        vm.stopPrank();

        assertEq(vault.positions(alice).baseSize, 0, "closed");
        assertEq(vault.freeCollateral(alice), 0, "everything withdrawn");
        // round-trip costs only fees + own price impact
        assertGe(usdc.balanceOf(alice), walletBefore - 50e6, "most collateral returned");
        assertVaultConservation(market);
    }

    function test_depositAndOpen_respectsMaxLeverage() public {
        vm.prank(alice);
        vm.expectRevert(Market.UnderMargined.selector);
        market.depositAndOpen(true, 100e6, 50_001); // > 5x
    }

    function test_maxLeverageEnforced() public {
        depositFor(market, alice, 10_000e6);
        vm.prank(alice);
        vm.expectRevert(Market.UnderMargined.selector);
        market.openPosition(true, 100e6, 50_001); // > 5x
    }

    function test_oppositeDirectionReverts() public {
        depositFor(market, alice, 10_000e6);
        vm.startPrank(alice);
        market.openPosition(true, 100e6, 10_000);
        vm.expectRevert(Market.PositionDirection.selector);
        market.openPosition(false, 100e6, 10_000);
        vm.stopPrank();
    }

    function test_mergeSameDirection() public {
        depositFor(market, alice, 10_000e6);
        vm.startPrank(alice);
        market.openPosition(true, 100e6, 10_000);
        market.openPosition(true, 200e6, 20_000);
        vm.stopPrank();
        Vault.Position memory pos = vault.positions(alice);
        assertEq(pos.margin, 300e6);
        assertEq(pos.openNotional, 500e18);
    }

    function test_notionalCapEnforced() public {
        depositFor(market, alice, 10_000e6);
        // depth is 10x TVL = 100_000e18; cap is 10% = 10_000e18 notional
        vm.prank(alice);
        vm.expectRevert(Market.NotionalTooLarge.selector);
        market.openPosition(true, 3_000e6, 40_000); // 12_000 notional > cap
    }

    // ------------------------------------------------------------------
    // Liquidation
    // ------------------------------------------------------------------

    function _makeAliceLiquidatable() internal {
        depositFor(market, alice, 50_000e6);
        depositFor(market, bob, 50_000e6);
        vm.prank(alice);
        market.openPosition(true, 1_000e6, 50_000); // 5x long, 5000 notional

        // bob accumulates a short, pushing price down until alice is under
        // maintenance margin
        for (uint256 i = 0; i < 5; i++) {
            vm.prank(bob);
            market.openPosition(false, 10_000e6, 20_000);
            if (vault.isLiquidatable(alice, market.vamm().price(), 0.10e18)) break;
        }
        assertTrue(vault.isLiquidatable(alice, market.vamm().price(), 0.10e18), "setup failed");
    }

    function test_liquidation() public {
        _makeAliceLiquidatable();
        uint256 carolFreeBefore = vault.freeCollateral(carol);
        vm.prank(carol);
        market.liquidate(alice);
        Vault.Position memory pos = vault.positions(alice);
        assertEq(pos.baseSize, 0, "position should be gone");
        assertGt(vault.freeCollateral(carol), carolFreeBefore, "liquidator should earn a fee");
        assertVaultConservation(market);
    }

    function test_cannotLiquidateHealthy() public {
        depositFor(market, alice, 10_000e6);
        vm.prank(alice);
        market.openPosition(true, 1_000e6, 10_000); // 1x — very safe
        vm.prank(carol);
        vm.expectRevert(Market.NotLiquidatable.selector);
        market.liquidate(alice);
    }

    function test_addMarginPreventsLiquidation() public {
        depositFor(market, alice, 50_000e6);
        depositFor(market, bob, 50_000e6);
        vm.prank(alice);
        market.openPosition(true, 1_000e6, 50_000);
        vm.prank(alice);
        market.addMargin(5_000e6);
        Vault.Position memory pos = vault.positions(alice);
        assertEq(pos.margin, 6_000e6);
    }

    // ------------------------------------------------------------------
    // Fuzz: conservation under arbitrary open/close cycles
    // ------------------------------------------------------------------

    function testFuzz_conservationAfterTrades(
        uint256 marginA,
        uint256 levA,
        bool longA,
        uint256 marginB,
        uint256 levB,
        bool longB
    ) public {
        marginA = bound(marginA, 10e6, 2_000e6);
        marginB = bound(marginB, 10e6, 2_000e6);
        levA = bound(levA, 10_000, 50_000);
        levB = bound(levB, 10_000, 50_000);

        depositFor(market, alice, 50_000e6);
        depositFor(market, bob, 50_000e6);

        vm.prank(alice);
        market.openPosition(longA, marginA, levA);
        assertVaultConservation(market);

        vm.prank(bob);
        market.openPosition(longB, marginB, levB);
        assertVaultConservation(market);

        vm.prank(alice);
        market.closePosition();
        assertVaultConservation(market);

        vm.prank(bob);
        market.closePosition();
        assertVaultConservation(market);

        // after everyone is flat, no margin should remain locked
        assertEq(vault.totalMargin(), 0);
    }
}
