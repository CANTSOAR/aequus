// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

import {Market} from "./Market.sol";
import {DisputePool} from "./DisputePool.sol";
import {MarketDeployer, PoolDeployer} from "./deployers/Deployers.sol";
import {VammDeployer, VaultDeployer} from "./deployers/CoreDeployers.sol";
import {IResolver, IMarketFactory} from "./interfaces/IResolver.sol";

/// Creates markets and enforces the two platform-wide rules that can't live
/// in any single market:
///
/// 1. The capital gate (mvp_scaffold.md, decided): creating a market costs
///    `100 USDC * (existing live markets + 1)`. Enforced here at creation so
///    it can't be bypassed by calling Vault/Market directly. The gate is
///    escrowed as the genesis-proposal bond (new_idea.md §1: creation reuses
///    the challenge machinery) and converts into the market's insurance fund
///    if the proposal stands.
///
/// 2. The concurrent-challenge cap K (new_idea.md §8): at most K markets
///    platform-wide may have an open challenge at once. Genesis proposals
///    count — they reach the same validators. K is deliberately loose during
///    the solo-validator phase (mvp_scaffold.md) and MUST be recalibrated via
///    `K * max_single_market_exposure < cost_to_corrupt_validator_majority`
///    the moment a second validator joins.
contract MarketFactory is Ownable, ReentrancyGuard, IMarketFactory {
    using SafeERC20 for IERC20;

    error NotAMarket();
    error ChallengeCapReached();
    error BadArgument();

    uint256 public constant BASE_GATE = 100e6; // 100 USDC

    IERC20 public immutable token;
    IResolver public immutable resolver;
    MarketDeployer public immutable marketDeployer;
    PoolDeployer public immutable poolDeployer;
    VammDeployer public immutable vammDeployer;
    VaultDeployer public immutable vaultDeployer;

    Market.Params public defaultParams;
    uint256 public maxConcurrentChallenges; // K

    uint256 public liveMarketCount;
    uint256 public openChallengeCount;
    address[] public allMarkets;
    mapping(address => bool) public isMarket;
    mapping(address => address) public disputePoolOf;

    event MarketCreated(
        address indexed market,
        address indexed creator,
        address disputePool,
        string assetName,
        uint256 initialPriceWad,
        uint256 gatePaid
    );
    event ChallengeCapSet(uint256 k);

    constructor(
        address owner_,
        IERC20 token_,
        IResolver resolver_,
        MarketDeployer marketDeployer_,
        PoolDeployer poolDeployer_,
        Market.Params memory defaultParams_,
        uint256 k
    ) Ownable(owner_) {
        token = token_;
        resolver = resolver_;
        marketDeployer = marketDeployer_;
        poolDeployer = poolDeployer_;
        // core deployers are internal plumbing, created here so the factory's
        // constructor signature stays stable
        vammDeployer = new VammDeployer();
        vaultDeployer = new VaultDeployer();
        defaultParams = defaultParams_;
        maxConcurrentChallenges = k;
    }

    // ------------------------------------------------------------------
    // Creation
    // ------------------------------------------------------------------

    /// Gate for the next market: 100 USDC * (live markets + 1).
    function currentGate() public view returns (uint256) {
        return BASE_GATE * (liveMarketCount + 1);
    }

    /// Create a market pegged to `assetName` with a proposed starting price.
    /// Pulls the capital gate from the caller (approve this factory first)
    /// and files it as the genesis-proposal bond. The market opens for
    /// trading only once the proposal survives its challenge window (or a
    /// validator vote, if disputed).
    function createMarket(string calldata assetName, uint256 initialPriceWad)
        external
        nonReentrant
        returns (address marketAddr)
    {
        if (bytes(assetName).length == 0 || initialPriceWad == 0) revert BadArgument();
        // genesis is an open challenge: respect the platform-wide cap
        if (openChallengeCount >= maxConcurrentChallenges) revert ChallengeCapReached();
        openChallengeCount++;

        uint256 gate = currentGate();
        Market market = marketDeployer.deploy(
            token,
            defaultParams,
            resolver,
            address(this),
            assetName,
            initialPriceWad,
            address(vammDeployer),
            address(vaultDeployer)
        );
        DisputePool pool = poolDeployer.deploy(token, market);
        resolver.authorizeMarket(address(market));

        isMarket[address(market)] = true;
        allMarkets.push(address(market));
        disputePoolOf[address(market)] = address(pool);

        token.safeTransferFrom(msg.sender, address(this), gate);
        token.forceApprove(address(market.vault()), gate);
        market.initGenesis(msg.sender, gate);

        emit MarketCreated(address(market), msg.sender, address(pool), assetName, initialPriceWad, gate);
        return address(market);
    }

    // ------------------------------------------------------------------
    // Market callbacks (cap accounting)
    // ------------------------------------------------------------------

    function onChallengeOpened() external {
        if (!isMarket[msg.sender]) revert NotAMarket();
        if (openChallengeCount >= maxConcurrentChallenges) revert ChallengeCapReached();
        openChallengeCount++;
    }

    function onChallengeClosed() external {
        if (!isMarket[msg.sender]) revert NotAMarket();
        openChallengeCount--;
    }

    /// Genesis resolved: its challenge slot frees up and the market starts
    /// counting toward the capital gate.
    function onMarketLive() external {
        if (!isMarket[msg.sender]) revert NotAMarket();
        openChallengeCount--;
        liveMarketCount++;
    }

    // ------------------------------------------------------------------
    // Admin / views
    // ------------------------------------------------------------------

    /// Recalibrate K. Required reading before raising it: new_idea.md §8.
    function setChallengeCap(uint256 k) external onlyOwner {
        if (k == 0) revert BadArgument();
        maxConcurrentChallenges = k;
        emit ChallengeCapSet(k);
    }

    /// Applies to future markets only; existing markets keep their params.
    function setDefaultParams(Market.Params calldata p) external onlyOwner {
        defaultParams = p;
    }

    function marketCount() external view returns (uint256) {
        return allMarkets.length;
    }

    function getMarkets() external view returns (address[] memory) {
        return allMarkets;
    }
}
