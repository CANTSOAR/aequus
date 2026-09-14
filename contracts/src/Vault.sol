// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {mulDiv} from "@prb/math/src/Common.sol";

/// Real collateral accounting for one market (new_idea.md §1: "the vault only
/// holds real money once traders deposit their own collateral").
///
/// Only the owning Market may move funds. The vault is a strict ledger — every
/// USDC it holds is attributed to exactly one bucket, and the conservation
/// property `token.balanceOf(vault) == totalFree + totalMargin + pnlPool +
/// insuranceFund + bondEscrow` holds after every operation (fuzz-tested).
///
/// PnL nets between winning and losing traders: realized losses accrue to
/// `pnlPool`, realized gains are paid from `pnlPool` first and `insuranceFund`
/// second. If both are empty the residual gain is *dropped* and logged as bad
/// debt rather than minted from thin air — the vault can never be over-drawn.
/// (Path-dependent vAMM PnL means gains/losses don't net to zero exactly;
/// trading fees and the market-creation gate seed the insurance fund to absorb
/// this. Known MVP limitation, acceptable on testnet.)
///
/// Units: token amounts are 6-decimal USDC; prices/notionals/sizes are 18-dec
/// wads. `margin` is stored in 6-dec, converted at the math boundary.
contract Vault {
    using SafeERC20 for IERC20;

    uint256 internal constant WAD = 1e18;
    uint256 internal constant USDC_TO_WAD = 1e12;

    error NotMarket();
    error InsufficientFree();
    error InsufficientMargin();

    IERC20 public immutable token;
    address public immutable market;

    struct Position {
        int256 baseSize; // wad; >0 long, <0 short
        uint256 openNotional; // wad quote paid (long) / received (short) at open
        uint256 margin; // 6-dec USDC locked against this position
    }

    mapping(address => uint256) public freeCollateral; // 6-dec
    mapping(address => Position) internal _positions;

    uint256 public totalFree; // Σ freeCollateral
    uint256 public totalMargin; // Σ position margins
    uint256 public pnlPool; // realized losses awaiting realized winners
    uint256 public insuranceFund; // fees + converted creation gate
    uint256 public bondEscrow; // challenge/dispute bonds held (phase 2+)

    event BadDebt(address indexed trader, uint256 unpaidGain);

    modifier onlyMarket() {
        if (msg.sender != market) revert NotMarket();
        _;
    }

    constructor(IERC20 token_, address market_) {
        token = token_;
        market = market_;
    }

    function positions(address trader) external view returns (Position memory) {
        return _positions[trader];
    }

    // ------------------------------------------------------------------
    // Collateral in/out (market only; market holds the reentrancy guard)
    // ------------------------------------------------------------------

    function deposit(address from, uint256 amount) external onlyMarket {
        freeCollateral[from] += amount;
        totalFree += amount;
        token.safeTransferFrom(from, address(this), amount);
    }

    function withdraw(address to, uint256 amount) external onlyMarket {
        if (freeCollateral[to] < amount) revert InsufficientFree();
        freeCollateral[to] -= amount;
        totalFree -= amount;
        token.safeTransfer(to, amount);
    }

    /// Move free collateral into a position's margin.
    function lockMargin(address trader, uint256 amount) external onlyMarket {
        if (freeCollateral[trader] < amount) revert InsufficientFree();
        freeCollateral[trader] -= amount;
        totalFree -= amount;
        _positions[trader].margin += amount;
        totalMargin += amount;
    }

    /// Charge a fee out of free collateral into the insurance fund.
    function chargeFee(address trader, uint256 amount) external onlyMarket {
        if (freeCollateral[trader] < amount) revert InsufficientFree();
        freeCollateral[trader] -= amount;
        totalFree -= amount;
        insuranceFund += amount;
    }

    function setPosition(address trader, int256 baseSize, uint256 openNotional)
        external
        onlyMarket
    {
        _positions[trader].baseSize = baseSize;
        _positions[trader].openNotional = openNotional;
    }

    /// Settle a fully-closed position: apply realized pnl to margin through
    /// the pnlPool, pay `feeToInsurance` and `feeToRecipient` from the
    /// proceeds, credit the rest to `creditTo` (trader on close, split with
    /// liquidator on liquidation). Returns what was actually credited.
    function settleClose(
        address trader,
        int256 pnlWad,
        uint256 feeToInsurance,
        uint256 feeToRecipient,
        address feeRecipient
    ) external onlyMarket returns (uint256 credited) {
        Position memory p = _positions[trader];
        uint256 margin = p.margin;
        totalMargin -= margin;
        delete _positions[trader];

        uint256 proceeds; // 6-dec amount leaving the position
        if (pnlWad >= 0) {
            uint256 gain = uint256(pnlWad) / USDC_TO_WAD; // floor, favors vault
            uint256 fromPool = gain <= pnlPool ? gain : pnlPool;
            pnlPool -= fromPool;
            uint256 rest = gain - fromPool;
            uint256 fromInsurance = rest <= insuranceFund ? rest : insuranceFund;
            insuranceFund -= fromInsurance;
            uint256 unpaid = rest - fromInsurance;
            if (unpaid > 0) emit BadDebt(trader, unpaid);
            proceeds = margin + fromPool + fromInsurance;
        } else {
            uint256 loss = _ceilDiv(uint256(-pnlWad), USDC_TO_WAD); // ceil, favors vault
            uint256 covered = loss <= margin ? loss : margin;
            pnlPool += covered;
            if (loss > margin) emit BadDebt(trader, 0); // underwater: shortfall stays unfunded
            proceeds = margin - covered;
        }

        // fees come out of proceeds, clamped — a liquidation of a dust
        // position can't pay a full fee
        uint256 feeIns = feeToInsurance <= proceeds ? feeToInsurance : proceeds;
        insuranceFund += feeIns;
        proceeds -= feeIns;
        uint256 feeRec = feeToRecipient <= proceeds ? feeToRecipient : proceeds;
        if (feeRec > 0) {
            freeCollateral[feeRecipient] += feeRec;
            proceeds -= feeRec;
        }

        freeCollateral[trader] += proceeds;
        totalFree += proceeds + feeRec;
        return proceeds;
    }

    /// Fund the insurance fund directly (creation gate conversion, phase 5+).
    function fundInsurance(address from, uint256 amount) external onlyMarket {
        insuranceFund += amount;
        token.safeTransferFrom(from, address(this), amount);
    }

    // --- bond escrow (challenge machinery, phase 2+) ---

    function escrowBond(address from, uint256 amount) external onlyMarket {
        bondEscrow += amount;
        token.safeTransferFrom(from, address(this), amount);
    }

    /// Pay escrowed bond money out (bond return or forfeiture payout).
    function payFromEscrow(address to, uint256 amount) external onlyMarket {
        bondEscrow -= amount; // reverts on underflow — can't overpay escrow
        token.safeTransfer(to, amount);
    }

    /// Move escrowed bond money into the insurance fund (genesis gate
    /// conversion after an accepted proposal).
    function escrowToInsurance(uint256 amount) external onlyMarket {
        bondEscrow -= amount;
        insuranceFund += amount;
    }

    // ------------------------------------------------------------------
    // Equity / liquidation math (views)
    // ------------------------------------------------------------------

    function notionalWad(address trader, uint256 price) public view returns (uint256) {
        Position memory p = _positions[trader];
        return mulDiv(_abs(p.baseSize), price, WAD);
    }

    /// margin + unrealized PnL at `price`, as a signed wad.
    function equityWad(address trader, uint256 price) public view returns (int256) {
        Position memory p = _positions[trader];
        if (p.baseSize == 0) return int256(p.margin * USDC_TO_WAD);
        uint256 markValue = mulDiv(_abs(p.baseSize), price, WAD);
        int256 pnl = p.baseSize > 0
            ? int256(markValue) - int256(p.openNotional)
            : int256(p.openNotional) - int256(markValue);
        return int256(p.margin * USDC_TO_WAD) + pnl;
    }

    /// True when equity < maintenanceMarginRatio (wad) of current notional.
    function isLiquidatable(address trader, uint256 price, uint256 maintenanceMarginRatio)
        external
        view
        returns (bool)
    {
        Position memory p = _positions[trader];
        if (p.baseSize == 0) return false;
        int256 eq = equityWad(trader, price);
        uint256 required = mulDiv(notionalWad(trader, price), maintenanceMarginRatio, WAD);
        return eq < int256(required);
    }

    function _abs(int256 x) internal pure returns (uint256) {
        return x >= 0 ? uint256(x) : uint256(-x);
    }

    function _ceilDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a + b - 1) / b;
    }
}
