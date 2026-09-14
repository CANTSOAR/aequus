// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {MockUSDC} from "../../src/MockUSDC.sol";
import {Market} from "../../src/Market.sol";
import {Vault} from "../../src/Vault.sol";
import {Vamm} from "../../src/Vamm.sol";
import {TrustedResolver} from "../../src/TrustedResolver.sol";
import {IResolver} from "../../src/interfaces/IResolver.sol";
import {VammDeployer, VaultDeployer} from "../../src/deployers/CoreDeployers.sol";

abstract contract BaseTest is Test {
    uint256 internal constant WAD = 1e18;

    MockUSDC internal usdc;
    TrustedResolver internal resolver;
    VammDeployer internal vammDeployer = new VammDeployer();
    VaultDeployer internal vaultDeployer = new VaultDeployer();

    /// Deploy a standalone (factory-less) live market wired to the shared core
    /// deployers — the common path for the unit/fuzz suites.
    function newMarket(IResolver resolver_, string memory name, uint256 initialPriceWad, bool genesis)
        internal
        returns (Market)
    {
        return new Market(
            usdc,
            defaultParams(),
            resolver_,
            address(0),
            name,
            initialPriceWad,
            genesis,
            address(vammDeployer),
            address(vaultDeployer)
        );
    }

    address internal admin = makeAddr("admin");
    address internal alice = makeAddr("alice");
    address internal bob = makeAddr("bob");
    address internal carol = makeAddr("carol");

    function defaultParams() internal pure returns (Market.Params memory) {
        return Market.Params({
            tradeFeeBps: 10,
            initialMarginBps: 2000,
            maintenanceMarginBps: 1000,
            liqFeeBps: 250,
            minDivergenceBps: 500,
            accuracyBps: 500,
            baseBondBps: 500,
            maxBondBps: 1000,
            maxBondDivergenceBps: 2500,
            disputeWindow: 24 hours,
            bondFloor: 100e6,
            depthFactor: 10,
            minQuoteDepth: 10_000e18,
            twapWindow: 30 minutes,
            maxUndisputedMoveBps: 2000,
            undisputedForfeitBps: 5000,
            challengeCooldown: 1 hours
        });
    }

    function deployStandaloneMarket(uint256 initialPriceWad) internal returns (Market) {
        usdc = new MockUSDC();
        resolver = new TrustedResolver(admin, 2 hours);
        return newMarket(IResolver(address(resolver)), "TEST-ASSET", initialPriceWad, false);
    }

    function fund(Market market, address who, uint256 amount) internal {
        usdc.mint(who, amount);
        address vaultAddr = address(market.vault());
        vm.prank(who);
        usdc.approve(vaultAddr, type(uint256).max);
    }

    function depositFor(Market market, address who, uint256 amount) internal {
        vm.prank(who);
        market.deposit(amount);
    }

    /// The vault ledger conservation property: every token the vault holds is
    /// attributed to exactly one bucket.
    function assertVaultConservation(Market market) internal view {
        Vault vault = market.vault();
        assertEq(
            usdc.balanceOf(address(vault)),
            vault.totalFree() + vault.totalMargin() + vault.pnlPool() + vault.insuranceFund() + vault.bondEscrow(),
            "vault conservation violated"
        );
    }
}
