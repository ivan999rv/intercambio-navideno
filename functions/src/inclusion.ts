import {Timestamp, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import type {Actor} from "./access";
import {enqueueActivity} from "./notification-events";

const day = 24 * 60 * 60 * 1000;
const actions = ["submit", "remind", "cancel", "approve", "reject"] as const;
type Action = typeof actions[number];
type Status = "pending" | "accepted" | "rejected" | "canceled";
const id = (value: unknown): value is string =>
  typeof value === "string" && /^[A-Za-z0-9]{20}$/.test(value);

export function inclusionRequest(value: unknown) {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Solicitud inválida.");
  }
  const data = value as Record<string, unknown>;
  const action = data.action as Action;
  const groupId = data.groupId;
  const subjectId = data.subjectId;
  const permitted = ["groupId", "subjectId", "action"];
  if (action === "reject") permitted.push("reason");
  if (!actions.includes(action) || !id(groupId) || !id(subjectId) ||
      Object.keys(data).some((key) => !permitted.includes(key)) ||
      ("reason" in data && (typeof data.reason !== "string" || [...data.reason].length > 300))) {
    throw new HttpsError("invalid-argument", "Solicitud inválida.");
  }
  return {action, groupId, subjectId, reason: (data.reason as string | undefined)?.trim()};
}

function currentMembership(member: DocumentData | undefined, uid: string): member is DocumentData {
  return member?.uid === uid && member.joinedAt instanceof Timestamp &&
    ["owner", "admin", "member"].includes(member.role) && typeof member.displayName === "string";
}

function sameEpoch(first: unknown, second: unknown) {
  return first instanceof Timestamp && second instanceof Timestamp && first.isEqual(second);
}

function activeProfile(profile: DocumentData | undefined, uid: string): profile is DocumentData {
  return profile?.guardianUid === uid && profile.active === true &&
    typeof profile.displayName === "string" && profile.displayName.trim() !== "";
}

