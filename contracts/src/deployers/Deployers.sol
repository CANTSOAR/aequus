// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Market} from "../Market.sol";
import {DisputePool} from "../DisputePool.sol";
import {IResolver} from "../interfaces/IResolver.sol";

/// Creation-bytecode holders. MarketFactory cannot embed `new Market` /
/// `new DisputePool` directly — Market's initcode alone is ~23KB, which blows
/// the factory past the EIP-170 24.5KB runtime limit — so each lives in its
/// own tiny deployer that the factory calls. No auth needed: everything these
/// deploy is bound to the factory passed in, and deploying an orphan market
/// gets an attacker nothing the constructor wouldn't give them anyway.

contract MarketDeployer {
    function deploy(
        IERC20 token,
        Market.Params memory params,
        IResolver resolver,
        address factory,
        string memory assetName,
        uint256 initialPriceWad,
        address vammDeployer,
        address vaultDeployer
    ) external returns (Market) {
        return new Market(
            token, params, resolver, factory, assetName, initialPriceWad, true, vammDeployer, vaultDeployer
        );
    }
}

contract PoolDeployer {
    function deploy(IERC20 token, Market market) external returns (DisputePool) {
        return new DisputePool(token, market);
    }
}
