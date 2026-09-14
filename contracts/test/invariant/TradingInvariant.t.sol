// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {BaseTest} from "../utils/BaseTest.sol";
import {Market} from "../../src/Market.sol";
import {Vault} from "../../src/Vault.sol";
import {MockUSDC} from "../../src/MockUSDC.sol";

/// Random-walks deposits, trades, closes, and liquidations across three
/// actors. The invariant: the vault ledger always attributes every token it
/// holds (no leakage, no double-count), and totalMargin is exactly the sum of
/// open positions' margins.
contract TradingHandler is Test {
    Market public market;
    Vault public vault;
    MockUSDC public usdc;
    address[3] public actors;

    constructor(Market market_, MockUSDC usdc_, address[3] memory actors_) {
        market = market_;
        vault = market_.vault();
        usdc = usdc_;
        actors = actors_;
        for (uint256 i = 0; i < 3; i++) {
            usdc.mint(actors_[i], 1_000_000e6);
            vm.prank(actors_[i]);
            usdc.approve(address(vault), type(uint256).max);
        }
    }

    function _actor(uint256 seed) internal view returns (address) {
        return actors[seed % 3];
    }

    function deposit(uint256 seed, uint256 amount) external {
        amount = bound(amount, 1e6, 100_000e6);
        vm.prank(_actor(seed));
        market.deposit(amount);
    }

    function withdraw(uint256 seed, uint256 amount) external {
        address a = _actor(seed);
        uint256 free = vault.freeCollateral(a);
        if (free == 0) return;
        amount = bound(amount, 1, free);
        vm.prank(a);
        market.withdraw(amount);
    }

    function open(uint256 seed, uint256 margin, uint256 lev, bool isLong) external {
        address a = _actor(seed);
        margin = bound(margin, 10e6, 20_000e6);
        lev = bound(lev, 10_000, 50_000);
        Vault.Position memory p = vault.positions(a);
        if (p.baseSize != 0) isLong = p.baseSize > 0; // stay mergeable
        vm.prank(a);
        try market.openPosition(isLong, margin, lev) {} catch {}
    }

    function close(uint256 seed) external {
        address a = _actor(seed);
        if (vault.positions(a).baseSize == 0) return;
        vm.prank(a);
        market.closePosition();
    }

    function liquidate(uint256 seed, uint256 targetSeed) external {
        address target = _actor(targetSeed);
        vm.prank(_actor(seed));
        try market.liquidate(target) {} catch {}
    }
}

contract TradingInvariantTest is BaseTest {
    Market internal market;
    Vault internal vault;
    TradingHandler internal handler;

    function setUp() public {
        market = deployStandaloneMarket(100e18);
        vault = market.vault();
        handler = new TradingHandler(market, usdc, [alice, bob, carol]);
        targetContract(address(handler));
    }

    function invariant_vaultConservation() public view {
        assertEq(
            usdc.balanceOf(address(vault)),
            vault.totalFree() + vault.totalMargin() + vault.pnlPool() + vault.insuranceFund() + vault.bondEscrow(),
            "vault must attribute every token it holds"
        );
    }

    function invariant_marginMatchesPositions() public view {
        uint256 sum;
        address[3] memory actors = [alice, bob, carol];
        for (uint256 i = 0; i < 3; i++) {
            sum += vault.positions(actors[i]).margin;
        }
        assertEq(vault.totalMargin(), sum, "totalMargin must equal sum of position margins");
    }

    function invariant_reservesPositive() public view {
        assertGt(market.vamm().baseReserve(), 0);
        assertGt(market.vamm().quoteReserve(), 0);
    }
}
