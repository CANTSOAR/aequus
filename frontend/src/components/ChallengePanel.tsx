"use client";

import { useState } from "react";
import type { Address } from "viem";
import { useAccount, useReadContract, useReadContracts } from "wagmi";
import {
  disputePoolAbi,
  marketAbi,
  mockUsdcAbi,
  validatorVotingAbi,
} from "@/abis";
import { Countdown } from "@/components/Countdown";
import { useCountdown } from "@/hooks/useCountdown";
import { useTx } from "@/hooks/useTx";
import { deployment } from "@/lib/deployment";
import { revertName } from "@/lib/errors";
import {
  formatPrice,
  formatTimestamp,
  formatUsdc,
  parseUsdc,
  parseWad,
  shortAddress,
} from "@/lib/format";
import {
  CHALLENGE_PHASE,
  decodeRound,
  type ChallengeStruct,
  type GetRoundTuple,
  type PoolRound,
} from "@/lib/types";

interface Props {
  market: Address;
  vault: Address | undefined;
  disputePool: Address | undefined;
  challengeId: bigint | undefined;
  challenge: ChallengeStruct | undefined;
  markPrice: bigint | undefined;
  onChanged: () => void;
}

export function ChallengePanel(props: Props) {
  const phase = Number(props.challenge?.phase ?? 0);
  const tag =
    phase === CHALLENGE_PHASE.OPEN
      ? { label: "Open", cls: "bg-accent/15 text-accent" }
      : phase === CHALLENGE_PHASE.DISPUTED
        ? { label: "Disputed", cls: "bg-short/15 text-short" }
        : { label: "None active", cls: "bg-ink-800 text-ink-400" };
  return (
    <section id="challenge" className="panel scroll-mt-20">
      <div className="panel-head">
        <h2 className="panel-title">Price challenge</h2>
        <span className={`pill ${tag.cls}`}>{tag.label}</span>
      </div>
      <div className="panel-body">
        {phase === CHALLENGE_PHASE.OPEN && <OpenChallenge {...props} />}
        {phase === CHALLENGE_PHASE.DISPUTED && <DisputedChallenge {...props} />}
        {phase === CHALLENGE_PHASE.NONE && <FileChallengeForm {...props} />}
      </div>
    </section>
  );
}

/* ------------------------------------------------------------------ */
/* phase 0 — no challenge: file one                                    */
/* ------------------------------------------------------------------ */

