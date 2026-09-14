import type { Address } from "viem";

/** Market.Challenge struct as returned by getCurrentChallenge(). */
export interface ChallengeStruct {
  challenger: Address;
  claimWad: bigint;
  priceAtFile: bigint;
  bond: bigint;
  filedAt: bigint;
  disputeCutoff: bigint;
  isGenesis: boolean;
  /** 0 = None, 1 = Open, 2 = Disputed */
  phase: number;
  disputer: Address;
  voteId: bigint;
}

/** Vault.Position struct as returned by positions(trader). */
export interface PositionStruct {
  /** Signed base size, 18-dec wad. > 0 long, < 0 short. */
  baseSize: bigint;
  /** Entry notional, 18-dec wad. */
  openNotional: bigint;
  /** Locked margin, USDC 6-dec. */
  margin: bigint;
}

/** ValidatorVoting.getRound(voteId) positional tuple, decoded. */
export interface VoteRound {
  voteId: bigint;
  market: Address;
  challengeId: bigint;
  claimWad: bigint;
  filedAt: bigint;
  commitDeadline: bigint;
  revealDeadline: bigint;
  finalized: boolean;
  medianWad: bigint;
  commitCount: bigint;
  revealCount: bigint;
}

export type GetRoundTuple = readonly [
  Address, // market
  bigint, // challengeId
  bigint, // claimWad
  bigint, // filedAt
  bigint, // commitDeadline
  bigint, // revealDeadline
  boolean, // finalized
  bigint, // medianWad
  bigint, // commitCount
  bigint, // revealCount
];

export function decodeRound(voteId: bigint, t: GetRoundTuple): VoteRound {
  return {
    voteId,
    market: t[0],
    challengeId: t[1],
    claimWad: t[2],
    filedAt: t[3],
    commitDeadline: t[4],
    revealDeadline: t[5],
    finalized: t[6],
    medianWad: t[7],
    commitCount: t[8],
    revealCount: t[9],
  };
}

/** Market.challengeResults(id) positional tuple, decoded. */
export interface ChallengeResult {
  id: bigint;
  resolved: boolean;
  wasDisputed: boolean;
  challengerWon: boolean;
  resolvedPriceWad: bigint;
  payout: bigint;
}

/** DisputePool.roundInfo(id) positional tuple, decoded. */
export interface PoolRound {
  total: bigint;
  bond: bigint;
  activated: boolean;
  rewardRemaining: bigint;
  unclaimedDeposits: bigint;
}

export const CHALLENGE_PHASE = { NONE: 0, OPEN: 1, DISPUTED: 2 } as const;
export const MARKET_STATUS = { GENESIS: 0, LIVE: 1 } as const;
