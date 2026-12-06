import {FieldValue, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, validId} from "./access";
import {groupAccessDenied} from "./group-access";
import {maxParticipants} from "./matching";

export async function deleteExchange(db: Firestore, actor: Actor,
    {groupId, exchangeId}: {groupId: string; exchangeId: string}) {
  const group = db.collection("groups").doc(groupId);
  const exchange = group.collection("exchanges").doc(exchangeId);
  const deletion = group.collection("exchangeDeletions").doc(exchangeId);
  const job = await db.runTransaction(async (tx) => {
    const [groupDoc, member, source, previous] = await tx.getAll(
      group, group.collection("members").doc(actor.uid), exchange, deletion);
    const role = member.get("role");
    if (!groupDoc.exists || member.get("uid") !== actor.uid ||
        (role !== "admin" && (role !== "owner" || groupDoc.get("ownerUid") !== actor.uid))) {
      throw groupAccessDenied();
    }
    if (previous.exists) {
      if (previous.get("completedAt")) return null;
      return {drawId: previous.get("drawId") as string | null, uids: previous.get("uids") as string[]};
    }
    if (!source.exists) throw new HttpsError("not-found", "No encontramos el intercambio.");
    const status = source.get("status");
    const drawn = status === "drawn" || status === "finished";
    if (!drawn && !["draft", "open", "closed", "canceled"].includes(status)) {
      throw new HttpsError("failed-precondition", "El intercambio no puede eliminarse en este momento.");
    }
    const drawId = drawn ? source.get("drawId") : null;
    if (drawn && (typeof drawId !== "string" || !/^[a-f0-9]{32}$/.test(drawId))) {
      throw new HttpsError("failed-precondition", "No se pudo comprobar el historial del sorteo.");
    }
    const rows = drawn ? await tx.get(exchange.collection("assignments").select("ownerUid").limit(maxParticipants + 1)) : null;
    const recipients = rows?.docs.map((doc) => doc.get("ownerUid") as unknown) ?? [];
    if (drawn && (rows?.size !== source.get("drawCount") || recipients.length > maxParticipants ||
        !recipients.every((uid) => validId(uid, 128)))) {
      throw new HttpsError("failed-precondition", "No se pudo comprobar el historial del sorteo.");
    }
    const uids = [...new Set(recipients as string[])];
    tx.create(deletion, {drawId, uids});
    tx.update(exchange, {status: "deleting", updatedAt: FieldValue.serverTimestamp()});
    return {drawId: drawId as string | null, uids};
  });
  if (!job) return {status: "deleted" as const};

  // Keep the marker and notification manifest until every cleanup succeeds.
  // Concurrent callers may repeat deletions of the same paths safely.
  if (job.drawId && job.uids.length) {
    const batch = db.batch();
    for (const uid of job.uids) {
      const user = db.collection("users").doc(uid);
      batch.delete(user.collection("notifications").doc(job.drawId));
      batch.delete(user.collection("notificationReads").doc(job.drawId));
    }
    await batch.commit();
  }
  for (const collection of await exchange.listCollections()) {
    await db.recursiveDelete(collection);
  }
  const finish = db.batch();
  finish.delete(exchange);
  finish.set(deletion, {completedAt: FieldValue.serverTimestamp()});
  await finish.commit();
  return {status: "deleted" as const};
}
