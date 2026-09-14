// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// Stake accounting for the vetted validator set (new_idea.md §5, §7).
/// Deployed with a single allowlisted validator per mvp_scaffold.md; adding
/// more is an allowlist update, not a redeploy. Vote weight is staked
/// ValidatorToken; stake cannot be withdrawn while a commit is outstanding,
/// so a validator can't vote and immediately de-risk.
contract ValidatorRegistry is Ownable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    error NotValidator();
    error NotVotingContract();
    error StakeLocked();
    error InsufficientStake();
    error VotingAlreadySet();

    IERC20 public immutable stakeToken;
    address public voting; // ValidatorVoting, set once post-deploy

    mapping(address => bool) public isValidator;
    mapping(address => uint256) public stakeOf;
    mapping(address => uint256) public activeVoteLocks; // outstanding commits
    uint256 public totalStaked;
    uint256 public validatorCount;

    event ValidatorAdded(address indexed validator);
    event ValidatorRemoved(address indexed validator);
    event Staked(address indexed validator, uint256 amount);
    event Unstaked(address indexed validator, uint256 amount);

    constructor(address owner_, IERC20 stakeToken_) Ownable(owner_) {
        stakeToken = stakeToken_;
    }

    function setVoting(address voting_) external onlyOwner {
        if (voting != address(0)) revert VotingAlreadySet();
        voting = voting_;
    }

    function addValidator(address validator) external onlyOwner {
        if (!isValidator[validator]) {
            isValidator[validator] = true;
            validatorCount++;
            emit ValidatorAdded(validator);
        }
    }

    function removeValidator(address validator) external onlyOwner {
        if (isValidator[validator]) {
            isValidator[validator] = false;
            validatorCount--;
            emit ValidatorRemoved(validator);
        }
    }

    function stake(uint256 amount) external nonReentrant {
        if (!isValidator[msg.sender]) revert NotValidator();
        stakeOf[msg.sender] += amount;
        totalStaked += amount;
        stakeToken.safeTransferFrom(msg.sender, address(this), amount);
        emit Staked(msg.sender, amount);
    }

    /// Allowed even after removal from the validator set (funds are never
    /// trapped), but never while a commit is outstanding.
    function unstake(uint256 amount) external nonReentrant {
        if (activeVoteLocks[msg.sender] != 0) revert StakeLocked();
        if (stakeOf[msg.sender] < amount) revert InsufficientStake();
        stakeOf[msg.sender] -= amount;
        totalStaked -= amount;
        stakeToken.safeTransfer(msg.sender, amount);
        emit Unstaked(msg.sender, amount);
    }

    // --- voting-contract hooks ---

    function lockForVote(address validator) external {
        if (msg.sender != voting) revert NotVotingContract();
        activeVoteLocks[validator]++;
    }

    function releaseVoteLock(address validator) external {
        if (msg.sender != voting) revert NotVotingContract();
        if (activeVoteLocks[validator] > 0) activeVoteLocks[validator]--;
    }
}
