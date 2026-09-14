// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

/// Deployers for a market's Vamm and Vault. Market calls these from its own
/// constructor (passing address(this) as the market) instead of `new Vamm` /
/// `new Vault` directly — that keeps Vamm's and Vault's ~8KB of creation
/// bytecode OUT of Market's initcode, so MarketDeployer stays under the
/// EIP-170 24.5KB runtime limit with headroom. See src/deployers/.
interface IVammDeployer {
    function deploy(address market, uint256 initialPrice, uint256 initialQuoteDepth)
        external
        returns (address);
}

interface IVaultDeployer {
    function deploy(address token, address market) external returns (address);
}
