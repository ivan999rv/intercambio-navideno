import {getAuth} from "firebase-admin/auth";
import {getMessaging} from "firebase-admin/messaging";
import {FieldPath, FieldValue, Timestamp, type DocumentReference, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {requireLocal} from "./access";
import {openNotice} from "./notification-access";
import {eventKey, noticeRef, notificationCopy} from "./notification-events";
import {detachDevice, deviceRef, readPush, settingsRef} from "./push-devices";

const hour = 60 * 60 * 1000;
const lifetime = 24 * hour;
const attempts = 3;
const lease = 5 * 60 * 1000;
const disabled = () => new HttpsError("failed-precondition", "El envío de notificaciones no está habilitado.");

export function notificationRuntime(): "mock" | "live" {
  if (process.env.FUNCTIONS_EMULATOR === "true") {
    requireLocal();
    return "mock";
  }
  const project = process.env.GCLOUD_PROJECT ?? process.env.GOOGLE_CLOUD_PROJECT;
  if (project !== "toco-aaae8" || process.env.TOCO_NOTIFICATIONS_ENABLED !== "true" ||
      process.env.FIRESTORE_EMULATOR_HOST || process.env.FIREBASE_AUTH_EMULATOR_HOST) throw disabled();
  return "live";
}

export async function queueNotice(db: Firestore, uid: string, id: string, now = Timestamp.now()) {
  return db.runTransaction(async tx => {
    const notice = await tx.get(noticeRef(db, uid, id));
    const stamped = notice.get("createdAt");
    const copy = notificationCopy(notice.get("type"));
    if (!(stamped instanceof Timestamp) || !copy || now.toMillis() - stamped.toMillis() >= lifetime) return [];
    const stored = await tx.get(settingsRef(db, uid));
    const settings = readPush(stored.data());
    const since = stored.get(`since.${copy.category}`);
    if (!settings.enabled || !settings[copy.category] || (since instanceof Timestamp && since.toMillis() > stamped.toMillis())) return [];
    const devices = await tx.get(db.collection("pushDevices").where("uid", "==", uid)
      .where("expireAt", ">", now).orderBy("expireAt", "desc").limit(20));
    const refs = devices.docs.map(device => db.collection("pushDeliveries").doc(eventKey(uid, id, device.id, device.get("binding"))));
    if (refs.length === 0) return [];
    const queue = await tx.getAll(...refs);
    for (const [index, job] of queue.entries()) {
      if (job.exists) continue;
      tx.create(job.ref, {uid, eventId: id, installation: devices.docs[index].id, binding: devices.docs[index].get("binding"),
        dueAt: now, attempts: 0, expiresAt: Timestamp.fromMillis(stamped.toMillis() + lifetime),
        expireAt: Timestamp.fromMillis(stamped.toMillis() + 7 * lifetime)});
    }
    return refs;
  });
}

const invalid = new Set(["messaging/invalid-registration-token", "messaging/registration-token-not-registered"]);
const permanent = new Set(["messaging/mismatched-credential", "messaging/invalid-argument"]);

async function leaseDelivery(db: Firestore, ref: DocumentReference, now: Timestamp) {
  return db.runTransaction(async tx => {
    const job = (await tx.get(ref)).data();
    if (!job || !(job.dueAt instanceof Timestamp) || job.dueAt.toMillis() > now.toMillis()) return null;
    const [device, setting, notice] = await tx.getAll(deviceRef(db, job.installation), settingsRef(db, job.uid), noticeRef(db, job.uid, job.eventId));
    const copy = notificationCopy(notice.get("type"));
    const settings = readPush(setting.data());
    const since = copy ? setting.get(`since.${copy.category}`) : undefined;
    const stamped = notice.get("createdAt");
    if (job.expiresAt.toMillis() <= now.toMillis() || job.attempts >= attempts || device.get("uid") !== job.uid ||
        device.get("binding") !== job.binding || !settings.enabled || !copy || !settings[copy.category] ||
        !(stamped instanceof Timestamp) || (since instanceof Timestamp && since.toMillis() > stamped.toMillis())) {
      tx.update(ref, {dueAt: FieldValue.delete(), state: "skipped"});
      return null;
    }
    const dueAt = Timestamp.fromMillis(now.toMillis() + lease);
    const attempt = job.attempts + 1;
    tx.update(ref, {dueAt, attempts: attempt});
    return {uid: job.uid as string, eventId: job.eventId as string, installation: job.installation as string,
      binding: job.binding as string, expiresAt: job.expiresAt.toMillis() as number, token: device.get("token") as string,
      tokenKey: device.get("tokenKey") as string, dueAt, attempt, copy};
  });
}

async function transmit(db: Firestore, ref: DocumentReference, job: NonNullable<Awaited<ReturnType<typeof leaseDelivery>>>,
    now: Timestamp, provider: "mock" | "live") {
  const {category, title, body} = job.copy;
  if (provider === "mock") {
    if (!job.token.startsWith("toco_sim_")) throw disabled();
    if (job.token.startsWith("toco_sim_invalid_")) throw {code: "messaging/registration-token-not-registered"};
    if (job.token.startsWith("toco_sim_retry_")) throw {code: "messaging/unavailable"};
    await db.collection("fakePushReceipts").doc(ref.id).set({uid: job.uid, eventId: job.eventId,
      category, title, body, sentAt: now, expireAt: Timestamp.fromMillis(now.toMillis() + 7 * lifetime)});
    return;
  }
  if (job.token.startsWith("toco_sim_")) throw disabled();
  const ttl = Math.max(0, Math.min(job.expiresAt - now.toMillis(), hour));
  await getMessaging().send({token: job.token, data: {id: job.eventId, binding: job.binding,
    category, title, body, expires: String(now.toMillis() + ttl)}, android: {priority: "high", ttl}});
}

export async function deliverPush(db: Firestore, ref: DocumentReference, now: Timestamp, provider: "mock" | "live") {
  if (notificationRuntime() !== provider) throw disabled();
  const job = await leaseDelivery(db, ref, now);
  if (!job) return false;
  let state = "sent";
  try {
    const user = await getAuth().getUser(job.uid);
    if (user.disabled || !user.emailVerified) throw new HttpsError("permission-denied", "Cuenta no disponible.");
    await openNotice(db, job.uid, job.eventId, now.toMillis());
    // The binding is also checked by Android if delivery races a logout or account change.
    await transmit(db, ref, job, now, provider);
  } catch (error) {
    const code = (error as {code?: string}).code ?? "";
    if (invalid.has(code)) {
      await detachDevice(db, job.uid, job.installation, job.binding, job.tokenKey);
      state = "invalid";
    } else if (permanent.has(code) || ["not-found", "permission-denied", "failed-precondition", "auth/user-not-found"].includes(code)) {
      state = "skipped";
    } else {
      state = job.attempt >= attempts ? "failed" : "retry";
    }
  }
  await db.runTransaction(async (tx) => {
    const stored = await tx.get(ref);
    if (job.dueAt.isEqual(stored.get("dueAt"))) {
      tx.update(ref, {state, dueAt: state === "retry" ? Timestamp.fromMillis(now.toMillis() + job.attempt * 15 * 60 * 1000) : FieldValue.delete()});
    }
  });
  return state === "sent";
}

export async function deliverNotice(db: Firestore, uid: string, eventId: string, now = Timestamp.now()) {
  const provider = notificationRuntime();
  const jobs = await queueNotice(db, uid, eventId, now);
  await Promise.all(jobs.map(job => deliverPush(db, job, now, provider)));
}

export async function resumePush(db: Firestore, now: Timestamp) {
  const provider = notificationRuntime();
  const pending = await db.collection("pushDeliveries").where("dueAt", "<=", now).orderBy("dueAt")
    .orderBy(FieldPath.documentId()).limit(500).get();
  for (let index = 0; index < pending.size; index += 25) {
    await Promise.all(pending.docs.slice(index, index + 25).map(doc => deliverPush(db, doc.ref, now, provider)));
  }
  return pending.size;
}
