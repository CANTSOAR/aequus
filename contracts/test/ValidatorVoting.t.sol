// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {BaseTest} from "./utils/BaseTest.sol";
import {Market} from "../src/Market.sol";
import {Vault} from "../src/Vault.sol";
import {ValidatorToken} from "../src/ValidatorToken.sol";
import {ValidatorRegistry} from "../src/ValidatorRegistry.sol";
import {ValidatorVoting} from "../src/ValidatorVoting.sol";
import {IResolver} from "../src/interfaces/IResolver.sol";
import {MockUSDC} from "../src/MockUSDC.sol";

/// Phase 3 (implementation.md §4): real commit-reveal validator voting,
/// swapped in under the same IResolver interface the TrustedResolver used.
contract ValidatorVotingTest is BaseTest {
    ValidatorToken internal vToken;
    ValidatorRegistry internal registry;
    ValidatorVoting internal voting;
    Market internal market;
    Vault internal vault;

    address internal val1 = makeAddr("val1");
    address internal val2 = makeAddr("val2");
    address internal val3 = makeAddr("val3");
    address internal challenger = makeAddr("challenger");
    address internal disputer = makeAddr("disputer");

    function setUp() public {
        usdc = new MockUSDC();
        vToken = new ValidatorToken(admin);
        registry = new ValidatorRegistry(admin, vToken);
        voting = new ValidatorVoting(admin, registry, 12 hours, 12 hours, 2 hours);

        vm.startPrank(admin);
        registry.setVoting(address(voting));
        vToken.setAllowlist(address(registry), true);
        vm.stopPrank();

        _addValidator(val1, 100e18);

        market = newMarket(IResolver(address(voting)), "TEST", 100e18, false);
        vault = market.vault();
        vm.prank(admin);
        voting.authorizeMarket(address(market));

        fund(market, alice, 100_000e6);
        fund(market, challenger, 100_000e6);
        fund(market, disputer, 100_000e6);
        depositFor(market, alice, 10_000e6);
        vm.warp(block.timestamp + 1 hours);
    }

    function _addValidator(address v, uint256 stakeAmount) internal {
        vm.startPrank(admin);
        registry.addValidator(v);
        vToken.setAllowlist(v, true);
        vToken.mint(v, stakeAmount);
        vm.stopPrank();
        vm.startPrank(v);
        vToken.approve(address(registry), type(uint256).max);
        registry.stake(stakeAmount);
        vm.stopPrank();
    }

    function _commitment(uint256 voteId, uint256 priceWad, bytes32 salt, address voter)
        internal
        pure
        returns (bytes32)
    {
        return keccak256(abi.encode(voteId, priceWad, salt, voter));
    }

    function _fileAndDispute(uint256 claimWad) internal returns (uint256 voteId) {
        vm.prank(challenger);
        market.fileChallenge(claimWad);
        vm.prank(disputer);
        market.matchDispute();
        return market.getCurrentChallenge().voteId;
    }

    function _commitAndReveal(uint256 voteId, address voter, uint256 priceWad) internal {
        bytes32 salt = keccak256(abi.encode(voter, "salt"));
        vm.prank(voter);
        voting.commit(voteId, _commitment(voteId, priceWad, salt, voter));
    }

    function _revealAfterWindow(uint256 voteId, address voter, uint256 priceWad) internal {
        bytes32 salt = keccak256(abi.encode(voter, "salt"));
        vm.prank(voter);
        voting.reveal(voteId, priceWad, salt);
    }

    // ------------------------------------------------------------------
    // Token + registry
    // ------------------------------------------------------------------

    function test_tokenTransferRestricted() public {
        vm.prank(admin);
        vToken.mint(alice, 10e18); // mint fine even to non-allowlisted
        vm.prank(alice);
        vm.expectRevert(ValidatorToken.TransferRestricted.selector);
        vToken.transfer(bob, 1e18);
    }

    function test_openTransfersIsOneWay() public {
        vm.prank(admin);
        vToken.mint(alice, 10e18);
        vm.prank(admin);
        vToken.openTransfers();
        vm.prank(alice);
        vToken.transfer(bob, 1e18); // now unrestricted
        assertEq(vToken.balanceOf(bob), 1e18);
    }

    function test_onlyValidatorCanStake() public {
        vm.prank(admin);
        vToken.mint(alice, 10e18);
        vm.prank(alice);
        vm.expectRevert(ValidatorRegistry.NotValidator.selector);
        registry.stake(1e18);
    }

    function test_unstakeBlockedWhileCommitted() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);

        vm.prank(val1);
        vm.expectRevert(ValidatorRegistry.StakeLocked.selector);
        registry.unstake(100e18);

        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, 108e18);
        vm.prank(val1);
        registry.unstake(100e18); // lock released by reveal
        assertEq(vToken.balanceOf(val1), 100e18);
    }

    // ------------------------------------------------------------------
    // Commit-reveal mechanics
    // ------------------------------------------------------------------

    function test_nonValidatorCannotCommit() public {
        uint256 voteId = _fileAndDispute(110e18);
        vm.prank(alice);
        vm.expectRevert(ValidatorVoting.NotValidator.selector);
        voting.commit(voteId, bytes32(uint256(1)));
    }

    function test_doubleCommitReverts() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);
        vm.prank(val1);
        vm.expectRevert(ValidatorVoting.AlreadyCommitted.selector);
        voting.commit(voteId, bytes32(uint256(2)));
    }

    function test_commitAfterDeadlineReverts() public {
        uint256 voteId = _fileAndDispute(110e18);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(val1);
        vm.expectRevert(ValidatorVoting.CommitClosed.selector);
        voting.commit(voteId, bytes32(uint256(1)));
    }

    function test_revealBeforeCommitWindowClosesReverts() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);
        vm.prank(val1);
        vm.expectRevert(ValidatorVoting.RevealNotOpen.selector);
        voting.reveal(voteId, 108e18, keccak256(abi.encode(val1, "salt")));
    }

    function test_wrongRevealRejected() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);
        vm.warp(block.timestamp + 12 hours);
        vm.prank(val1);
        vm.expectRevert(ValidatorVoting.BadReveal.selector);
        voting.reveal(voteId, 999e18, keccak256(abi.encode(val1, "salt"))); // wrong price
        vm.prank(val1);
        vm.expectRevert(ValidatorVoting.BadReveal.selector);
        voting.reveal(voteId, 108e18, bytes32(uint256(123))); // wrong salt
    }

    function test_unauthorizedMarketCannotStartVote() public {
        vm.prank(alice);
        vm.expectRevert(ValidatorVoting.NotAuthorizedMarket.selector);
        voting.startVote(1, 100e18, 100e18, uint64(block.timestamp));
    }

    // ------------------------------------------------------------------
    // Full solo-validator flow (the MVP configuration)
    // ------------------------------------------------------------------

    function test_fullFlowSoloValidator() public {
        uint256 cBalBefore = usdc.balanceOf(challenger);
        uint256 voteId = _fileAndDispute(110e18);
        uint256 bond = market.getCurrentChallenge().bond;

        // commit window
        _commitAndReveal(voteId, val1, 111e18);
        // reveal window
        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, 111e18);
        // all committed validators revealed -> early finalize allowed
        voting.finalize(voteId);
        assertTrue(voting.isFinalized(voteId));
        assertEq(voting.median(voteId), 111e18, "median of one vote is that vote");

        // B-hour buffer, then snap
        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote();
        assertApproxEqRel(market.markPrice(), 111e18, 1e6);
        // 111 is within 5% of claim 110 -> challenger wins both bonds
        assertEq(usdc.balanceOf(challenger), cBalBefore + bond);
        assertVaultConservation(market);
    }

    function test_marketCannotResolveBeforeBuffer() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 111e18);
        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, 111e18);
        voting.finalize(voteId);
        vm.expectRevert(Market.VoteNotReady.selector);
        market.resolveWithVote();
    }

    // ------------------------------------------------------------------
    // Stake-weighted median (multi-validator)
    // ------------------------------------------------------------------

    function test_medianHonestMajorityAbsorbsMinorityLie() public {
        _addValidator(val2, 100e18);
        _addValidator(val3, 150e18); // corrupt, 150/350 ≈ 43% < 50%
        uint256 voteId = _fileAndDispute(110e18);

        _commitAndReveal(voteId, val1, 109e18); // honest
        _commitAndReveal(voteId, val2, 110e18); // honest
        _commitAndReveal(voteId, val3, 500e18); // coordinated lie

        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, 109e18);
        _revealAfterWindow(voteId, val2, 110e18);
        _revealAfterWindow(voteId, val3, 500e18);
        voting.finalize(voteId);

        // cumulative from lowest price: 109(100) -> 110(200 >= 175=half) ✓
        assertEq(voting.median(voteId), 110e18, "honest majority holds the median");
    }

    function test_medianCorruptMajorityControls() public {
        _addValidator(val2, 100e18);
        _addValidator(val3, 250e18); // corrupt, 250/450 ≈ 56% > 50%
        uint256 voteId = _fileAndDispute(110e18);

        _commitAndReveal(voteId, val1, 109e18);
        _commitAndReveal(voteId, val2, 110e18);
        _commitAndReveal(voteId, val3, 500e18);

        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, 109e18);
        _revealAfterWindow(voteId, val2, 110e18);
        _revealAfterWindow(voteId, val3, 500e18);
        voting.finalize(voteId);

        // the >50% threshold is sharp (implementation.md §3)
        assertEq(voting.median(voteId), 500e18, "a >50% stake majority drags the median");
    }

    /// Whatever the reveals are, the median is always one of the revealed
    /// prices and lies between min and max.
    function testFuzz_medianIsARevealedPrice(uint256 p1, uint256 p2, uint256 p3) public {
        p1 = bound(p1, 1e15, 1_000_000e18);
        p2 = bound(p2, 1e15, 1_000_000e18);
        p3 = bound(p3, 1e15, 1_000_000e18);
        _addValidator(val2, 70e18);
        _addValidator(val3, 130e18);
        uint256 voteId = _fileAndDispute(110e18);

        _commitAndReveal(voteId, val1, p1);
        _commitAndReveal(voteId, val2, p2);
        _commitAndReveal(voteId, val3, p3);
        vm.warp(block.timestamp + 12 hours);
        _revealAfterWindow(voteId, val1, p1);
        _revealAfterWindow(voteId, val2, p2);
        _revealAfterWindow(voteId, val3, p3);
        voting.finalize(voteId);

        uint256 m = voting.median(voteId);
        assertTrue(m == p1 || m == p2 || m == p3, "median must be a revealed price");
        uint256 lo = p1 < p2 ? (p1 < p3 ? p1 : p3) : (p2 < p3 ? p2 : p3);
        uint256 hi = p1 > p2 ? (p1 > p3 ? p1 : p3) : (p2 > p3 ? p2 : p3);
        assertGe(m, lo);
        assertLe(m, hi);
    }

    // ------------------------------------------------------------------
    // Degenerate rounds
    // ------------------------------------------------------------------

    function test_zeroRevealsFallsBackToRefPrice() public {
        uint256 voteId = _fileAndDispute(110e18);
        // nobody commits/reveals
        vm.warp(block.timestamp + 24 hours);
        voting.finalize(voteId);
        assertApproxEqRel(voting.median(voteId), 100e18, 1e12, "status-quo fallback");

        vm.warp(block.timestamp + 2 hours);
        market.resolveWithVote(); // market is not bricked
        assertApproxEqRel(market.markPrice(), 100e18, 1e12);
        assertVaultConservation(market);
    }

    function test_committedButUnrevealedCanRelease() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);
        vm.warp(block.timestamp + 24 hours); // missed reveal window
        vm.prank(val1);
        voting.releaseUnrevealed(voteId);
        vm.prank(val1);
        registry.unstake(100e18); // stake not trapped
    }

    function test_cannotFinalizeEarlyWithOutstandingCommits() public {
        uint256 voteId = _fileAndDispute(110e18);
        _commitAndReveal(voteId, val1, 108e18);
        vm.warp(block.timestamp + 12 hours);
        // val1 committed but hasn't revealed; window still open
        vm.expectRevert(ValidatorVoting.TooEarlyToFinalize.selector);
        voting.finalize(voteId);
    }
}
