import {createHmac} from "node:crypto";

export const maxParticipants = 100;
export type Edge = {giverId: string; recipientId: string};

export function match(
  ids: string[], restrictions: Edge[], seed: Buffer,
): Map<string, string> | null {
  const people = new Set(ids);
  if (people.size !== ids.length || ids.length < 2 || ids.length > maxParticipants) {
    throw new Error("Invalid participant count or identities");
  }
  const blocked = new Map<string, Set<string>>();
  for (const edge of restrictions) {
    if (edge.giverId === edge.recipientId ||
        !people.has(edge.giverId) || !people.has(edge.recipientId)) {
      throw new Error("Invalid restriction");
    }
    const options = blocked.get(edge.giverId) ?? new Set<string>();
    options.add(edge.recipientId);
    blocked.set(edge.giverId, options);
  }

  // The random seed is chosen once per invocation, including transaction retries.
  const order = (items: string[], domain: unknown) => items.map((id) => ({
    id,
    rank: createHmac("sha256", seed).update(JSON.stringify([domain, id])).digest(),
  })).sort((a, b) => Buffer.compare(a.rank, b.rank) || a.id.localeCompare(b.id))
    .map(({id}) => id);
  const givers = order(ids, "givers");
  const options = new Map(givers.map((giver) => [giver, order(ids.filter((id) =>
    id !== giver && !blocked.get(giver)?.has(id)), ["recipients", giver])]));
  const giverByRecipient = new Map<string, string>();

  function augment(giver: string, seen: Set<string>): boolean {
    for (const recipient of options.get(giver)!) {
      if (seen.has(recipient)) continue;
      seen.add(recipient);
      const previous = giverByRecipient.get(recipient);
      if (!previous || augment(previous, seen)) {
        giverByRecipient.set(recipient, giver);
        return true;
      }
    }
    return false;
  }

  for (const giver of givers) {
    if (!augment(giver, new Set())) return null;
  }
  return new Map([...giverByRecipient].map(([recipient, giver]) => [giver, recipient]));
}