export async function manageInclusion(
  db: Firestore, actor: Actor, input: ReturnType<typeof inclusionRequest>,
) {
  const {action, groupId, subjectId, reason} = input;
  const group = db.collection("groups").doc(groupId);
  const members = group.collection("members");
  const requests = group.collection("joinRequests");
  const events = group.collection("joinEvents");
  const denied = () => new HttpsError("permission-denied", "No tienes permiso para esta operación.");
  const unavailable = () => new HttpsError("failed-precondition", "La solicitud ya no está pendiente.");
  const cooldown = () => new HttpsError("failed-precondition", "Espera 24 horas desde el último envío.");

  return db.runTransaction(async (tx) => {
    const [groupSnap, ownSnap] = await tx.getAll(group, members.doc(actor.uid));
    const own = ownSnap.data();
    if (!groupSnap.exists || !currentMembership(own, actor.uid)) throw denied();
    const manager = own.role === "owner" || own.role === "admin";
    const now = Timestamp.now();
    const groupName = groupSnap.get("name") as string;
    const profileRef = (uid: string, depId: string) =>
      db.collection("users").doc(uid).collection("dependents").doc(depId);
    const linkRef = (uid: string, depId: string) =>
      group.collection("linkedParticipants").doc(`${uid}_${depId}`);
    const slotRef = (uid: string, depId: string) =>
      group.collection("joinRequestSlots").doc(`${uid}_${depId}`);

    function event(type: string, requestId: string, entry: DocumentData, recipient?: string, note?: string) {
      const inbox = recipient ? db.collection("users").doc(recipient).collection("notifications") : events;
      const ref = inbox.doc();
      if (!recipient && (type === "requested" || type === "reminded")) {
        enqueueActivity(tx, db, ref.id, {type, groupId, groupName, requestId, actorUid: actor.uid, managersOnly: true}, now);
      }
      tx.create(ref, {
        type, groupId, groupName, requestId, dependentId: entry.dependentId,
        dependentName: entry.dependentName, requesterName: entry.requesterName,
        createdAt: now, ...(note ? {reason: note} : {}),
      });
    }
    function resolve(requestId: string, entry: DocumentData, status: Status, note?: string) {
      tx.update(requests.doc(requestId), {
        status, resolvedAt: now, resolvedBy: actor.uid, ...(note ? {reason: note} : {}),
      });
      if (actor.uid !== entry.guardianUid) {
        event(status, requestId, entry, entry.guardianUid, note);
      } else {
        event(status, requestId, entry);
      }
    }
    function link(uid: string, depId: string, member: DocumentData, profile: DocumentData) {
      const ref = linkRef(uid, depId);
      tx.set(ref, {guardianUid: uid, dependentId: depId, membershipJoinedAt: member.joinedAt, linkedAt: now});
      tx.set(ref.collection("details").doc("profile"), {displayName: profile.displayName, linkedAt: now});
    }

    if (action === "submit") {
      const slot = slotRef(actor.uid, subjectId);
      const [profileSnap, linkSnap, slotSnap] = await tx.getAll(
        profileRef(actor.uid, subjectId), linkRef(actor.uid, subjectId), slot,
      );
      const profile = profileSnap.data();
      if (!activeProfile(profile, actor.uid)) throw denied();
      const head = slotSnap.get("requestId") as string | undefined;
      const previous = head ? (await tx.get(requests.doc(head))).data() : undefined;
      const same = previous && sameEpoch(previous.guardianJoinedAt, own.joinedAt);
      if (sameEpoch(linkSnap.get("membershipJoinedAt"), own.joinedAt)) {
        throw new HttpsError("already-exists", "La persona ya está vinculada al grupo.");
      }
      if (head && previous?.status === "pending") {
        if (same && !manager) throw new HttpsError("already-exists", "Ya existe una solicitud pendiente.");
        resolve(head, previous, same ? "accepted" : "canceled");
      }
      if (manager) {
        link(actor.uid, subjectId, own, profile);
        return {status: "accepted"};
      }
      if (same && previous.status === "rejected" &&
          now.toMillis() - (previous.resolvedAt as Timestamp).toMillis() < day) {
        throw new HttpsError("failed-precondition", "Espera 24 horas desde el rechazo para volver a solicitar.");
      }
      const request = requests.doc();
      const entry = {
        guardianUid: actor.uid, guardianJoinedAt: own.joinedAt, dependentId: subjectId,
        dependentName: profile.displayName, requesterName: own.displayName, groupName,
        status: "pending", requestedAt: now, reminderCount: 0,
      };
      tx.create(request, entry);
      tx.set(slot, {requestId: request.id});
      event("requested", request.id, entry);
      return {status: "pending", requestId: request.id};
    }

    const resolving = action === "approve" || action === "reject";
    if (resolving && !manager) throw denied();
    const entry = (await tx.get(requests.doc(subjectId))).data();
    if (!entry) throw new HttpsError("not-found", "La solicitud ya no está disponible.");
    if (!resolving && entry.guardianUid !== actor.uid) throw denied();
    if (entry.status !== "pending") throw unavailable();
    const uid = entry.guardianUid as string;
    const depId = entry.dependentId as string;
    const [memberSnap, profileSnap, linkSnap, slotSnap] = await tx.getAll(
      members.doc(uid), profileRef(uid, depId), linkRef(uid, depId), slotRef(uid, depId),
    );
    if (slotSnap.get("requestId") !== subjectId) throw unavailable();
    const member = memberSnap.data();
    const profile = profileSnap.data();
    const current = currentMembership(member, uid) && sameEpoch(member.joinedAt, entry.guardianJoinedAt) &&
      activeProfile(profile, uid);
    if (action === "cancel" || (resolving && !current)) {
      resolve(subjectId, entry, "canceled");
      return {status: "canceled"};
    }
    if (!current) throw denied();
    const alreadyLinked = sameEpoch(linkSnap.get("membershipJoinedAt"), member.joinedAt);
    if (action === "reject") {
      resolve(subjectId, entry, "rejected", reason);
      return {status: "rejected"};
    }
    if (action === "approve") {
      if (!alreadyLinked) link(uid, depId, member, profile);
      resolve(subjectId, entry, "accepted");
      return {status: "accepted"};
    }
    if (alreadyLinked) throw unavailable();
    const last = (entry.lastReminderAt ?? entry.requestedAt) as Timestamp;
    if (now.toMillis() - last.toMillis() < day) throw cooldown();
    tx.update(requests.doc(subjectId), {lastReminderAt: now, reminderCount: entry.reminderCount + 1});
    event("reminded", subjectId, entry);
    return {status: "pending"};
  });
}