function FileChallengeForm({ market, vault, markPrice, onChanged }: Props) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();
  const [claimInput, setClaimInput] = useState("");
  const claimWad = parseWad(claimInput);
  const validClaim = claimWad !== null && claimWad > 0n;

  // Simulate requiredBond — reverts with DivergenceTooSmall inside 5% of TWAP.
  const bondQuery = useReadContract({
    abi: marketAbi,
    address: market,
    functionName: "requiredBond",
    args: validClaim ? [claimWad] : undefined,
    query: {
      enabled: deployment.deployed && validClaim,
      retry: false,
      refetchInterval: 10_000,
    },
  });
  const bond = bondQuery.data;
  const bondError = bondQuery.error
    ? revertName(bondQuery.error) === "DivergenceTooSmall"
      ? "That claim is within 5% of the market's time-weighted price — too close to challenge. Pick a price that diverges more."
      : "Couldn't quote a bond for that claim."
    : null;

  const allowance = useReadContract({
    abi: mockUsdcAbi,
    address: deployment.usdc,
    functionName: "allowance",
    args: account && vault ? [account, vault] : undefined,
    query: {
      enabled: deployment.deployed && Boolean(account && vault),
      refetchInterval: 8_000,
    },
  });
  const needsApproval =
    bond !== undefined && bond > 0n && (allowance.data ?? 0n) < bond;

  const disabled = !deployment.deployed || !account || busy;

  return (
    <div className="space-y-3 text-sm">
      <p className="text-ink-400">
        Think the mark price ({formatPrice(markPrice)}) is significantly wrong?
        File a challenge with the price you believe is right. You lock a bond —
        if nobody disputes within the window, the market snaps to your price
        and your bond comes back with a reward. If a dispute proves you wrong,
        you forfeit it.
      </p>
      <div>
        <span className="label">Claimed fair price</span>
        <input
          className="input mt-1"
          placeholder="e.g. 123.45"
          inputMode="decimal"
          value={claimInput}
          onChange={(e) => setClaimInput(e.target.value)}
        />
      </div>
      {validClaim && (
        <div className="rounded-md border border-ink-700 bg-ink-850 px-3 py-2">
          {bondError ? (
            <p className="text-xs text-warn">{bondError}</p>
          ) : (
            <div className="flex items-baseline justify-between text-xs">
              <span className="text-ink-400">Required bond</span>
              <span className="num text-ink-100">
                {bond !== undefined
                  ? `${formatUsdc(bond)} tUSDC`
                  : bondQuery.isLoading
                    ? "quoting…"
                    : "—"}
              </span>
            </div>
          )}
        </div>
      )}
      {needsApproval ? (
        <button
          type="button"
          className="btn w-full"
          disabled={disabled || bond === undefined}
          onClick={async () => {
            if (!vault || !deployment.usdc || bond === undefined) return;
            const ok = await send(`Approve ${formatUsdc(bond)} tUSDC bond`, {
              abi: mockUsdcAbi,
              address: deployment.usdc,
              functionName: "approve",
              args: [vault, bond],
            });
            if (ok) void allowance.refetch();
          }}
        >
          1. Approve bond ({bond !== undefined ? formatUsdc(bond) : "…"} tUSDC)
        </button>
      ) : (
        <button
          type="button"
          className="btn btn-primary w-full"
          disabled={
            disabled || !validClaim || bond === undefined || Boolean(bondError)
          }
          onClick={async () => {
            if (claimWad === null) return;
            const ok = await send(
              `File challenge @ ${formatPrice(claimWad)}`,
              {
                abi: marketAbi,
                address: market,
                functionName: "fileChallenge",
                args: [claimWad],
              },
            );
            if (ok) {
              setClaimInput("");
              onChanged();
            }
          }}
        >
          File challenge
        </button>
      )}
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* phase 1 — open: dispute it, fund the pool, or resolve after cutoff  */
/* ------------------------------------------------------------------ */

function OpenChallenge({
  market,
  vault,
  disputePool,
  challengeId,
  challenge,
  onChanged,
}: Props) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();
  const { expired } = useCountdown(
    challenge ? Number(challenge.disputeCutoff) : undefined,
  );
  const [poolInput, setPoolInput] = useState("");
  const poolAmt = parseUsdc(poolInput);

  const poolReads = useReadContracts({
    contracts:
      disputePool && challengeId !== undefined
        ? [
            {
              abi: disputePoolAbi,
              address: disputePool,
              functionName: "roundInfo",
              args: [challengeId],
            } as const,
            ...(account
              ? [
                  {
                    abi: disputePoolAbi,
                    address: disputePool,
                    functionName: "depositsOf",
                    args: [challengeId, account],
                  } as const,
                  {
                    abi: mockUsdcAbi,
                    address: deployment.usdc,
                    functionName: "allowance",
                    args: [account, disputePool],
                  } as const,
                  {
                    abi: mockUsdcAbi,
                    address: deployment.usdc,
                    functionName: "allowance",
                    args: [account, vault ?? disputePool],
                  } as const,
                ]
              : []),
          ]
        : [],
    allowFailure: true,
    query: {
      enabled:
        deployment.deployed && Boolean(disputePool) && challengeId !== undefined,
      refetchInterval: 5_000,
    },
  });

  const roundTuple = poolReads.data?.[0]?.result as
    | readonly [bigint, bigint, boolean, bigint, bigint]
    | undefined;
  const round: PoolRound | undefined = roundTuple
    ? {
        total: roundTuple[0],
        bond: roundTuple[1],
        activated: roundTuple[2],
        rewardRemaining: roundTuple[3],
        unclaimedDeposits: roundTuple[4],
      }
    : undefined;
  const myDeposit = poolReads.data?.[1]?.result as bigint | undefined;
  const poolAllowance = poolReads.data?.[2]?.result as bigint | undefined;
  const vaultAllowance = poolReads.data?.[3]?.result as bigint | undefined;

  if (!challenge) return null;

  const bond = challenge.bond;
  const poolTarget = round?.bond ?? bond;
  const poolTotal = round?.total ?? 0n;
  const poolPct =
    poolTarget > 0n ? Number((poolTotal * 10_000n) / poolTarget) / 100 : 0;
  const poolFull = poolTarget > 0n && poolTotal >= poolTarget;

  const needsPoolApproval =
    poolAmt !== null && poolAmt > 0n && (poolAllowance ?? 0n) < poolAmt;
  const needsVaultApproval = (vaultAllowance ?? 0n) < bond;
  const disabled = !deployment.deployed || !account || busy;

  const refresh = () => {
    void poolReads.refetch();
    onChanged();
  };

  return (
    <div className="space-y-4 text-sm">
      <div className="rounded-md border border-accent/40 bg-accent/10 px-3 py-2 text-xs text-accent">
        {challenge.isGenesis
          ? "Genesis challenge — the creator's proposed starting price stands unless disputed before the cutoff."
          : "This market's price has been challenged. Anyone can dispute by matching the bond before the cutoff."}
      </div>
      <div className="space-y-1.5">
        <Row k="Challenger" v={shortAddress(challenge.challenger)} />
        <Row k="Claimed price" v={formatPrice(challenge.claimWad)} />
        <Row k="Price when filed" v={formatPrice(challenge.priceAtFile)} />
        <Row k="Bond" v={`${formatUsdc(bond)} tUSDC`} />
        <Row k="Filed" v={formatTimestamp(challenge.filedAt)} />
        <Row
          k="Dispute cutoff"
          v={
            <Countdown
              target={challenge.disputeCutoff}
              expiredLabel="window closed"
            />
          }
        />
      </div>

      {!expired ? (
        <>
          {/* dispute pool */}
          <div className="space-y-2 border-t border-ink-700 pt-3">
            <div className="flex items-baseline justify-between">
              <span className="label">Dispute pool</span>
              <span className="num text-xs text-ink-300">
                {formatUsdc(poolTotal)} / {formatUsdc(poolTarget)} tUSDC
              </span>
            </div>
            <div className="h-2 overflow-hidden rounded-full bg-ink-800">
              <div
                className={`h-full rounded-full transition-all ${poolFull ? "bg-long" : "bg-accent"}`}
                style={{ width: `${Math.min(100, poolPct)}%` }}
              />
            </div>
            <p className="text-xs text-ink-400">
              Fund the dispute collectively — winners split the forfeited bond
              in proportion to their deposits.
              {myDeposit !== undefined && myDeposit > 0n && (
                <>
                  {" "}
                  Your deposit:{" "}
                  <span className="num text-ink-200">
                    {formatUsdc(myDeposit)} tUSDC
                  </span>
                  .
                </>
              )}
            </p>
            {!round?.activated && (
              <div className="flex gap-2">
                <input
                  className="input"
                  placeholder="deposit to pool (tUSDC)"
                  inputMode="decimal"
                  value={poolInput}
                  onChange={(e) => setPoolInput(e.target.value)}
                />
                {needsPoolApproval ? (
                  <button
                    type="button"
                    className="btn shrink-0"
                    disabled={disabled || poolAmt === null || poolAmt === 0n}
                    onClick={async () => {
                      if (!disputePool || !deployment.usdc || poolAmt === null)
                        return;
                      const ok = await send(
                        `Approve ${formatUsdc(poolAmt)} tUSDC for pool`,
                        {
                          abi: mockUsdcAbi,
                          address: deployment.usdc,
                          functionName: "approve",
                          args: [disputePool, poolAmt],
                        },
                      );
                      if (ok) refresh();
                    }}
                  >
                    1. Approve
                  </button>
                ) : (
                  <button
                    type="button"
                    className="btn shrink-0"
                    disabled={
                      disabled ||
                      !disputePool ||
                      poolAmt === null ||
                      poolAmt === 0n
                    }
                    onClick={async () => {
                      if (!disputePool || poolAmt === null) return;
                      const ok = await send(
                        `Pool deposit ${formatUsdc(poolAmt)} tUSDC`,
                        {
                          abi: disputePoolAbi,
                          address: disputePool,
                          functionName: "deposit",
                          args: [poolAmt],
                        },
                      );
                      if (ok) {
                        setPoolInput("");
                        refresh();
                      }
                    }}
                  >
                    Deposit
                  </button>
                )}
              </div>
            )}
            {poolFull && !round?.activated && (
              <button
                type="button"
                className="btn btn-primary w-full"
                disabled={disabled || !disputePool}
                onClick={async () => {
                  if (!disputePool) return;
                  const ok = await send("Activate dispute pool", {
                    abi: disputePoolAbi,
                    address: disputePool,
                    functionName: "activate",
                  });
                  if (ok) refresh();
                }}
              >
                Activate pool — file the dispute
              </button>
            )}
            {round?.activated && (
              <p className="text-xs text-long">
                Pool activated — the dispute has been filed.
              </p>
            )}
          </div>

          {/* direct dispute */}
          <div className="space-y-2 border-t border-ink-700 pt-3">
            <span className="label">Or dispute directly</span>
            <p className="text-xs text-ink-400">
              Match the {formatUsdc(bond)} tUSDC bond yourself and send it to a
              validator vote.
            </p>
            {needsVaultApproval ? (
              <button
                type="button"
                className="btn w-full"
                disabled={disabled || !vault}
                onClick={async () => {
                  if (!vault || !deployment.usdc) return;
                  const ok = await send(
                    `Approve ${formatUsdc(bond)} tUSDC bond`,
                    {
                      abi: mockUsdcAbi,
                      address: deployment.usdc,
                      functionName: "approve",
                      args: [vault, bond],
                    },
                  );
                  if (ok) refresh();
                }}
              >
                1. Approve bond ({formatUsdc(bond)} tUSDC)
              </button>
            ) : (
              <button
                type="button"
                className="btn btn-short w-full"
                disabled={disabled}
                onClick={async () => {
                  const ok = await send("Match dispute", {
                    abi: marketAbi,
                    address: market,
                    functionName: "matchDispute",
                  });
                  if (ok) refresh();
                }}
              >
                Match dispute ({formatUsdc(bond)} tUSDC)
              </button>
            )}
          </div>
        </>
      ) : (
        <div className="space-y-2 border-t border-ink-700 pt-3">
          <p className="text-xs text-ink-400">
            The dispute window closed with no dispute — anyone can now resolve
            the challenge and snap the market to the claimed price.
          </p>
          <button
            type="button"
            className="btn btn-primary w-full"
            disabled={!deployment.deployed || busy}
            onClick={async () => {
              const ok = await send("Resolve undisputed challenge", {
                abi: marketAbi,
                address: market,
                functionName: "resolveUndisputed",
              });
              if (ok) refresh();
            }}
          >
            Resolve undisputed → snap to {formatPrice(challenge.claimWad)}
          </button>
        </div>
      )}
    </div>
  );
}

