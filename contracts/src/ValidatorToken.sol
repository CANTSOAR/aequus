// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/// The validator token (new_idea.md §7): held privately for now, so transfers
/// are restricted to an owner-managed allowlist. `openTransfers()` is the
/// explicit, deliberate, one-way path to free distribution — once flipped it
/// cannot be re-restricted (implementation.md §2's requirement).
contract ValidatorToken is ERC20, Ownable {
    error TransferRestricted();

    bool public transfersOpen;
    mapping(address => bool) public allowlist;

    event AllowlistSet(address indexed account, bool allowed);
    event TransfersOpened();

    constructor(address owner_) ERC20("Aequus Validator", "AEQV") Ownable(owner_) {
        allowlist[owner_] = true;
    }

    function setAllowlist(address account, bool allowed) external onlyOwner {
        allowlist[account] = allowed;
        emit AllowlistSet(account, allowed);
    }

    /// One-way switch to open distribution. Revisit new_idea.md §5 quorum and
    /// §8 cap calibration before ever calling this.
    function openTransfers() external onlyOwner {
        transfersOpen = true;
        emit TransfersOpened();
    }

    function mint(address to, uint256 amount) external onlyOwner {
        _mint(to, amount);
    }

    function _update(address from, address to, uint256 value) internal override {
        // mint/burn always allowed; transfers need both ends allowlisted
        // during the private phase
        if (!transfersOpen && from != address(0) && to != address(0)) {
            if (!allowlist[from] || !allowlist[to]) revert TransferRestricted();
        }
        super._update(from, to, value);
    }
}
