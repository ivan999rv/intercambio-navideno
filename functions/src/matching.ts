import {randomInt} from "node:crypto";

export const maxParticipants = 100;
export const exactCountLimit = 16;
export const maxShuffleAttempts = 12000;

export type Edge = {giverId: string; recipientId: string};
type RandomIndex = (exclusiveUpperBound: number) => number;
type DrawOutcome =
  | {status: "assigned"; assignments: Map<string, string>; attempts: number}
  | {status: "impossible"}
  | {status: "exhausted"; attempts: number};

function allowedMatrix(ids: string[], restrictions: Edge[]): Uint8Array[] {
  const positions = new Map(ids.map((id, index) => [id, index]));
  if (positions.size !== ids.length || ids.some((id) => !id) ||
      ids.length < 2 || ids.length > maxParticipants) {
    throw new Error("Invalid participant count or identities");
  }
  const allowed = ids.map((_, row) => Uint8Array.from(ids, (_, column) => Number(row !== column)));
  for (const {giverId, recipientId} of restrictions) {
    const giver = positions.get(giverId);
    const recipient = positions.get(recipientId);
    if (giver === undefined || recipient === undefined || giver === recipient) {
      throw new Error("Invalid restriction");
    }
    allowed[giver][recipient] = 0;
  }
  return allowed;
}

// A perfect matching proves feasibility. Its edges are never published.
function hasMatch(allowed: Uint8Array[]): boolean {
  const size = allowed.length;
  const giverByRecipient = new Int16Array(size).fill(-1);
  function augment(giver: number, seen: Uint8Array): boolean {
    for (let recipient = 0; recipient < size; recipient++) {
      if (!allowed[giver][recipient] || seen[recipient]) continue;
      seen[recipient] = 1;
      const previous = giverByRecipient[recipient];
      if (previous === -1 || augment(previous, seen)) {
        giverByRecipient[recipient] = giver;
        return true;
      }
    }
    return false;
  }
  return allowed.every((_, giver) => augment(giver, new Uint8Array(size)));
}

export function canMatchDraw(ids: string[], restrictions: Edge[]): boolean {
  return hasMatch(allowedMatrix(ids, restrictions));
}

function countedPermutation(allowed: Uint8Array[], randomIndex: RandomIndex): number[] {
  const size = allowed.length;
  // 16! is below 2^48, so all counts and the uniform integer are exact.
  const memo = new Float64Array(1 << size).fill(-1);
  function count(giver: number, used: number): number {
    if (giver === size) return 1;
    if (memo[used] >= 0) return memo[used];
    let completions = 0;
    for (let recipient = 0; recipient < size; recipient++) {
      const bit = 1 << recipient;
      if (allowed[giver][recipient] && !(used & bit)) {
        completions += count(giver + 1, used | bit);
      }
    }
    memo[used] = completions;
    return completions;
  }

  let rank = randomIndex(count(0, 0));
  let used = 0;
  const selected: number[] = [];
  for (let giver = 0; giver < size; giver++) {
    for (let recipient = 0; recipient < size; recipient++) {
      const bit = 1 << recipient;
      if (!allowed[giver][recipient] || (used & bit)) continue;
      const completions = count(giver + 1, used | bit);
      if (rank < completions) {
        selected.push(recipient);
        used |= bit;
        break;
      }
      rank -= completions;
    }
  }
  if (selected.length !== size) throw new Error("Invalid permutation rank");
  return selected;
}

export function sampleDraw(
  ids: string[], restrictions: Edge[],
  randomIndex: RandomIndex = randomInt,
  attemptLimit = maxShuffleAttempts,
): DrawOutcome {
  if (!Number.isInteger(attemptLimit) || attemptLimit < 1 || attemptLimit > maxShuffleAttempts) {
    throw new RangeError("Invalid shuffle attempt limit");
  }
  const ordered = [...ids].sort();
  const allowed = allowedMatrix(ordered, restrictions);
  if (!hasMatch(allowed)) return {status: "impossible"};
  const makeResult = (permutation: number[], attempts: number): DrawOutcome => ({
    status: "assigned", attempts,
    assignments: new Map(ordered.map((giver, index) => [giver, ordered[permutation[index]]])),
  });
  if (ordered.length <= exactCountLimit) {
    return makeResult(countedPermutation(allowed, randomIndex), 1);
  }

  const size = ordered.length;
  const permutation = ordered.map((_, index) => index);
  for (let attempt = 1; attempt <= attemptLimit; attempt++) {
    // In-place Fisher–Yates is uniform from any previous permutation.
    for (let index = size - 1; index > 0; index--) {
      const selected = randomIndex(index + 1);
      [permutation[index], permutation[selected]] = [permutation[selected], permutation[index]];
    }
    if (permutation.every((recipient, giver) => allowed[giver][recipient])) {
      return makeResult(permutation, attempt);
    }
  }
  return {status: "exhausted", attempts: attemptLimit};
}
