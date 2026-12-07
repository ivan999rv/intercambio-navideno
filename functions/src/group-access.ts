import {FieldValue, Timestamp, type DocumentData, type DocumentReference,
  type Firestore, type Transaction} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, validId} from "./access";
import {noticeRef} from "./notification-events";

const actions = ["promote", "demote", "grant", "revoke", "leave"] as const;
type Action = typeof actions[number];

export function groupAccessRequest(value: unknown) {
  if (value === null || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Solicitud de permisos inválida.");
  }
  const {groupId, uid, action} = value as Record<string, unknown>;
  if (Object.keys(value).some((key) => !["groupId", "uid", "action"].includes(key)) ||
      typeof groupId !== "string" || !/^[A-Za-z0-9]{20}$/.test(groupId) ||
      !validId(uid, 128) || !actions.includes(action as Action)) {
    throw new HttpsError("invalid-argument", "Solicitud de permisos inválida.");
  }
  return {groupId, uid, action: action as Action};
}

export const groupAccessDenied = () =>
  new HttpsError("permission-denied", "No tienes permiso para esta operación del grupo.");

export function validGrant(grant: DocumentData | undefined, member: DocumentData) {
  return grant?.joinedAt instanceof Timestamp && member.joinedAt instanceof Timestamp &&
    grant.joinedAt.isEqual(member.joinedAt);
}

export async function requireRevealAccess(tx: Transaction, group: DocumentReference, uid: string) {
  const member = (await tx.get(group.collection("members").doc(uid))).data();
  if (member?.uid !== uid) throw groupAccessDenied();
  if (member.role === "owner" && (await tx.get(group)).get("ownerUid") === uid) return;
  if (member.role === "admin" &&
      validGrant((await tx.get(group.collection("drawGrants").doc(uid))).data(), member)) return;
  throw groupAccessDenied();
}

export async function manageGroupAccess(db: Firestore, actor: Actor,
    {groupId, uid, action}: ReturnType<typeof groupAccessRequest>) {
  const group = db.collection("groups").doc(groupId);
  const members = group.collection("members");
  const grantRef = group.collection("drawGrants").doc(uid);
  const indexRef = db.collection("users").doc(uid).collection("memberships").doc(groupId);
  return db.runTransaction(async (tx) => {
    const [groupDoc, operatorDoc] = await tx.getAll(group, members.doc(actor.uid));
    const operator = operatorDoc.data();
    if (!groupDoc.exists || operator?.uid !== actor.uid) throw groupAccessDenied();
    const ownerUid = groupDoc.get("ownerUid");
    if (action === "leave" ? actor.uid !== uid :
      (actor.uid !== ownerUid || operator.role !== "owner" || actor.uid === uid)) {
      throw groupAccessDenied();
    }
    const memberRef = members.doc(uid);
    const [memberDoc, indexDoc, grantDoc] = await tx.getAll(memberRef, indexRef, grantRef);
    const member = memberDoc.data();
    const index = indexDoc.data();
    if (uid === ownerUid || member?.uid !== uid || !["admin", "member"].includes(member.role) ||
        !(member.joinedAt instanceof Timestamp) || index?.groupId !== groupId ||
        !member.joinedAt.isEqual(index.joinedAt)) throw groupAccessDenied();
    const granted = validGrant(grantDoc.data(), member);
    let permissionChanged = false;
    if (action === "promote" || action === "demote") {
      const role = action === "promote" ? "admin" : "member";
      if (role === member.role) return {changed: false};
      tx.update(memberRef, {role});
      if (grantDoc.exists) tx.delete(grantRef);
      const eventId = group.collection("groupAccessEvents").doc().id;
      tx.create(noticeRef(db, uid, eventId), {type: action === "promote" ? "groupAdminAdded" : "groupAdminRemoved",
        groupId, groupName: groupDoc.get("name"), createdAt: FieldValue.serverTimestamp()});
      permissionChanged = granted;
    } else if (action === "leave") {
      tx.delete(memberRef);
      tx.delete(indexRef);
      if (grantDoc.exists) tx.delete(grantRef);
      permissionChanged = granted;
    } else {
      if (member.role !== "admin") throw groupAccessDenied();
      if (granted === (action === "grant")) return {changed: false};
      if (action === "grant") tx.set(grantRef, {joinedAt: member.joinedAt});
      else tx.delete(grantRef);
      permissionChanged = true;
    }
    tx.create(group.collection("groupAccessEvents").doc(), {
      actorUid: actor.uid, subjectUid: uid, action, permissionChanged,
      createdAt: FieldValue.serverTimestamp(),
    });
    return {changed: true};
  });
}