/* ------------------------------------------------------------------ */
/* phase 2 — disputed: validator vote in progress                      */
/* ------------------------------------------------------------------ */

function DisputedChallenge({ market, challenge, onChanged }: Props) {
  const { send, busy } = useTx();
  const voteId = challenge?.voteId;

  const voteReads = useReadContracts({
    contracts:
      voteId !== undefined && deployment.voting
        ? [
            {
              abi: validatorVotingAbi,
              address: deployment.voting,
              functionName: "getRound",
              args: [voteId],
            } as const,
            {
              abi: validatorVotingAbi,
              address: deployment.voting,
              functionName: "effectiveAt",
              args: [voteId],
            } as const,
          ]
        : [],
    allowFailure: true,
    query: {
      enabled: deployment.deployed && voteId !== undefined,
      refetchInterval: 5_000,
    },
  });

  const roundTuple = voteReads.data?.[0]?.result as GetRoundTuple | undefined;
  const round =
    roundTuple && voteId !== undefined
      ? decodeRound(voteId, roundTuple)
      : undefined;
  const effectiveAt = voteReads.data?.[1]?.result as bigint | undefined;

  const { now } = useCountdown(undefined);
  if (!challenge) return null;

  const commitOpen = round && now < Number(round.commitDeadline);
  const revealOpen =
    round &&
    !commitOpen &&
    now < Number(round.revealDeadline) &&
    !round.finalized;
  const effective =
    round?.finalized && effectiveAt !== undefined && now >= Number(effectiveAt);

  return (
    <div className="space-y-4 text-sm">
      <div className="rounded-md border border-short/40 bg-short/10 px-3 py-2 text-xs text-short">
        Disputed — validators are voting (blind commit-reveal) on the fair
        price at the moment the challenge was filed.
      </div>
      <div className="space-y-1.5">
        <Row k="Challenger" v={shortAddress(challenge.challenger)} />
        <Row k="Claimed price" v={formatPrice(challenge.claimWad)} />
        <Row k="Price when filed" v={formatPrice(challenge.priceAtFile)} />
        <Row k="Bond (each side)" v={`${formatUsdc(challenge.bond)} tUSDC`} />
        <Row k="Disputer" v={shortAddress(challenge.disputer)} />
        <Row k="Vote round" v={`#${challenge.voteId.toString()}`} />
      </div>
      {round ? (
        <div className="space-y-1.5 border-t border-ink-700 pt-3">
          <Row
            k="Commit window"
            v={
              <Countdown target={round.commitDeadline} expiredLabel="closed" />
            }
          />
          <Row
            k="Reveal window"
            v={
              <Countdown target={round.revealDeadline} expiredLabel="closed" />
            }
          />
          <Row
            k="Commits / reveals"
            v={`${round.commitCount.toString()} / ${round.revealCount.toString()}`}
          />
          {round.finalized && (
            <>
              <Row
                k="Median (final)"
                v={
                  <span className="text-long">
                    {formatPrice(round.medianWad)}
                  </span>
                }
              />
              {effectiveAt !== undefined && (
                <Row
                  k="Effective in"
                  v={<Countdown target={effectiveAt} expiredLabel="now" />}
                />
              )}
            </>
          )}
        </div>
      ) : (
        <p className="text-xs text-ink-400">Loading vote round…</p>
      )}
      <p className="text-xs text-ink-400">
        {commitOpen
          ? "Validators are committing blind votes."
          : revealOpen
            ? "Validators are revealing their votes."
            : round?.finalized
              ? "Vote finalized — once the buffer passes, anyone can apply the result."
              : "Waiting for the round to be finalized (see the validator page)."}
      </p>
      <button
        type="button"
        className="btn btn-primary w-full"
        disabled={!deployment.deployed || busy || !effective}
        title={
          !round?.finalized
            ? "The vote hasn't been finalized yet"
            : !effective
              ? "The post-vote buffer hasn't passed yet"
              : undefined
        }
        onClick={async () => {
          const ok = await send("Resolve with vote result", {
            abi: marketAbi,
            address: market,
            functionName: "resolveWithVote",
          });
          if (ok) onChanged();
        }}
      >
        Resolve with vote
      </button>
    </div>
  );
}

function Row({ k, v }: { k: string; v: React.ReactNode }) {
  return (
    <div className="flex items-baseline justify-between">
      <span className="text-ink-400">{k}</span>
      <span className="num text-ink-100">{v}</span>
    </div>
  );
}
