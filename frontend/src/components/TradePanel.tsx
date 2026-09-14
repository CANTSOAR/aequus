"use client";

import { useMemo, useState } from "react";
import type { Address } from "viem";
import { formatUnits, maxUint256 } from "viem";
import { useAccount } from "wagmi";
import { marketAbi, mockUsdcAbi } from "@/abis";
import { FaucetButton } from "@/components/FaucetButton";
import { useAccountMarket } from "@/hooks/useMarket";
import { useTx } from "@/hooks/useTx";
import { deployment } from "@/lib/deployment";
import {
  formatLeverage,
  formatPrice,
  formatUsdc,
  formatWadUsd,
  LEVERAGE_MAX_BPS,
  LEVERAGE_ONE_X_BPS,
  parseUsdc,
  WAD,
} from "@/lib/format";
import { MARKET_STATUS } from "@/lib/types";

interface Props {
  market: Address;
  vault: Address | undefined;
  markPrice: bigint | undefined;
  status: number | undefined;
  onChanged: () => void;
}

const LEV_MARKS = [10_000, 20_000, 30_000, 40_000, 50_000];

export function TradePanel({ market, vault, markPrice, status, onChanged }: Props) {
  const { address: account } = useAccount();
  const acct = useAccountMarket(vault);
  const { send, busy } = useTx();

  const [isLong, setIsLong] = useState(true);
  const [amountInput, setAmountInput] = useState("");
  const [leverageBps, setLeverageBps] = useState(LEVERAGE_ONE_X_BPS);
  const [advanced, setAdvanced] = useState(false);

  const margin = parseUsdc(amountInput);
  const isLive = status === MARKET_STATUS.LIVE;

  const position = acct.position;
  const hasPosition = position !== undefined && position.baseSize !== 0n;

  // ---- estimate (all 6-dec unless noted) ----
  const est = useMemo(() => {
    if (margin === null || margin === 0n) return null;
    const notional6 = (margin * BigInt(leverageBps)) / 10_000n;
    const fee6 = (notional6 + 999n) / 1000n; // ~0.1%, rounded up
    const total6 = margin + fee6;
    return { notional6, fee6, total6 };
  }, [margin, leverageBps]);

  const walletBal = acct.usdcBalance ?? 0n;
  const needsApproval =
    est !== null && (acct.vaultAllowance ?? 0n) < est.total6;
  const insufficientWallet = est !== null && walletBal < est.total6;

  const disabled = !deployment.deployed || !account || !vault || busy;
  const refresh = () => {
    acct.refetch();
    onChanged();
  };

  // ---- position math ----
  const posInfo = useMemo(() => {
    if (!hasPosition || !position) return null;
    const long = position.baseSize > 0n;
    const absSize = long ? position.baseSize : -position.baseSize;
    const entryPrice = absSize > 0n ? (position.openNotional * WAD) / absSize : 0n;
    const pnlWad =
      markPrice === undefined
        ? undefined
        : long
          ? (absSize * markPrice) / WAD - position.openNotional
          : position.openNotional - (absSize * markPrice) / WAD;
    const pnlPct =
      pnlWad === undefined || position.margin === 0n
        ? undefined
        : Number(formatUnits(pnlWad, 18)) /
          Number(formatUnits(position.margin, 6));
    return { long, absSize, entryPrice, pnlWad, pnlPct };
  }, [hasPosition, position, markPrice]);

  return (
    <section className="panel">
      <div className="panel-head">
        <h2 className="panel-title">Trade</h2>
        <span className="num text-xs text-ink-400">
          wallet{" "}
          <span className="text-ink-200">{formatUsdc(acct.usdcBalance)}</span> ·
          free <span className="text-ink-200">{formatUsdc(acct.freeCollateral)}</span>{" "}
          tUSDC
        </span>
      </div>

      <div className="panel-body space-y-5">
        {!account ? (
          <p className="help">Connect a wallet to trade this market.</p>
        ) : walletBal === 0n ? (
          <div className="surface-inset flex items-center justify-between gap-3 p-3">
            <p className="help">You have no test USDC yet.</p>
            <FaucetButton />
          </div>
        ) : null}

        {!isLive && (
          <div className="rounded-xl border border-warn/40 bg-warn/10 px-3.5 py-2.5 text-[13px] text-warn">
            Trading opens once the genesis challenge window resolves and the
            market goes live.
          </div>
        )}

        {/* ---- open (only when flat) ---- */}
        {!hasPosition && (
          <div className="space-y-4">
            {/* long / short segmented */}
            <div className="grid grid-cols-2 gap-2 rounded-xl bg-ink-850 p-1">
              <button
                type="button"
                onClick={() => setIsLong(true)}
                className={`rounded-lg py-2.5 text-sm font-semibold transition-all ${
                  isLong
                    ? "bg-long/20 text-long ring-1 ring-inset ring-long/40"
                    : "text-ink-400 hover:text-ink-200"
                }`}
              >
                ▲ Long
              </button>
              <button
                type="button"
                onClick={() => setIsLong(false)}
                className={`rounded-lg py-2.5 text-sm font-semibold transition-all ${
                  !isLong
                    ? "bg-short/20 text-short ring-1 ring-inset ring-short/40"
                    : "text-ink-400 hover:text-ink-200"
                }`}
              >
                ▼ Short
              </button>
            </div>

            {/* amount */}
            <div>
              <div className="mb-1.5 flex items-center justify-between">
                <span className="field-label mb-0">Amount to commit</span>
                <button
                  type="button"
                  className="text-xs font-semibold text-accent hover:underline disabled:opacity-40"
                  disabled={walletBal === 0n}
                  onClick={() => {
                    // leave a little headroom for the fee
                    const usable = walletBal > 5_000n ? walletBal - 5_000n : 0n;
                    setAmountInput(formatUnits(usable, 6));
                  }}
                >
                  Max
                </button>
              </div>
              <div className="relative">
                <input
                  className="input pr-16"
                  placeholder="0.00"
                  inputMode="decimal"
                  value={amountInput}
                  onChange={(e) => setAmountInput(e.target.value)}
                />
                <span className="absolute right-3.5 top-1/2 -translate-y-1/2 text-sm text-ink-500">
                  tUSDC
                </span>
              </div>
            </div>

            {/* leverage */}
            <div>
              <div className="mb-1.5 flex items-baseline justify-between">
                <span className="field-label mb-0">Leverage</span>
                <span className="num text-sm font-semibold text-ink-100">
                  {formatLeverage(leverageBps)}
                </span>
              </div>
              <input
                type="range"
                min={LEVERAGE_ONE_X_BPS}
                max={LEVERAGE_MAX_BPS}
                step={5_000}
                value={leverageBps}
                onChange={(e) => setLeverageBps(Number(e.target.value))}
                className="w-full"
              />
              <div className="mt-1 flex justify-between text-[10px] text-ink-500">
                {LEV_MARKS.map((lv) => (
                  <span key={lv}>{lv / 10_000}x</span>
                ))}
              </div>
            </div>

            {/* summary */}
            <div className="surface-inset space-y-2 p-3.5 text-[13px]">
              <SummaryRow
                k="Position size"
                v={est ? `${formatUsdc(est.notional6)} tUSDC` : "—"}
              />
              <SummaryRow k="Est. entry" v={formatPrice(markPrice)} />
              <SummaryRow
                k="Trading fee"
                v={est ? `${formatUsdc(est.fee6)} tUSDC` : "—"}
                muted
              />
              <div className="my-1 border-t border-ink-700/60" />
              <SummaryRow
                k="You pay"
                v={est ? `${formatUsdc(est.total6)} tUSDC` : "—"}
                strong
              />
            </div>

            {insufficientWallet && (
              <p className="text-[13px] text-short">
                Not enough tUSDC in your wallet — reduce the amount or grab more
                from the faucet.
              </p>
            )}

            {/* action */}
            {needsApproval && !insufficientWallet ? (
              <button
                type="button"
                className="btn btn-lg w-full"
                disabled={disabled || est === null}
                title="One-time approval so the market can pull your tUSDC"
                onClick={async () => {
                  if (!vault || !deployment.usdc) return;
                  const ok = await send("Approve tUSDC", {
                    abi: mockUsdcAbi,
                    address: deployment.usdc,
                    functionName: "approve",
                    args: [vault, maxUint256],
                  });
                  if (ok) refresh();
                }}
              >
                Approve tUSDC (one-time)
              </button>
            ) : (
              <button
                type="button"
                className={`btn btn-lg w-full ${isLong ? "btn-long-solid" : "btn-short-solid"}`}
                disabled={
                  disabled ||
                  !isLive ||
                  margin === null ||
                  margin === 0n ||
                  insufficientWallet
                }
                onClick={async () => {
                  if (margin === null) return;
                  const ok = await send(
                    `${isLong ? "Long" : "Short"} ${formatUsdc(margin)} tUSDC @ ${formatLeverage(leverageBps)}`,
                    {
                      abi: marketAbi,
                      address: market,
                      functionName: "depositAndOpen",
                      args: [isLong, margin, BigInt(leverageBps)],
                    },
                  );
                  if (ok) {
                    setAmountInput("");
                    refresh();
                  }
                }}
              >
                {isLong ? "Go long" : "Go short"}
                {est ? ` · ${formatUsdc(est.notional6)} tUSDC` : ""}
              </button>
            )}
            <p className="help text-center text-xs">
              One step — collateral is pulled from your wallet and the position
              opens in a single transaction.
            </p>
          </div>
        )}

        {/* ---- current position ---- */}
        {hasPosition && position && posInfo && (
          <div className="space-y-4">
            <div
              className={`rounded-xl border p-4 ${
                posInfo.long
                  ? "border-long/30 bg-long/5"
                  : "border-short/30 bg-short/5"
              }`}
            >
              <div className="flex items-center justify-between">
                <span
                  className={`pill ${posInfo.long ? "bg-long/15 text-long" : "bg-short/15 text-short"}`}
                >
                  {posInfo.long ? "▲ LONG" : "▼ SHORT"}
                </span>
                <div className="text-right">
                  <span className="label">Unrealized PnL</span>
                  <div
                    className={`num text-lg font-bold ${
                      posInfo.pnlWad === undefined
                        ? "text-ink-300"
                        : posInfo.pnlWad >= 0n
                          ? "text-long"
                          : "text-short"
                    }`}
                  >
                    {posInfo.pnlWad === undefined
                      ? "—"
                      : `${posInfo.pnlWad >= 0n ? "+" : ""}${formatWadUsd(posInfo.pnlWad)}`}
                    {posInfo.pnlPct !== undefined && (
                      <span className="ml-1 text-xs">
                        ({posInfo.pnlPct >= 0 ? "+" : ""}
                        {(posInfo.pnlPct * 100).toFixed(1)}%)
                      </span>
                    )}
                  </div>
                </div>
              </div>
              <div className="mt-3 grid grid-cols-2 gap-y-2 text-[13px]">
                <SummaryRow
                  k="Size"
                  v={`${Number(formatUnits(posInfo.absSize, 18)).toLocaleString("en-US", { maximumFractionDigits: 3 })} units`}
                />
                <SummaryRow k="Entry" v={formatPrice(posInfo.entryPrice)} />
                <SummaryRow
                  k="Notional"
                  v={`${formatWadUsd(position.openNotional)}`}
                />
                <SummaryRow k="Margin" v={`${formatUsdc(position.margin)}`} />
              </div>
            </div>

            <button
              type="button"
              className="btn btn-primary btn-lg w-full"
              disabled={disabled}
              onClick={async () => {
                const ok = await send("Close position & withdraw", {
                  abi: marketAbi,
                  address: market,
                  functionName: "closeAndWithdraw",
                });
                if (ok) refresh();
              }}
            >
              Close &amp; withdraw
            </button>
            <p className="help text-center text-xs">
              Closes the position and returns all collateral to your wallet in
              one transaction.
            </p>

            <AddMarginRow
              market={market}
              vault={vault}
              free={acct.freeCollateral ?? 0n}
              disabled={disabled}
              onDone={refresh}
            />
          </div>
        )}

        {/* ---- advanced: manage free collateral ---- */}
        <div className="border-t border-ink-700/60 pt-3">
          <button
            type="button"
            className="flex w-full items-center justify-between text-xs font-semibold text-ink-400 hover:text-ink-200"
            onClick={() => setAdvanced((a) => !a)}
          >
            <span>Advanced · manage collateral</span>
            <span>{advanced ? "−" : "+"}</span>
          </button>
          {advanced && (
            <CollateralControls
              market={market}
              vault={vault}
              acct={acct}
              disabled={disabled}
              onDone={refresh}
            />
          )}
        </div>
      </div>
    </section>
  );
}

