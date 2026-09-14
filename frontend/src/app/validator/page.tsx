"use client";

import { useQuery } from "@tanstack/react-query";
import { useEffect, useMemo, useState } from "react";
import {
  encodeAbiParameters,
  formatUnits,
  isAddress,
  keccak256,
  parseAbiParameters,
  zeroAddress,
  type ContractFunctionParameters,
  type Hex,
} from "viem";
import { useAccount, useReadContract, useReadContracts } from "wagmi";
import { marketAbi, validatorVotingAbi } from "@/abis";
import { Countdown } from "@/components/Countdown";
import { useCountdown } from "@/hooks/useCountdown";
import { useTx } from "@/hooks/useTx";
import { apiGet, normalizeList } from "@/lib/api";
import { deployment } from "@/lib/deployment";
import {
  formatPrice,
  parseWad,
  shortAddress,
} from "@/lib/format";
import {
  decodeRound,
  type ChallengeStruct,
  type GetRoundTuple,
  type VoteRound,
} from "@/lib/types";
import { loadCommit, randomSalt, saveCommit } from "@/lib/voteStore";

const MAX_ROUNDS = 20;

export default function ValidatorPage() {
  const { address: account } = useAccount();

  // Preferred source: backend /validator/pending. Fallback: enumerate
  // recent round ids from the chain via roundCount().
  const pendingQuery = useQuery({
    queryKey: ["validator-pending"],
    queryFn: () => apiGet<unknown>("/validator/pending"),
    refetchInterval: 15_000,
  });

  const roundCountQuery = useReadContract({
    abi: validatorVotingAbi,
    address: deployment.voting,
    functionName: "roundCount",
    query: { enabled: deployment.deployed, refetchInterval: 15_000 },
  });

  const candidateIds = useMemo<bigint[]>(() => {
    // Backend ids, if it answered with anything usable.
    if (pendingQuery.data !== null && pendingQuery.data !== undefined) {
      const rows = normalizeList(pendingQuery.data);
      const ids = rows
        .map((r) => r.voteId ?? r.vote_id ?? r.id ?? r.roundId)
        .filter((v) => v !== undefined && v !== null)
        .map((v) => {
          try {
            return BigInt(String(v));
          } catch {
            return null;
          }
        })
        .filter((v): v is bigint => v !== null);
      if (ids.length > 0) return ids.slice(0, MAX_ROUNDS);
    }
    // Chain fallback: newest first, ids 0..count inclusive to be robust to
    // 0- or 1-based numbering (empty slots decode to the zero market and
    // are filtered below).
    const count = Number(roundCountQuery.data ?? 0n);
    if (count <= 0) return [];
    const start = Math.max(0, count - MAX_ROUNDS);
    const out: bigint[] = [];
    for (let i = count; i >= start; i--) out.push(BigInt(i));
    return out;
  }, [pendingQuery.data, roundCountQuery.data]);

  const roundReads = useReadContracts({
    contracts: candidateIds.map(
      (id) =>
        ({
          abi: validatorVotingAbi,
          address: deployment.voting,
          functionName: "getRound",
          args: [id],
        }) as const,
    ),
    allowFailure: true,
    query: {
      enabled: deployment.deployed && candidateIds.length > 0,
      refetchInterval: 8_000,
    },
  });

  const rounds = useMemo<VoteRound[]>(() => {
    const out: VoteRound[] = [];
    candidateIds.forEach((id, i) => {
      const t = roundReads.data?.[i]?.result as GetRoundTuple | undefined;
      if (!t || !isAddress(t[0]) || t[0] === zeroAddress) return;
      out.push(decodeRound(id, t));
    });
    return out;
  }, [candidateIds, roundReads.data]);

  return (
    <div className="space-y-5">
      <div>
        <h1 className="text-xl font-bold">Validator dashboard</h1>
        <p className="mt-0.5 text-sm text-ink-400">
          Blind commit–reveal voting on disputed prices. Commit what you
          believe the fair price was at filing time; reveal it once commits
          close.
        </p>
      </div>

      {!deployment.deployed ? (
        <div className="surface-pad text-sm text-ink-300">
          Voting is disabled until the contracts are deployed to Base Sepolia.
        </div>
      ) : !account ? (
        <div className="surface-pad text-sm text-ink-300">
          Connect your validator wallet to commit and reveal votes.
        </div>
      ) : null}

      {deployment.deployed && (
        <>
          {pendingQuery.data === null && (
            <p className="text-xs text-ink-500">
              Aequus API offline — listing recent vote rounds straight from the
              chain.
            </p>
          )}
          {rounds.length === 0 ? (
            <div className="surface-pad text-sm text-ink-400">
              {roundReads.isLoading || roundCountQuery.isLoading
                ? "Loading vote rounds…"
                : "No vote rounds yet — disputes create them."}
            </div>
          ) : (
            <div className="grid gap-5 lg:grid-cols-2">
              {rounds.map((r) => (
                <RoundCard key={r.voteId.toString()} round={r} />
              ))}
            </div>
          )}
        </>
      )}
    </div>
  );
}

