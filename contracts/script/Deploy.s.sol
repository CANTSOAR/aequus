// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {MockUSDC} from "../src/MockUSDC.sol";
import {Market} from "../src/Market.sol";
import {MarketFactory} from "../src/MarketFactory.sol";
import {ValidatorToken} from "../src/ValidatorToken.sol";
import {ValidatorRegistry} from "../src/ValidatorRegistry.sol";
import {ValidatorVoting} from "../src/ValidatorVoting.sol";
import {MarketDeployer, PoolDeployer} from "../src/deployers/Deployers.sol";
import {IResolver} from "../src/interfaces/IResolver.sol";

/// Deploys the full Aequus stack to Base Sepolia, wired for the MVP
/// configuration: solo validator (the deployer), loose cap K, mock USDC.
///
/// FAST_WINDOWS=true shrinks the challenge/vote windows (15m dispute cutoff,
/// 10m commit, 10m reveal, 5m snap buffer) so one full challenge cycle can be
/// exercised on testnet in under an hour. Production windows are the ones in
/// docs/parameters.md.
contract Deploy is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(pk);
        bool fast = vm.envOr("FAST_WINDOWS", false);

        uint64 disputeWindow = fast ? 15 minutes : 24 hours;
        uint64 commitWindow = fast ? 10 minutes : 12 hours;
        uint64 revealWindow = fast ? 10 minutes : 12 hours;
        uint64 snapBuffer = fast ? 5 minutes : 2 hours;
        uint32 challengeCooldown = fast ? 5 minutes : 6 hours;

        Market.Params memory params = Market.Params({
            tradeFeeBps: 10,
            initialMarginBps: 2000,
            maintenanceMarginBps: 1000,
            liqFeeBps: 250,
            minDivergenceBps: 500,
            accuracyBps: 500,
            baseBondBps: 500,
            maxBondBps: 1000,
            maxBondDivergenceBps: 2500,
            disputeWindow: disputeWindow,
            bondFloor: 100e6,
            depthFactor: 10,
            minQuoteDepth: 10_000e18,
            twapWindow: 30 minutes,
            maxUndisputedMoveBps: 2000,
            undisputedForfeitBps: 5000,
            challengeCooldown: challengeCooldown
        });

        vm.startBroadcast(pk);

        MockUSDC usdc = new MockUSDC();
        ValidatorToken vToken = new ValidatorToken(deployer);
        ValidatorRegistry registry = new ValidatorRegistry(deployer, vToken);
        ValidatorVoting voting =
            new ValidatorVoting(deployer, registry, commitWindow, revealWindow, snapBuffer);
        registry.setVoting(address(voting));

        // solo-validator wiring (mvp_scaffold.md): deployer is validator #1
        vToken.setAllowlist(address(registry), true);
        registry.addValidator(deployer);
        vToken.mint(deployer, 100e18);
        vToken.approve(address(registry), 100e18);
        registry.stake(100e18);

        MarketFactory factory = new MarketFactory(
            deployer,
            usdc,
            IResolver(address(voting)),
            new MarketDeployer(),
            new PoolDeployer(),
            params,
            100
        );
        voting.setMarketAuthorizer(address(factory), true);

        vm.stopBroadcast();

        console.log("MockUSDC:          ", address(usdc));
        console.log("ValidatorToken:    ", address(vToken));
        console.log("ValidatorRegistry: ", address(registry));
        console.log("ValidatorVoting:   ", address(voting));
        console.log("MarketFactory:     ", address(factory));
        console.log("Validator/deployer:", deployer);
        console.log("FAST_WINDOWS:      ", fast);
    }
}
