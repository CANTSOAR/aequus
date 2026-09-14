// SPDX-License-Identifier: MIT
pragma solidity 0.8.26;

import {mulDiv} from "@prb/math/src/Common.sol";

/// Virtual constant-product curve (x*y = k) for one market (new_idea.md §1–§2).
///
/// Pure math + reserve state; no knowledge of challenges, validators, or
/// collateral. Reserves are *virtual*: they set price and depth, they are not
/// funded assets. All values are 18-decimal fixed point ("wad"); `baseReserve`
/// is in synthetic base-asset units, `quoteReserve` in quote (USDC) units, so
/// price = quoteReserve / baseReserve.
///
/// Rounding always favors the curve: outputs round down, inputs round up.
///
/// Also maintains a price-cumulative ring buffer so the challenge-eligibility
/// check can read a TWAP instead of manipulable spot (implementation.md §5's
/// flash-loan concern).
contract Vamm {
    uint256 internal constant WAD = 1e18;
    /// Defensive ceiling on price (1e42 wad = 1e24 quote-per-base, astronomically
    /// above any real peg) so the uint192 price-cumulative accumulator can never
    /// truncate over the market's lifetime. Audit LOW.
    uint256 internal constant MAX_PRICE = 1e42;

    error NotMarket();
    error ZeroAmount();
    error InsufficientLiquidity();
    error PriceOutOfRange();

    address public immutable market;

    uint256 public baseReserve;
    uint256 public quoteReserve;

    // --- TWAP state ---
    struct Observation {
        uint64 timestamp;
        uint192 priceCumulative; // sum of price * elapsed-seconds, wad-seconds
    }

    uint256 public constant OBSERVATION_CARDINALITY = 48;
    uint256 public constant SNAPSHOT_INTERVAL = 5 minutes;

    Observation[OBSERVATION_CARDINALITY] public observations;
    uint256 public observationIndex; // next slot to write
    uint256 public observationCount; // how many slots are populated
    uint192 public priceCumulativeLast;
    uint64 public lastCumulativeUpdate;

    event ReservesChanged(uint256 baseReserve, uint256 quoteReserve, uint256 price);

    modifier onlyMarket() {
        if (msg.sender != market) revert NotMarket();
        _;
    }

    constructor(address market_, uint256 initialPrice, uint256 initialQuoteDepth) {
        require(initialPrice > 0 && initialQuoteDepth > 0, "bad init");
        if (initialPrice > MAX_PRICE) revert PriceOutOfRange();
        market = market_;
        quoteReserve = initialQuoteDepth;
        baseReserve = mulDiv(initialQuoteDepth, WAD, initialPrice);
        lastCumulativeUpdate = uint64(block.timestamp);
        _writeObservation();
    }

    // ------------------------------------------------------------------
    // Views
    // ------------------------------------------------------------------

    function price() public view returns (uint256) {
        return mulDiv(quoteReserve, WAD, baseReserve);
    }

    /// Cumulative as of now (accumulator + spot price over time since last write).
    function currentCumulative() public view returns (uint192) {
        return priceCumulativeLast + uint192(price() * (block.timestamp - lastCumulativeUpdate));
    }

    /// Time-weighted average price over (up to) `window` seconds. Uses the
    /// newest observation at least `window` old; falls back to the oldest
    /// available observation, and to spot if no elapsed history exists. The
    /// point is that a same-block (flash-loan) reserve manipulation cannot
    /// move this value.
    function twap(uint256 window) external view returns (uint256) {
        uint256 target = window >= block.timestamp ? 0 : block.timestamp - window;
        Observation memory best;
        bool found;
        for (uint256 i = 0; i < observationCount; i++) {
            Observation memory o = observations[i];
            if (o.timestamp <= target && (!found || o.timestamp > best.timestamp)) {
                best = o;
                found = true;
            }
        }
        if (!found) {
            // no observation old enough: use the oldest one we have
            for (uint256 i = 0; i < observationCount; i++) {
                Observation memory o = observations[i];
                if (!found || o.timestamp < best.timestamp) {
                    best = o;
                    found = true;
                }
            }
        }
        if (!found || best.timestamp >= block.timestamp) return price();
        return (currentCumulative() - best.priceCumulative) / (block.timestamp - best.timestamp);
    }

    /// Quote a buy without executing (frontend helper).
    function quoteBuyBase(uint256 quoteIn) external view returns (uint256 baseOut) {
        uint256 newQuote = quoteReserve + quoteIn;
        uint256 newBase = _ceilDiv(baseReserve * quoteReserve, newQuote);
        return baseReserve - newBase;
    }

    // ------------------------------------------------------------------
    // Swaps (market only)
    // ------------------------------------------------------------------

    /// Exact quote in -> base out. (Open long.)
    function buyBase(uint256 quoteIn) external onlyMarket returns (uint256 baseOut) {
        if (quoteIn == 0) revert ZeroAmount();
        _update();
        uint256 k = baseReserve * quoteReserve;
        uint256 newQuote = quoteReserve + quoteIn;
        uint256 newBase = _ceilDiv(k, newQuote);
        baseOut = baseReserve - newBase;
        baseReserve = newBase;
        quoteReserve = newQuote;
        emit ReservesChanged(newBase, newQuote, price());
    }

    /// Exact base in -> quote out. (Close long.)
    function sellBase(uint256 baseIn) external onlyMarket returns (uint256 quoteOut) {
        if (baseIn == 0) revert ZeroAmount();
        _update();
        uint256 k = baseReserve * quoteReserve;
        uint256 newBase = baseReserve + baseIn;
        uint256 newQuote = _ceilDiv(k, newBase);
        quoteOut = quoteReserve - newQuote;
        baseReserve = newBase;
        quoteReserve = newQuote;
        emit ReservesChanged(newBase, newQuote, price());
    }

    /// Exact quote out -> base in. (Open short: sell base to receive an exact
    /// quote notional.)
    function sellBaseExactOut(uint256 quoteOut) external onlyMarket returns (uint256 baseIn) {
        if (quoteOut == 0) revert ZeroAmount();
        if (quoteOut >= quoteReserve) revert InsufficientLiquidity();
        _update();
        uint256 k = baseReserve * quoteReserve;
        uint256 newQuote = quoteReserve - quoteOut;
        uint256 newBase = _ceilDiv(k, newQuote);
        baseIn = newBase - baseReserve;
        baseReserve = newBase;
        quoteReserve = newQuote;
        emit ReservesChanged(newBase, newQuote, price());
    }

    /// Exact base out -> quote in. (Close short: buy back an exact base size.)
    function buyBaseExactOut(uint256 baseOut) external onlyMarket returns (uint256 quoteIn) {
        if (baseOut == 0) revert ZeroAmount();
        if (baseOut >= baseReserve) revert InsufficientLiquidity();
        _update();
        uint256 k = baseReserve * quoteReserve;
        uint256 newBase = baseReserve - baseOut;
        uint256 newQuote = _ceilDiv(k, newBase);
        quoteIn = newQuote - quoteReserve;
        baseReserve = newBase;
        quoteReserve = newQuote;
        emit ReservesChanged(newBase, newQuote, price());
    }

    // ------------------------------------------------------------------
    // Depth / price administration (market only)
    // ------------------------------------------------------------------

    /// Scale both reserves so quote depth hits `targetQuoteDepth`, preserving
    /// price. Called by the market when TVL changes so depth tracks real
    /// deposited collateral (new_idea.md §1: depth must scale with TVL).
    function rerateDepth(uint256 targetQuoteDepth) external onlyMarket {
        if (targetQuoteDepth == 0) revert ZeroAmount();
        _update();
        baseReserve = mulDiv(baseReserve, targetQuoteDepth, quoteReserve);
        quoteReserve = targetQuoteDepth;
        emit ReservesChanged(baseReserve, quoteReserve, price());
    }

    /// Snap the curve to a new price, preserving quote depth. Used when a
    /// challenge resolves (new_idea.md §6). Note: this deliberately re-marks
    /// every open position — that is the point of a resolution.
    function repegPrice(uint256 newPrice) external onlyMarket {
        if (newPrice == 0) revert ZeroAmount();
        if (newPrice > MAX_PRICE) revert PriceOutOfRange();
        _update();
        baseReserve = mulDiv(quoteReserve, WAD, newPrice);
        emit ReservesChanged(baseReserve, quoteReserve, price());
    }

    // ------------------------------------------------------------------
    // Internals
    // ------------------------------------------------------------------

    /// Accrue the price accumulator with the *pre-mutation* price, and write a
    /// ring-buffer observation at most once per SNAPSHOT_INTERVAL.
    function _update() internal {
        uint64 nowTs = uint64(block.timestamp);
        if (nowTs > lastCumulativeUpdate) {
            priceCumulativeLast += uint192(price() * (nowTs - lastCumulativeUpdate));
            lastCumulativeUpdate = nowTs;
        }
        uint256 newestIdx =
            (observationIndex + OBSERVATION_CARDINALITY - 1) % OBSERVATION_CARDINALITY;
        if (observationCount == 0 || nowTs >= observations[newestIdx].timestamp + SNAPSHOT_INTERVAL) {
            _writeObservation();
        }
    }

    function _writeObservation() internal {
        observations[observationIndex] =
            Observation({timestamp: uint64(block.timestamp), priceCumulative: priceCumulativeLast});
        observationIndex = (observationIndex + 1) % OBSERVATION_CARDINALITY;
        if (observationCount < OBSERVATION_CARDINALITY) observationCount++;
    }

    function _ceilDiv(uint256 a, uint256 b) internal pure returns (uint256) {
        return (a + b - 1) / b;
    }
}