/* ------------------------------------------------------------------ */

function RoundCard({ round }: { round: VoteRound }) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();
  const { now } = useCountdown(undefined);

  const contracts: ContractFunctionParameters[] = [
    { abi: marketAbi, address: round.market, functionName: "assetName" },
    {
      abi: marketAbi,
      address: round.market,
      functionName: "getCurrentChallenge",
    },
  ];
  if (account && deployment.voting) {
    contracts.push(
      {
        abi: validatorVotingAbi,
        address: deployment.voting,
        functionName: "commitments",
        args: [round.voteId, account],
      },
      {
        abi: validatorVotingAbi,
        address: deployment.voting,
        functionName: "reveals",
        args: [round.voteId, account],
      },
    );
  }
  const reads = useReadContracts({
    contracts,
    allowFailure: true,
    query: { enabled: deployment.deployed, refetchInterval: 8_000 },
  });

  const assetName = reads.data?.[0]?.result as string | undefined;
  const challenge = reads.data?.[1]?.result as ChallengeStruct | undefined;
  const myCommitment = account
    ? (reads.data?.[2]?.result as Hex | undefined)
    : undefined;
  const myReveal = account
    ? (reads.data?.[3]?.result as readonly [bigint, bigint] | undefined)
    : undefined;

  const priceAtFile =
    challenge && challenge.voteId === round.voteId
      ? challenge.priceAtFile
      : undefined;

  const hasCommitted =
    myCommitment !== undefined &&
    myCommitment !==
      "0x0000000000000000000000000000000000000000000000000000000000000000";
  const hasRevealed = myReveal !== undefined && myReveal[0] > 0n;

  const commitOpen = !round.finalized && now < Number(round.commitDeadline);
  const revealOpen =
    !round.finalized &&
    now >= Number(round.commitDeadline) &&
    now < Number(round.revealDeadline);
  const canFinalize =
    !round.finalized &&
    (now >= Number(round.revealDeadline) ||
      (now >= Number(round.commitDeadline) &&
        round.commitCount > 0n &&
        round.revealCount >= round.commitCount));

  const phaseLabel = round.finalized
    ? "finalized"
    : commitOpen
      ? "commit open"
      : revealOpen
        ? "reveal open"
        : "awaiting finalize";

  return (
    <section className="surface-pad space-y-3 text-sm">
      <div className="flex items-start justify-between gap-3">
        <div>
          <h2 className="font-bold text-ink-100">
            {assetName ?? shortAddress(round.market)}
          </h2>
          <p className="num text-xs text-ink-500">
            vote #{round.voteId.toString()} · challenge #
            {round.challengeId.toString()} · {shortAddress(round.market)}
          </p>
        </div>
        <span
          className={`whitespace-nowrap rounded-full border px-2 py-0.5 text-[11px] font-semibold uppercase tracking-wide ${
            round.finalized
              ? "border-long/50 bg-long/10 text-long"
              : commitOpen
                ? "border-accent/50 bg-accent/10 text-accent"
                : revealOpen
                  ? "border-warn/50 bg-warn/10 text-warn"
                  : "border-ink-500 bg-ink-800 text-ink-300"
          }`}
        >
          {phaseLabel}
        </span>
      </div>

      <div className="space-y-1.5">
        <Row k="Challenger's claim" v={formatPrice(round.claimWad)} />
        <Row
          k="Reference price at file"
          v={priceAtFile !== undefined ? formatPrice(priceAtFile) : "—"}
        />
        <Row
          k="Commit window"
          v={<Countdown target={round.commitDeadline} expiredLabel="closed" />}
        />
        <Row
          k="Reveal window"
          v={<Countdown target={round.revealDeadline} expiredLabel="closed" />}
        />
        <Row
          k="Commits / reveals"
          v={`${round.commitCount.toString()} / ${round.revealCount.toString()}`}
        />
        {round.finalized && (
          <Row
            k="Median (final)"
            v={
              <span className="text-long">{formatPrice(round.medianWad)}</span>
            }
          />
        )}
      </div>

      {commitOpen &&
        (hasCommitted ? (
          <p className="rounded-md border border-long/40 bg-long/10 px-2.5 py-1.5 text-xs text-long">
            Committed. Come back after the commit window closes to reveal —
            your salt is saved in this browser.
          </p>
        ) : (
          <CommitForm round={round} onDone={() => void reads.refetch()} />
        ))}

      {revealOpen &&
        (hasRevealed ? (
          <p className="rounded-md border border-long/40 bg-long/10 px-2.5 py-1.5 text-xs text-long">
            Revealed: {formatPrice(myReveal?.[0])}. Waiting on other validators
            or the window.
          </p>
        ) : hasCommitted ? (
          <RevealForm round={round} onDone={() => void reads.refetch()} />
        ) : (
          <p className="text-xs text-ink-400">
            You didn&apos;t commit in this round.
          </p>
        ))}

      {canFinalize && (
        <button
          type="button"
          className="btn btn-primary w-full"
          disabled={busy || !deployment.voting}
          onClick={async () => {
            if (!deployment.voting) return;
            const ok = await send(`Finalize vote #${round.voteId}`, {
              abi: validatorVotingAbi,
              address: deployment.voting,
              functionName: "finalize",
              args: [round.voteId],
            });
            if (ok) void reads.refetch();
          }}
        >
          Finalize round
        </button>
      )}
    </section>
  );
}

