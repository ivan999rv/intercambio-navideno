import {getAuth} from "firebase-admin/auth";
import {Timestamp, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import type {Actor} from "./access";
import {eventKey, noticeRef} from "./notification-events";

const invitationLifetime = 24 * 60 * 60 * 1000;
const unavailable = () => new HttpsError("not-found", "La invitación ya no está disponible.");

export async function inviteAccount(db: Firestore, actor: Actor, data: Record<string, unknown>) {
  const {groupId, email} = data;
  if (Object.keys(data).some(key => key !== "groupId" && key !== "email") ||
      typeof groupId !== "string" || !/^[a-zA-Z0-9]{20}$/.test(groupId) || typeof email !== "string" ||
      email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpsError("invalid-argument", "Escribe un correo y un grupo válidos.");
  }
  const group = db.collection("groups").doc(groupId);
  const manager = group.collection("members").doc(actor.uid);
  const canInvite = (data: FirebaseFirestore.DocumentData | undefined) => data?.uid === actor.uid &&
    (data.role === "owner" || data.role === "admin");
  if (!canInvite((await manager.get()).data())) throw new HttpsError("permission-denied", "No puedes invitar a este grupo.");
  const resolved = await getAuth().getUserByEmail(email).catch((error: {code?: string}) => {
    if (error.code === "auth/user-not-found") return null;
    throw error;
  });
  const recipient = resolved && !resolved.disabled && resolved.emailVerified && resolved.uid !== actor.uid ? resolved.uid : null;
  const now = Timestamp.now();
  const throttle = db.collection("accountInviteLimits").doc(actor.uid);
  return db.runTransaction(async tx => {
    const [groupSnap, current, rate] = await tx.getAll(group, manager, throttle);
    if (!groupSnap.exists || !canInvite(current.data())) throw new HttpsError("permission-denied", "No puedes invitar a este grupo.");
    const day = Math.floor(now.toMillis() / invitationLifetime);
    const count = rate.get("day") === day ? (rate.get("count") as number) : 0;
    if (count >= 30 || (rate.get("at")?.toMillis() ?? 0) + 2000 > now.toMillis()) {
      throw new HttpsError("resource-exhausted", "Espera antes de enviar otra invitación.");
    }
    if (recipient) {
      const user = db.collection("users").doc(recipient);
      const slot = db.collection("accountInviteSlots").doc(eventKey(groupId, recipient));
      const [member, profile, previous] = await tx.getAll(group.collection("members").doc(recipient), user, slot);
      if (!member.exists && profile.exists && (previous.get("expiresAt")?.toMillis() ?? 0) <= now.toMillis()) {
        const invite = db.collection("accountInvitations").doc();
        const expiresAt = Timestamp.fromMillis(now.toMillis() + invitationLifetime);
        tx.set(slot, {expiresAt});
        tx.create(invite, {groupId, uid: recipient, issuerUid: actor.uid, expiresAt});
        tx.create(noticeRef(db, recipient, invite.id), {type: "accountInvitation", groupId,
          groupName: groupSnap.get("name"), createdAt: now});
      }
    }
    tx.set(throttle, {day, count: count + 1, at: now});
    return {submitted: true};
  });
}

export async function acceptAccountInvitation(db: Firestore, actor: Actor, id: string) {
  const invite = db.collection("accountInvitations").doc(id);
  return db.runTransaction(async tx => {
    const data = (await tx.get(invite)).data();
    if (!data || data.uid !== actor.uid || !(data.expiresAt instanceof Timestamp) ||
        data.expiresAt.toMillis() <= Date.now()) throw unavailable();
    const group = db.collection("groups").doc(data.groupId);
    const member = group.collection("members").doc(actor.uid);
    const profile = db.collection("users").doc(actor.uid);
    const index = profile.collection("memberships").doc(group.id);
    const [groupSnap, current, user, sender, indexSnap] = await tx.getAll(group, member, profile,
      group.collection("members").doc(data.issuerUid), index);
    if (!groupSnap.exists || !["owner", "admin"].includes(sender.get("role")) || !user.exists) throw unavailable();
    if (current.exists && indexSnap.exists) return {groupId: group.id};
    if (data.acceptedAt || current.exists || indexSnap.exists) throw unavailable();
    const joinedAt = Timestamp.now();
    const displayName = user.get("displayName") || "Integrante";
    tx.create(member, {uid: actor.uid, role: "member", displayName, joinedAt});
    tx.create(index, {groupId: group.id, joinedAt});
    tx.update(invite, {acceptedAt: joinedAt});
    return {groupId: group.id};
  });
}
