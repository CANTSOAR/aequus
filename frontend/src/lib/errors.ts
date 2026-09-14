import {
  BaseError,
  ContractFunctionRevertedError,
  UserRejectedRequestError,
  decodeErrorResult,
} from "viem";
import {
  disputePoolAbi,
  marketAbi,
  marketFactoryAbi,
  mockUsdcAbi,
  validatorVotingAbi,
  vaultAbi,
} from "@/abis";

/** Human-readable messages for the protocol's custom errors. */
const ERROR_MESSAGES: Record<string, string> = {
  // Market
  DivergenceTooSmall:
    "Your claim is too close to the market's time-weighted price — a challenge needs at least 5% divergence.",
  ChallengeActive:
    "This market already has an active challenge — wait for it to resolve.",
  NoChallengeActive: "There is no active challenge on this market.",
  CutoffNotPassed: "The dispute window hasn't closed yet — hold tight.",
  CutoffPassed: "The dispute window has already closed for this challenge.",
  NotLive:
    "This market isn't live yet — it's still inside its genesis challenge window.",
  NotGenesis: "This action only applies during the genesis challenge.",
  NoPosition: "You don't have an open position in this market.",
  NotLiquidatable: "That position is still healthy — it can't be liquidated.",
  UnderMargined:
    "Not enough margin for that position — reduce size, lower leverage, or deposit more collateral.",
  NotionalTooLarge:
    "That position is too large for this market's current depth — try a smaller size.",
  PositionDirection:
    "You already have a position in the other direction — close it before flipping sides.",
  VoteNotReady:
    "The vote hasn't been finalized (or its effect buffer hasn't passed) yet.",
  CooldownActive:
    "This market just resolved a challenge — there's a short cooldown before a new one can be filed.",
  BadArgument: "One of the inputs is invalid.",
  // Factory
  ChallengeCapReached:
    "The platform's concurrent-challenge cap is full right now — try again once another challenge resolves.",
  NotAMarket: "That address isn't a market created by the factory.",
  // Vamm
  InsufficientLiquidity:
    "The curve is too shallow for that trade right now — try a smaller size.",
  PriceOutOfRange: "That price is outside the range this market supports.",
  // Vault
  InsufficientFree:
    "Not enough free collateral in this market's vault — deposit more tUSDC first.",
  InsufficientMargin: "Not enough margin for that action.",
  // DisputePool
  AlreadyActivated: "This dispute pool round has already been activated.",
  NotActivated: "The pool wasn't activated for this round.",
  PoolNotFull:
    "The pool hasn't reached the full bond amount yet — it can't be activated.",
  PoolLost: "The dispute lost this round — deposits were forfeited.",
  NotRefundable: "Nothing refundable here — the round was activated or is still open.",
  NothingDeposited: "You have no deposits in this round.",
  NothingToDo: "Nothing to do for this round.",
  PastCutoff: "The dispute window has closed — deposits are no longer accepted.",
  StillAtRisk: "This round hasn't been resolved yet — funds are still at risk.",
  ChallengeNotOpen: "The challenge isn't in its open (undisputed) phase.",
  // ValidatorVoting
  NotValidator: "This wallet isn't a registered validator.",
  AlreadyCommitted: "You already committed a vote in this round.",
  CommitClosed: "The commit window has closed for this round.",
  RevealNotOpen: "The reveal window hasn't opened yet.",
  RevealClosed: "The reveal window has closed.",
  NoCommit: "No commitment found for this wallet in this round.",
  BadReveal:
    "The reveal doesn't match your commitment — check the price and salt (the exact ones you committed with).",
  TooEarlyToFinalize:
    "Too early to finalize — wait for the reveal window to end (or for all committed validators to reveal).",
  AlreadyFinalized: "This vote round is already finalized.",
  NotFinalized: "This vote round isn't finalized yet.",
  NoStake: "This validator has no stake.",
  TooManyVoters: "The round has reached its maximum number of voters.",
  NotAuthorizedMarket: "This market isn't authorized to open votes.",
  // ERC20
  ERC20InsufficientAllowance:
    "Token allowance is too low — run the approve step first.",
  ERC20InsufficientBalance:
    "Not enough tUSDC in your wallet — hit the faucet on the markets page.",
};

const ALL_ABIS = [
  ...marketAbi,
  ...marketFactoryAbi,
  ...vaultAbi,
  ...disputePoolAbi,
  ...validatorVotingAbi,
  ...mockUsdcAbi,
];

function nameFromRevert(revert: ContractFunctionRevertedError): string | undefined {
  if (revert.data?.errorName) return revert.data.errorName;
  const raw = revert.raw;
  if (raw && raw !== "0x") {
    try {
      const decoded = decodeErrorResult({ abi: ALL_ABIS, data: raw });
      return decoded.errorName;
    } catch {
      /* unknown selector */
    }
  }
  return undefined;
}

/** Turn any viem / wallet error into a short human-readable sentence. */
export function friendlyError(err: unknown): string {
  if (err instanceof BaseError) {
    if (err.walk((e) => e instanceof UserRejectedRequestError)) {
      return "Transaction rejected in wallet.";
    }
    const revert = err.walk(
      (e) => e instanceof ContractFunctionRevertedError,
    ) as ContractFunctionRevertedError | null;
    if (revert) {
      const name = nameFromRevert(revert);
      if (name && ERROR_MESSAGES[name]) return ERROR_MESSAGES[name];
      if (name) return `Reverted: ${name}`;
    }
    return err.shortMessage;
  }
  if (err instanceof Error) {
    // MetaMask user-rejection sometimes arrives as a plain error.
    if (/user rejected|user denied/i.test(err.message)) {
      return "Transaction rejected in wallet.";
    }
    return err.message.length > 200
      ? `${err.message.slice(0, 200)}…`
      : err.message;
  }
  return String(err);
}

/** Extract just the custom error name from an error, if there is one. */
export function revertName(err: unknown): string | undefined {
  if (err instanceof BaseError) {
    const revert = err.walk(
      (e) => e instanceof ContractFunctionRevertedError,
    ) as ContractFunctionRevertedError | null;
    if (revert) return nameFromRevert(revert);
  }
  return undefined;
}