/* ------------------------------------------------------------------ */

function CommitForm({
  round,
  onDone,
}: {
  round: VoteRound;
  onDone: () => void;
}) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();
  const [priceInput, setPriceInput] = useState("");
  const [salt] = useState<Hex>(() => randomSalt());

  const priceWad = parseWad(priceInput);
  const valid = priceWad !== null && priceWad > 0n;

  return (
    <div className="space-y-2 border-t border-ink-700 pt-3">
      <span className="label">Commit your vote</span>
      <input
        className="input"
        placeholder="fair price at filing time"
        inputMode="decimal"
        value={priceInput}
        onChange={(e) => setPriceInput(e.target.value)}
      />
      <div className="rounded-md border border-warn/40 bg-warn/10 px-2.5 py-1.5 text-xs text-warn">
        <p className="font-semibold">Your salt (auto-generated):</p>
        <p className="num mt-0.5 break-all">{salt}</p>
        <p className="mt-1">
          The salt is stored in this browser&apos;s localStorage and{" "}
          <strong>
            must survive until you reveal — without it your commit is
            unrevealable and forfeits.
          </strong>{" "}
          Copy it somewhere safe if you might switch browsers.
        </p>
      </div>
      <button
        type="button"
        className="btn btn-primary w-full"
        disabled={busy || !valid || !account || !deployment.voting}
        onClick={async () => {
          if (!account || !deployment.voting || priceWad === null) return;
          // Persist the salt BEFORE sending anything.
          saveCommit(account, round.voteId, priceWad, salt);
          const commitment = keccak256(
            encodeAbiParameters(
              parseAbiParameters("uint256, uint256, bytes32, address"),
              [round.voteId, priceWad, salt, account],
            ),
          );
          const ok = await send(`Commit vote #${round.voteId}`, {
            abi: validatorVotingAbi,
            address: deployment.voting,
            functionName: "commit",
            args: [round.voteId, commitment],
          });
          if (ok) onDone();
        }}
      >
        Commit {valid ? formatPrice(priceWad) : "vote"} (blind)
      </button>
    </div>
  );
}

function RevealForm({
  round,
  onDone,
}: {
  round: VoteRound;
  onDone: () => void;
}) {
  const { address: account } = useAccount();
  const { send, busy } = useTx();
  const [priceInput, setPriceInput] = useState("");
  const [saltInput, setSaltInput] = useState("");
  const [restored, setRestored] = useState(false);

  useEffect(() => {
    if (!account) return;
    const stored = loadCommit(account, round.voteId);
    if (stored) {
      // priceWad is stored as a raw wad string; render it as an exact decimal.
      try {
        setPriceInput(formatUnits(BigInt(stored.priceWad), 18));
      } catch {
        setPriceInput(stored.priceWad);
      }
      setSaltInput(stored.salt);
      setRestored(true);
    }
  }, [account, round.voteId]);

  const priceWad = parseWad(priceInput);
  const saltOk = /^0x[0-9a-fA-F]{64}$/.test(saltInput.trim());
  const valid = priceWad !== null && priceWad > 0n && saltOk;

  return (
    <div className="space-y-2 border-t border-ink-700 pt-3">
      <span className="label">Reveal your vote</span>
      {restored ? (
        <p className="text-xs text-long">
          Restored your committed price and salt from this browser.
        </p>
      ) : (
        <p className="text-xs text-warn">
          No saved salt found in this browser — enter the exact price and salt
          you committed with.
        </p>
      )}
      <input
        className="input"
        placeholder="committed price"
        inputMode="decimal"
        value={priceInput}
        onChange={(e) => setPriceInput(e.target.value)}
      />
      <input
        className="input"
        placeholder="salt (0x… 32 bytes)"
        value={saltInput}
        onChange={(e) => setSaltInput(e.target.value)}
      />
      <button
        type="button"
        className="btn btn-primary w-full"
        disabled={busy || !valid || !deployment.voting}
        onClick={async () => {
          if (!deployment.voting || priceWad === null || !saltOk) return;
          const ok = await send(`Reveal vote #${round.voteId}`, {
            abi: validatorVotingAbi,
            address: deployment.voting,
            functionName: "reveal",
            args: [round.voteId, priceWad, saltInput.trim() as Hex],
          });
          if (ok) onDone();
        }}
      >
        Reveal vote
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
