/**
 * Local persistence for validator commit salts. A reveal is impossible
 * without the exact salt used at commit time, so we write it to
 * localStorage (keyed by voter + voteId) BEFORE the commit tx is sent.
 */

export interface StoredCommit {
  voteId: string;
  priceWad: string;
  salt: `0x${string}`;
  committedAt: number;
}

function key(voter: string, voteId: bigint): string {
  return `aequus:commit:${voter.toLowerCase()}:${voteId.toString()}`;
}

export function saveCommit(
  voter: string,
  voteId: bigint,
  priceWad: bigint,
  salt: `0x${string}`,
): void {
  try {
    const record: StoredCommit = {
      voteId: voteId.toString(),
      priceWad: priceWad.toString(),
      salt,
      committedAt: Date.now(),
    };
    localStorage.setItem(key(voter, voteId), JSON.stringify(record));
  } catch {
    /* storage may be unavailable — the UI warns the user to copy the salt */
  }
}

export function loadCommit(voter: string, voteId: bigint): StoredCommit | null {
  try {
    const raw = localStorage.getItem(key(voter, voteId));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as StoredCommit;
    if (typeof parsed.salt !== "string" || typeof parsed.priceWad !== "string")
      return null;
    return parsed;
  } catch {
    return null;
  }
}

export function randomSalt(): `0x${string}` {
  const bytes = new Uint8Array(32);
  crypto.getRandomValues(bytes);
  return `0x${Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("")}` as `0x${string}`;
}