function SummaryRow({
  k,
  v,
  strong,
  muted,
}: {
  k: string;
  v: React.ReactNode;
  strong?: boolean;
  muted?: boolean;
}) {
  return (
    <div className="flex items-baseline justify-between">
      <span className={muted ? "text-ink-500" : "text-ink-400"}>{k}</span>
      <span
        className={`num ${strong ? "font-semibold text-ink-100" : muted ? "text-ink-300" : "text-ink-200"}`}
      >
        {v}
      </span>
    </div>
  );
}

/** Add margin to an open position (deposits the shortfall from the wallet if
 *  free collateral is short, then locks it). */
function AddMarginRow({
  market,
  vault,
  free,
  disabled,
  onDone,
}: {
  market: Address;
  vault: Address | undefined;
  free: bigint;
  disabled: boolean;
  onDone: () => void;
}) {
  const { send } = useTx();
  const [input, setInput] = useState("");
  const amt = parseUsdc(input);
  return (
    <div className="flex gap-2">
      <input
        className="input"
        placeholder="add margin (tUSDC)"
        inputMode="decimal"
        value={input}
        onChange={(e) => setInput(e.target.value)}
      />
      <button
        type="button"
        className="btn shrink-0"
        disabled={disabled || amt === null || amt === 0n}
        title="Tops up this position's margin (helps avoid liquidation)"
        onClick={async () => {
          if (amt === null) return;
          // deposit any shortfall first, then lock as margin
          if (amt > free) {
            const ok = await send(`Deposit ${formatUsdc(amt - free)} tUSDC`, {
              abi: marketAbi,
              address: market,
              functionName: "deposit",
              args: [amt - free],
            });
            if (!ok) return;
          }
          const ok2 = await send(`Add ${formatUsdc(amt)} tUSDC margin`, {
            abi: marketAbi,
            address: market,
            functionName: "addMargin",
            args: [amt],
          });
          if (ok2) {
            setInput("");
            onDone();
          }
        }}
      >
        Add margin
      </button>
    </div>
  );
}

