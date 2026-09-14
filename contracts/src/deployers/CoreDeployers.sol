// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {Vamm} from "../Vamm.sol";
import {Vault} from "../Vault.sol";
import {IVammDeployer, IVaultDeployer} from "../interfaces/IDeployers.sol";

/// Stateless helpers that hold Vamm's / Vault's creation bytecode so it isn't
/// embedded in Market's initcode (which would push MarketDeployer past the
/// EIP-170 limit). Market calls these from its constructor. No auth: they only
/// ever construct a Vamm/Vault bound to the market address the caller passes,
/// which gets the caller nothing it couldn't do by deploying one itself.
contract VammDeployer is IVammDeployer {
    function deploy(address market, uint256 initialPrice, uint256 initialQuoteDepth)
        external
        returns (address)
    {
        return address(new Vamm(market, initialPrice, initialQuoteDepth));
    }
}

contract VaultDeployer is IVaultDeployer {
    function deploy(address token, address market) external returns (address) {
        return address(new Vault(IERC20(token), market));
    }
}
