// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "./utils/BaseTest.sol";
import {Market} from "../src/Market.sol";
import {Vault} from "../src/Vault.sol";
import {MarketFactory} from "../src/MarketFactory.sol";
import {DisputePool} from "../src/DisputePool.sol";
import {MockUSDC} from "../src/MockUSDC.sol";
import {TrustedResolver} from "../src/TrustedResolver.sol";
import {ValidatorToken} from "../src/ValidatorToken.sol";
import {ValidatorRegistry} from "../src/ValidatorRegistry.sol";
import {ValidatorVoting} from "../src/ValidatorVoting.sol";
import {MarketDeployer, PoolDeployer} from "../src/deployers/Deployers.sol";
import {IResolver} from "../src/interfaces/IResolver.sol";

/// Phases 5+6: MarketFactory (capital gate, concurrent-challenge cap K) and
/// the genesis flow (market creation reusing the challenge machinery).
contract FactoryTest is BaseTest {
    MarketFactory internal factory;

    address internal creator = makeAddr("creator");
    address internal disputer = makeAddr("disputer");

    function setUp() public {
        usdc = new MockUSDC();
        resolver = new TrustedResolver(admin, 2 hours);
        factory = new MarketFactory(
            admin, usdc, IResolver(address(resolver)), new MarketDeployer(), new PoolDeployer(), defaultParams(), 100
        );

        usdc.mint(creator, 1_000_000e6);
        vm.prank(creator);
        usdc.approve(address(factory), type(uint256).max);
        usdc.mint(disputer, 1_000_000e6);
    }

    function _create(string memory name, uint256 priceWad) internal returns (Market) {
        vm.prank(creator);
        return Market(factory.createMarket(name, priceWad));
    }

    function _goLive(Market m) internal {
        vm.warp(block.timestamp + 24 hours + 1);
        m.resolveUndisputed();
    }

    function _disputeGenesis(Market m) internal returns (uint256 voteId) {
        vm.startPrank(disputer);
        usdc.approve(address(m.vault()), type(uint256).max);
        m.matchDispute();
        vm.stopPrank();
        return m.getCurrentChallenge().voteId;
    }

    // ------------------------------------------------------------------
    // Capital gate
    // ------------------------------------------------------------------

    function test_gateScalesWithLiveMarkets() public {
        assertEq(factory.currentGate(), 100e6, "1st market: 100 USDC");
        Market m1 = _create("GOOG", 180e18);
        // m1 not live yet: gate unchanged
        assertEq(factory.currentGate(), 100e6);
        _goLive(m1);
        assertEq(factory.currentGate(), 200e6, "2nd market: 200 USDC");

        Market m2 = _create("TSLA", 250e18);
        _goLive(m2);
        assertEq(factory.currentGate(), 300e6, "3rd market: 300 USDC");
        assertEq(factory.liveMarketCount(), 2);
    }

    function test_gateActuallyCharged() public {
        uint256 before = usdc.balanceOf(creator);
        _create("GOOG", 180e18);
        assertEq(before - usdc.balanceOf(creator), 100e6);
    }

    function test_creationWithoutGateFails() public {
        address broke = makeAddr("broke");
        vm.prank(broke);
        vm.expectRevert(); // no funds/approval
        factory.createMarket("GOOG", 180e18);
    }

    // ------------------------------------------------------------------
    // Genesis flow (new_idea.md §1)
    // ------------------------------------------------------------------

    function test_noTradingDuringGenesis() public {
        Market m = _create("GOOG", 180e18);
        assertEq(uint8(m.status()), uint8(Market.Status.Genesis));
        usdc.mint(alice, 1_000e6);
        vm.startPrank(alice);
        usdc.approve(address(m.vault()), type(uint256).max);
        m.deposit(500e6);
        vm.expectRevert(Market.NotLive.selector);
        m.openPosition(true, 100e6, 10_000);
        vm.stopPrank();
    }

    function test_genesisUndisputed_gateBecomesInsurance() public {
        Market m = _create("GOOG", 180e18);
        _goLive(m);
        assertEq(uint8(m.status()), uint8(Market.Status.Live));
        assertApproxEqRel(m.markPrice(), 180e18, 1e6);
        assertEq(m.vault().insuranceFund(), 100e6, "gate converted, not refunded");
        assertEq(m.vault().bondEscrow(), 0);
        assertEq(factory.liveMarketCount(), 1);
        assertEq(factory.openChallengeCount(), 0, "genesis slot freed");
        assertVaultConservation(m);
    }

    function test_genesisDisputed_creatorRight() public {
        Market m = _create("GOOG", 180e18);
        uint256 creatorBefore = usdc.balanceOf(creator);
        uint256 voteId = _disputeGenesis(m);

        vm.prank(admin);
        resolver.finalize(voteId, 182e18); // within 5% of 180: creator right
        vm.warp(block.timestamp + 2 hours);
        m.resolveWithVote();

        assertEq(uint8(m.status()), uint8(Market.Status.Live));
        assertApproxEqRel(m.markPrice(), 182e18, 1e6, "opens at median");
        assertEq(m.vault().insuranceFund(), 100e6, "gate still converts to insurance");
        assertEq(usdc.balanceOf(creator) - creatorBefore, 100e6, "creator earns disputer's bond");
        assertVaultConservation(m);
    }

    function test_genesisDisputed_creatorWrong() public {
        Market m = _create("GOOG", 500e18); // wildly wrong proposal
        uint256 disputerBefore = usdc.balanceOf(disputer);
        uint256 voteId = _disputeGenesis(m);

        vm.prank(admin);
        resolver.finalize(voteId, 180e18);
        vm.warp(block.timestamp + 2 hours);
        m.resolveWithVote();

        // §6: the market STILL opens, at the vetted median
        assertEq(uint8(m.status()), uint8(Market.Status.Live));
        assertApproxEqRel(m.markPrice(), 180e18, 1e6);
        assertEq(usdc.balanceOf(disputer) - disputerBefore, 100e6, "disputer nets the forfeited gate");
        assertEq(m.vault().insuranceFund(), 0, "gate forfeited, no insurance seed");
        assertEq(factory.liveMarketCount(), 1);
        assertVaultConservation(m);
    }

    function test_disputePoolWorksOnGenesis() public {
        Market m = _create("GOOG", 500e18);
        DisputePool pool = DisputePool(factory.disputePoolOf(address(m)));
        address backer = makeAddr("backer");
        usdc.mint(backer, 200e6);
        vm.startPrank(backer);
        usdc.approve(address(pool), type(uint256).max);
        pool.deposit(100e6); // genesis bond = 100e6 gate
        vm.stopPrank();
        pool.activate();

        uint256 voteId = m.getCurrentChallenge().voteId;
        vm.prank(admin);
        resolver.finalize(voteId, 180e18); // creator wrong
        vm.warp(block.timestamp + 2 hours);
        m.resolveWithVote();

        uint256 before = usdc.balanceOf(backer);
        vm.prank(backer);
        pool.claim(1); // genesis is challenge id 1
        assertEq(usdc.balanceOf(backer) - before, 100e6 + 100e6, "principal + forfeited gate");
    }

    // ------------------------------------------------------------------
    // Concurrent-challenge cap K (new_idea.md §8)
    // ------------------------------------------------------------------

    function test_capCountsGenesisAndChallenges() public {
        vm.prank(admin);
        factory.setChallengeCap(2);

        // two live markets first
        Market m1 = _create("A", 100e18);
        _goLive(m1);
        Market m2 = _create("B", 100e18);
        _goLive(m2);

        // fill the cap with two real challenges
        address ch = makeAddr("ch");
        usdc.mint(ch, 10_000e6);
        vm.startPrank(ch);
        usdc.approve(address(m1.vault()), type(uint256).max);
        usdc.approve(address(m2.vault()), type(uint256).max);
        m1.fileChallenge(110e18);
        m2.fileChallenge(110e18);
        vm.stopPrank();
        assertEq(factory.openChallengeCount(), 2);

        // a third open challenge — genesis included — must be rejected
        vm.prank(creator);
        vm.expectRevert(MarketFactory.ChallengeCapReached.selector);
        factory.createMarket("C", 100e18);

        // resolving one frees a slot
        vm.warp(block.timestamp + 24 hours + 1);
        m1.resolveUndisputed();
        assertEq(factory.openChallengeCount(), 1);
        vm.prank(creator);
        factory.createMarket("C", 100e18);
    }

    function test_capHooksRejectNonMarkets() public {
        vm.prank(alice);
        vm.expectRevert(MarketFactory.NotAMarket.selector);
        factory.onChallengeOpened();
        vm.prank(alice);
        vm.expectRevert(MarketFactory.NotAMarket.selector);
        factory.onChallengeClosed();
        vm.prank(alice);
        vm.expectRevert(MarketFactory.NotAMarket.selector);
        factory.onMarketLive();
    }

    // ------------------------------------------------------------------
    // Full-stack E2E: factory + genesis + real commit-reveal voting
    // ------------------------------------------------------------------

    function test_e2e_factoryWithRealValidatorVoting() public {
        // the full MVP wiring: token -> registry -> voting -> factory
        ValidatorToken vToken = new ValidatorToken(admin);
        ValidatorRegistry registry = new ValidatorRegistry(admin, vToken);
        ValidatorVoting voting = new ValidatorVoting(admin, registry, 12 hours, 12 hours, 2 hours);
        MarketFactory f2 = new MarketFactory(
            admin, usdc, IResolver(address(voting)), new MarketDeployer(), new PoolDeployer(), defaultParams(), 100
        );

        address validator = makeAddr("validator");
        vm.startPrank(admin);
        registry.setVoting(address(voting));
        voting.setMarketAuthorizer(address(f2), true);
        registry.addValidator(validator);
        vToken.setAllowlist(validator, true);
        vToken.setAllowlist(address(registry), true);
        vToken.mint(validator, 100e18);
        vm.stopPrank();
        vm.startPrank(validator);
        vToken.approve(address(registry), type(uint256).max);
        registry.stake(100e18);
        vm.stopPrank();

        // create + dispute genesis
        vm.startPrank(creator);
        usdc.approve(address(f2), type(uint256).max);
        Market m = Market(f2.createMarket("NVDA", 900e18));
        vm.stopPrank();
        vm.startPrank(disputer);
        usdc.approve(address(m.vault()), type(uint256).max);
        m.matchDispute();
        vm.stopPrank();
        uint256 voteId = m.getCurrentChallenge().voteId;

        // solo validator commit-reveal: fair value 850
        bytes32 salt = keccak256("e2e-salt");
        vm.prank(validator);
        voting.commit(voteId, keccak256(abi.encode(voteId, uint256(850e18), salt, validator)));
        vm.warp(block.timestamp + 12 hours);
        vm.prank(validator);
        voting.reveal(voteId, 850e18, salt);
        voting.finalize(voteId);
        vm.warp(block.timestamp + 2 hours);
        m.resolveWithVote();

        // 850 is within 5% of 900? |850-900|/900 = 5.6% > 5% -> creator wrong
        assertEq(uint8(m.status()), uint8(Market.Status.Live));
        assertApproxEqRel(m.markPrice(), 850e18, 1e6);
        assertEq(f2.liveMarketCount(), 1);

        // and the market trades
        usdc.mint(alice, 10_000e6);
        vm.startPrank(alice);
        usdc.approve(address(m.vault()), type(uint256).max);
        m.deposit(5_000e6);
        m.openPosition(true, 1_000e6, 20_000);
        m.closePosition();
        vm.stopPrank();
        assertVaultConservation(m);
    }
}
