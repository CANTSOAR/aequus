// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Script, console} from "forge-std/Script.sol";
import {MockUSDC} from "../src/MockUSDC.sol";
import {Market} from "../src/Market.sol";
import {MarketFactory} from "../src/MarketFactory.sol";
import {DisputePool} from "../src/DisputePool.sol";
import {ValidatorVoting} from "../src/ValidatorVoting.sol";

/// Drives one real end-to-end flow through a deployed stack, in stages
/// separated by the on-chain time windows (a bash driver sleeps between
/// stages on testnet; anvil rehearsals use evm_increaseTime).
///
/// Stage 1: faucet USDC, create a market (genesis proposal, gate escrowed)
/// Stage 2: resolve genesis (undisputed), deposit, open a long, file a
///          challenge, dispute it via the DisputePool, commit the vote
/// Stage 3: reveal the vote, finalize the median
/// Stage 4: resolve the challenge (price snaps to median), claim the pool
///          payout, close the position, withdraw
///
/// Env: FACTORY, plus MARKET from stage 1 onward. The deployer plays every
/// role (trader, challenger, pool backer, validator) — this exercises the
/// plumbing, not the economics.
contract SmokeBase is Script {
    uint256 internal pk;
    address internal me;
    MarketFactory internal factory;

    bytes32 internal constant SALT = keccak256("aequus-smoke-salt");
    uint256 internal constant VOTE_PRICE = 108e18;

    function _init() internal {
        pk = vm.envUint("PRIVATE_KEY");
        me = vm.addr(pk);
        factory = MarketFactory(vm.envAddress("FACTORY"));
    }

    function _market() internal view returns (Market) {
        return Market(vm.envAddress("MARKET"));
    }
}

contract SmokeStage1 is SmokeBase {
    function run() external {
        _init();
        MockUSDC usdc = MockUSDC(address(factory.token()));
        vm.startBroadcast(pk);
        usdc.faucet();
        usdc.approve(address(factory), type(uint256).max);
        address market = factory.createMarket("AEQ-DEMO (GOOG)", 100e18);
        vm.stopBroadcast();
        console.log("MARKET:", market);
        console.log("gate escrowed, genesis window running");
    }
}

contract SmokeStage2 is SmokeBase {
    function run() external {
        _init();
        Market market = _market();
        MockUSDC usdc = MockUSDC(address(factory.token()));
        DisputePool pool = DisputePool(factory.disputePoolOf(address(market)));
        ValidatorVoting voting = ValidatorVoting(address(market.resolver()));

        vm.startBroadcast(pk);
        market.resolveUndisputed(); // genesis accepted: market live at 100
        usdc.approve(address(market.vault()), type(uint256).max);
        market.deposit(5_000e6);
        market.openPosition(true, 1_000e6, 20_000); // 2x long

        market.fileChallenge(110e18); // claim: it's actually worth 110
        usdc.approve(address(pool), type(uint256).max);
        pool.deposit(type(uint128).max); // trimmed to the bond
        pool.activate(); // pool matches the dispute

        uint256 voteId = market.getCurrentChallenge().voteId;
        voting.commit(voteId, keccak256(abi.encode(voteId, VOTE_PRICE, SALT, me)));
        vm.stopBroadcast();

        console.log("market live, position open, challenge disputed, vote committed");
        console.log("voteId:", voteId);
        console.log("markPrice:", market.markPrice());
    }
}

contract SmokeStage3 is SmokeBase {
    function run() external {
        _init();
        Market market = _market();
        ValidatorVoting voting = ValidatorVoting(address(market.resolver()));
        uint256 voteId = market.getCurrentChallenge().voteId;

        vm.startBroadcast(pk);
        voting.reveal(voteId, VOTE_PRICE, SALT);
        voting.finalize(voteId); // all committed validators revealed
        vm.stopBroadcast();
        console.log("revealed + finalized; median:", voting.median(voteId));
    }
}

/// Stage 4: challenger (us) wins — median 108 is within A%=5% of claim 110 —
/// so the pool we also funded forfeits its bond to us (net wash, single
/// actor). We resolve, close the position, and withdraw everything.
contract SmokeStage4 is SmokeBase {
    function run() external {
        _init();
        Market market = _market();

        vm.startBroadcast(pk);
        market.resolveWithVote();
        market.closePosition();
        uint256 free = market.vault().freeCollateral(me);
        market.withdraw(free);
        vm.stopBroadcast();

        console.log("resolved to median:", market.markPrice());
        console.log("withdrew:", free);
        console.log("FULL FLOW COMPLETE");
    }
}
