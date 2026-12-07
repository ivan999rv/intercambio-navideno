import {Timestamp, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {validId} from "./access";
import {canOpenPaperNotice, listOwnGifts} from "./draw";
import {noticeRef, notificationCopy} from "./notification-events";

export async function openNotice(db: Firestore, uid: string, eventId: string, now = Date.now()) {
  const notice = (await noticeRef(db, uid, eventId).get()).data();
  const unavailable = () => new HttpsError("not-found", "La notificación ya no está disponible para esta cuenta.");
  if (!notice || !notificationCopy(notice.type)) throw unavailable();
  if (notice.type === "creationRequested") {
    if ((await db.collection("platformAdmins").doc(uid).get()).get("active") !== true) throw unavailable();
    return {type: notice.type};
  }
  if (["creationApproved", "creationRejected", "creationGranted", "creationRevoked"].includes(notice.type)) return {type: notice.type};
  const {groupId, exchangeId, requestId, giverId} = notice;
  if (!validId(groupId, 20)) throw unavailable();
  const group = db.collection("groups").doc(groupId);
  if (notice.type === "accountInvitation") {
    const invite = (await db.collection("accountInvitations").doc(eventId).get()).data();
    if (invite?.uid !== uid || invite.groupId !== groupId || invite.acceptedAt || !(invite.expiresAt instanceof Timestamp) ||
        invite.expiresAt.toMillis() <= now) throw unavailable();
    const [current, sender] = await db.getAll(group, group.collection("members").doc(invite.issuerUid));
    if (!current.exists || !["owner", "admin"].includes(sender.get("role"))) throw unavailable();
    return {type: notice.type, groupId, groupName: current.get("name")};
  }
  const [current, member] = await db.getAll(group, group.collection("members").doc(uid));
  if (!current.exists || member.get("uid") !== uid || !["owner", "admin", "member"].includes(member.get("role"))) throw unavailable();
  if (validId(requestId, 20)) {
    const request = await group.collection("joinRequests").doc(requestId).get();
    if (!request.exists || (member.get("role") === "member" &&
        (notice.administrative === true || request.get("guardianUid") !== uid))) throw unavailable();
    return {type: notice.type, groupId, requestId, administrative: notice.administrative === true};
  }
  if (!validId(exchangeId, 80)) return {type: notice.type, groupId};
  const exchange = (await group.collection("exchanges").doc(exchangeId).get()).data();
  if (!exchange || exchange.status === "deleting") throw unavailable();
  if (notice.type === "paperUpdated") {
    if (!validId(giverId, 157) || !await canOpenPaperNotice(db, {groupId, exchangeId}, uid, giverId, new Date(now))) throw unavailable();
  } else if (notice.type === "drawAvailable" || notificationCopy(notice.type)?.category === "reminders") {
    if (!["drawn", "finished"].includes(exchange.status) ||
        (notice.deliveryDate && !(exchange.date instanceof Timestamp && exchange.date.isEqual(notice.deliveryDate)))) throw unavailable();
    const {gifts} = await listOwnGifts(db, {uid, authTime: undefined}, {groupId, exchangeId});
    if (gifts.length === 0) throw unavailable();
  }
  return {type: notice.type, groupId, exchangeId, ...(notice.type === "paperUpdated" && {giverId})};
}
