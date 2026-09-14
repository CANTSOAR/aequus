// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Test} from "forge-std/Test.sol";
import {Market} from "../../src/Market.sol";
import {MarketFactory} from "../../src/MarketFactory.sol";
import {MockUSDC} from "../../src/MockUSDC.sol";
import {TrustedResolver} from "../../src/TrustedResolver.sol";
import {MarketDeployer, PoolDeployer} from "../../src/deployers/Deployers.sol";
import {IResolver} from "../../src/interfaces/IResolver.sol";

/// Random-walks market creation, challenge filing, disputing, and resolution
/// across the whole platform. The implementation.md §6 invariants under test:
///  - no sequence of calls puts two challenges open on one market at once;
///  - the platform-wide concurrent-challenge cap K is never exceeded.
contract PlatformHandler is Test {
    uint256 public constant K = 3;

    MarketFactory public factory;
    MockUSDC public usdc;
    TrustedResolver public resolver;
    address public admin;
    address public actor = makeAddr("platform-actor");

    uint256 public clock = 1_700_000_000;

    constructor(MarketFactory factory_, MockUSDC usdc_, TrustedResolver resolver_, address admin_) {
        factory = factory_;
        usdc = usdc_;
        resolver = resolver_;
        admin = admin_;
        usdc.mint(actor, type(uint128).max);
        vm.prank(actor);
        usdc.approve(address(factory), type(uint256).max);
        vm.warp(clock);
    }

    function _markets() internal view returns (address[] memory) {
        return factory.getMarkets();
    }

    function _pick(uint256 seed) internal view returns (Market) {
        address[] memory ms = _markets();
        if (ms.length == 0) return Market(address(0));
        return Market(ms[seed % ms.length]);
    }

    function createMarket(uint256 priceSeed) external {
        uint256 price = bound(priceSeed, 1e18, 10_000e18);
        vm.prank(actor);
        try factory.createMarket("X", price) {} catch {}
    }

    function fileChallenge(uint256 seed, uint256 divergenceSeed) external {
        Market m = _pick(seed);
        if (address(m) == address(0)) return;
        uint256 refPrice = m.vamm().price();
        // claim 6%..80% above current price
        uint256 claim = refPrice + (refPrice * bound(divergenceSeed, 600, 8000)) / 10_000;
        vm.startPrank(actor);
        usdc.approve(address(m.vault()), type(uint256).max);
        try m.fileChallenge(claim) {} catch {}
        vm.stopPrank();
    }

    function matchDispute(uint256 seed) external {
        Market m = _pick(seed);
        if (address(m) == address(0)) return;
        vm.startPrank(actor);
        usdc.approve(address(m.vault()), type(uint256).max);
        try m.matchDispute() {} catch {}
        vm.stopPrank();
    }

    function passTimeAndResolveUndisputed(uint256 seed) external {
        Market m = _pick(seed);
        if (address(m) == address(0)) return;
        clock += 25 hours;
        vm.warp(clock);
        try m.resolveUndisputed() {} catch {}
    }

    function resolveVote(uint256 seed, uint256 medianSeed) external {
        Market m = _pick(seed);
        if (address(m) == address(0)) return;
        Market.Challenge memory c = m.getCurrentChallenge();
        if (c.phase != Market.ChallengePhase.Disputed) return;
        uint256 medianWad = bound(medianSeed, 1e17, 20_000e18);
        vm.prank(admin);
        try resolver.finalize(c.voteId, medianWad) {} catch {}
        clock += 3 hours;
        vm.warp(clock);
        try m.resolveWithVote() {} catch {}
    }
}

contract ChallengeCapInvariantTest is Test {
    MarketFactory internal factory;
    MockUSDC internal usdc;
    TrustedResolver internal resolver;
    PlatformHandler internal handler;
    address internal admin = makeAddr("admin");

    function setUp() public {
        usdc = new MockUSDC();
        resolver = new TrustedResolver(admin, 2 hours);
        factory = new MarketFactory(
            admin,
            usdc,
            IResolver(address(resolver)),
            new MarketDeployer(),
            new PoolDeployer(),
            Market.Params({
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
            }),
            3 // K, deliberately tight so the fuzzer hammers the cap
        );
        handler = new PlatformHandler(factory, usdc, resolver, admin);
        targetContract(address(handler));
    }

    /// Cap K is never exceeded platform-wide, under any sequence of calls.
    function invariant_capNeverExceeded() public view {
        assertLe(factory.openChallengeCount(), handler.K(), "concurrent-challenge cap exceeded");
    }

    /// The factory's count is exactly the number of markets with a live
    /// challenge (Open or Disputed, genesis included) — and since a market
    /// holds a single Challenge slot, two concurrent challenges on one market
    /// are structurally impossible; this pins the accounting to reality.
    function invariant_countMatchesMarketStates() public view {
        address[] memory ms = factory.getMarkets();
        uint256 open;
        for (uint256 i = 0; i < ms.length; i++) {
            if (Market(ms[i]).getCurrentChallenge().phase != Market.ChallengePhase.None) open++;
        }
        assertEq(factory.openChallengeCount(), open, "cap accounting drifted from market states");
    }
}
