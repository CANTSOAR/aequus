// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Vamm} from "../src/Vamm.sol";

contract VammTest is Test {
    uint256 internal constant WAD = 1e18;

    Vamm internal vamm;

    // test contract acts as the market
    function setUp() public {
        vamm = new Vamm(address(this), 100e18, 100_000e18); // price 100, depth 100k
    }

    function test_initialPrice() public view {
        assertEq(vamm.price(), 100e18);
        assertEq(vamm.quoteReserve(), 100_000e18);
        assertEq(vamm.baseReserve(), 1_000e18);
    }

    function test_buyMovesPriceUp_sellMovesPriceDown() public {
        uint256 p0 = vamm.price();
        uint256 baseOut = vamm.buyBase(10_000e18);
        assertGt(vamm.price(), p0, "buy should raise price");
        vamm.sellBase(baseOut);
        assertApproxEqRel(vamm.price(), p0, 1e6, "roundtrip should restore price");
    }

    /// The curve never pays out more than it took in: buy then sell the
    /// output returns <= the quote put in (rounding favors the curve).
    function testFuzz_roundtripNeverProfitable(uint256 quoteIn) public {
        quoteIn = bound(quoteIn, 1e6, 50_000e18);
        uint256 baseOut = vamm.buyBase(quoteIn);
        vm.assume(baseOut > 0);
        uint256 quoteBack = vamm.sellBase(baseOut);
        assertLe(quoteBack, quoteIn, "curve roundtrip must not be profitable");
    }

    /// Exact-out variants are consistent with exact-in: opening a short for
    /// notional Q then buying back the same base costs >= Q.
    function testFuzz_shortRoundtripNeverProfitable(uint256 quoteOut) public {
        quoteOut = bound(quoteOut, 1e6, 50_000e18);
        uint256 baseIn = vamm.sellBaseExactOut(quoteOut);
        uint256 quoteIn = vamm.buyBaseExactOut(baseIn);
        assertGe(quoteIn, quoteOut, "short roundtrip must not be profitable");
    }

    /// k never decreases under any swap (rounding always favors the curve).
    function testFuzz_kNeverDecreases(uint8 action, uint256 amount) public {
        uint256 kBefore = vamm.baseReserve() * vamm.quoteReserve();
        action = uint8(bound(action, 0, 3));
        if (action == 0) {
            amount = bound(amount, 1, 50_000e18);
            vamm.buyBase(amount);
        } else if (action == 1) {
            amount = bound(amount, 1, 500e18);
            vamm.sellBase(amount);
        } else if (action == 2) {
            amount = bound(amount, 1, vamm.quoteReserve() - 1);
            vamm.sellBaseExactOut(amount);
        } else {
            amount = bound(amount, 1, vamm.baseReserve() - 1);
            vamm.buyBaseExactOut(amount);
        }
        assertGe(vamm.baseReserve() * vamm.quoteReserve(), kBefore, "k must not decrease");
    }

    function test_rerateDepthPreservesPrice() public {
        vamm.buyBase(5_000e18);
        uint256 p = vamm.price();
        vamm.rerateDepth(250_000e18);
        assertEq(vamm.quoteReserve(), 250_000e18);
        assertApproxEqRel(vamm.price(), p, 1e9, "rerate must preserve price");
    }

    function test_repegSetsPrice() public {
        vamm.repegPrice(42e18);
        assertApproxEqRel(vamm.price(), 42e18, 1e6);
        assertEq(vamm.quoteReserve(), 100_000e18, "repeg preserves quote depth");
    }

    /// A same-block manipulation moves spot but cannot move the TWAP — the
    /// flash-loan defense for challenge eligibility (implementation.md §5).
    function test_twapResistsSameBlockManipulation() public {
        // build 1h of history at price 100 with periodic pokes
        // (use a local clock: via-IR CSEs block.timestamp inside loops)
        uint256 t = block.timestamp;
        for (uint256 i = 0; i < 12; i++) {
            t += 5 minutes;
            vm.warp(t);
            vamm.buyBase(1); // dust trade to write observations
        }
        uint256 twapBefore = vamm.twap(30 minutes);
        assertApproxEqRel(twapBefore, 100e18, 1e12);

        vamm.buyBase(50_000e18); // massive same-block push
        assertGt(vamm.price(), 200e18, "spot should have moved a lot");
        assertApproxEqRel(vamm.twap(30 minutes), twapBefore, 1e12, "twap must not move in-block");
    }

    function test_onlyMarketCanSwap() public {
        vm.prank(address(0xBEEF));
        vm.expectRevert(Vamm.NotMarket.selector);
        vamm.buyBase(1e18);
    }
}