/** Manual deposit / withdraw of free collateral (advanced). */
function CollateralControls({
  market,
  vault,
  acct,
  disabled,
  onDone,
}: {
  market: Address;
  vault: Address | undefined;
  acct: ReturnType<typeof useAccountMarket>;
  disabled: boolean;
  onDone: () => void;
}) {
  const { send } = useTx();
  const [dep, setDep] = useState("");
  const [wd, setWd] = useState("");
  const depAmt = parseUsdc(dep);
  const wdAmt = parseUsdc(wd);
  const needsApproval =
    depAmt !== null && depAmt > 0n && (acct.vaultAllowance ?? 0n) < depAmt;

  return (
    <div className="mt-3 space-y-2">
      <div className="flex gap-2">
        <input
          className="input"
          placeholder="deposit tUSDC"
          inputMode="decimal"
          value={dep}
          onChange={(e) => setDep(e.target.value)}
        />
        {needsApproval ? (
          <button
            type="button"
            className="btn shrink-0"
            disabled={disabled || depAmt === null}
            onClick={async () => {
              if (!vault || !deployment.usdc) return;
              const ok = await send("Approve tUSDC", {
                abi: mockUsdcAbi,
                address: deployment.usdc,
                functionName: "approve",
                args: [vault, maxUint256],
              });
              if (ok) onDone();
            }}
          >
            Approve
          </button>
        ) : (
          <button
            type="button"
            className="btn shrink-0"
            disabled={disabled || depAmt === null || depAmt === 0n}
            onClick={async () => {
              if (depAmt === null) return;
              const ok = await send(`Deposit ${formatUsdc(depAmt)} tUSDC`, {
                abi: marketAbi,
                address: market,
                functionName: "deposit",
                args: [depAmt],
              });
              if (ok) {
                setDep("");
                onDone();
              }
            }}
          >
            Deposit
          </button>
        )}
      </div>
      <div className="flex gap-2">
        <input
          className="input"
          placeholder="withdraw tUSDC"
          inputMode="decimal"
          value={wd}
          onChange={(e) => setWd(e.target.value)}
        />
        <button
          type="button"
          className="btn shrink-0"
          disabled={disabled || wdAmt === null || wdAmt === 0n}
          onClick={async () => {
            if (wdAmt === null) return;
            const ok = await send(`Withdraw ${formatUsdc(wdAmt)} tUSDC`, {
              abi: marketAbi,
              address: market,
              functionName: "withdraw",
              args: [wdAmt],
            });
            if (ok) {
              setWd("");
              onDone();
            }
          }}
        >
          Withdraw
        </button>
      </div>
    </div>
  );
}
