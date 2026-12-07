import {Timestamp, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {eventKey} from "./notification-events";

const bindingPattern = /^[a-f0-9]{32}$/;
export const defaultPush = {enabled: false, activity: true, reminders: true, paper: true};
export type PushPreferences = typeof defaultPush;
const keys = Object.keys(defaultPush) as (keyof PushPreferences)[];
export const deviceLifetime = 60 * 24 * 60 * 60 * 1000;

export function readPush(value: FirebaseFirestore.DocumentData | undefined): PushPreferences {
  return Object.fromEntries(keys.map(key => [key, typeof value?.[key] === "boolean" ? value[key] : defaultPush[key]])) as PushPreferences;
}

export function settingsRef(db: Firestore, uid: string) {
  return db.collection("pushPreferences").doc(uid);
}

export function deviceRef(db: Firestore, installation: string) {
  return db.collection("pushDevices").doc(installation);
}

export function bindingOf(value: unknown): value is string {
  return typeof value === "string" && bindingPattern.test(value);
}

export async function updatePush(db: Firestore, uid: string, data: Record<string, unknown>) {
  if (keys.some(key => typeof data[key] !== "boolean") || Object.keys(data).some(key => !keys.includes(key as keyof PushPreferences))) {
    throw new HttpsError("invalid-argument", "Configuración de notificaciones inválida.");
  }
  const preferences = readPush(data);
  await db.runTransaction(async tx => {
    const ref = settingsRef(db, uid);
    const prior = (await tx.get(ref)).data();
    const previous = readPush(prior);
    const since = {...prior?.since};
    const now = Timestamp.now();
    for (const category of ["activity", "reminders", "paper"] as const) {
      if (preferences.enabled && preferences[category] && (!previous.enabled || !previous[category])) since[category] = now;
    }
    tx.set(ref, {...preferences, since});
  });
  return preferences;
}

export async function attachDevice(db: Firestore, uid: string, data: Record<string, unknown>, simulated: boolean) {
  const {installation, binding, token} = data;
  if (!bindingOf(installation) || !bindingOf(binding) || typeof token !== "string" || token.length < 20 ||
      token.length > 4096 || !/^[A-Za-z0-9_:\-]+$/.test(token) || simulated !== token.startsWith("toco_sim_")) {
    throw new HttpsError("invalid-argument", "Registro de dispositivo inválido.");
  }
  const ref = deviceRef(db, installation);
  const tokenKey = eventKey(token);
  const claims = db.collection("pushTokenClaims");
  const claim = claims.doc(tokenKey);
  return db.runTransaction(async tx => {
    const [device, existingClaim, settings] = await tx.getAll(ref, claim, settingsRef(db, uid));
    if (!readPush(settings.data()).enabled) throw new HttpsError("failed-precondition", "Activa las notificaciones push primero.");
    const oldKey = device.get("tokenKey");
    const oldClaim = oldKey && oldKey !== tokenKey ? await tx.get(claims.doc(oldKey)) : null;
    const otherId = existingClaim.get("installation");
    const other = otherId && otherId !== installation ? await tx.get(deviceRef(db, otherId)) : null;
    if (other?.get("tokenKey") === tokenKey && other.get("uid") !== uid) {
      throw new HttpsError("permission-denied", "El registro pertenece a otro dispositivo.");
    }
    const now = Timestamp.now();
    if (device.get("uid") !== uid && other?.get("uid") !== uid) {
      const registered = await tx.get(db.collection("pushDevices").where("uid", "==", uid)
        .where("expireAt", ">", now).orderBy("expireAt", "desc").limit(20));
      if (registered.size >= 20) throw new HttpsError("resource-exhausted", "Alcanzaste el límite de dispositivos activos.");
    }
    if (oldClaim?.get("installation") === installation) tx.delete(oldClaim.ref);
    if (other?.get("tokenKey") === tokenKey) tx.delete(other.ref);
    tx.set(ref, {uid, binding, token, tokenKey, updatedAt: now, expireAt: Timestamp.fromMillis(now.toMillis() + deviceLifetime)});
    tx.set(claim, {installation, expireAt: Timestamp.fromMillis(now.toMillis() + deviceLifetime)});
    return {registered: true};
  });
}

export async function detachDevice(db: Firestore, uid: string, installation: unknown, binding: unknown, tokenKey?: string) {
  if (!bindingOf(installation) || !bindingOf(binding)) throw new HttpsError("invalid-argument", "Dispositivo inválido.");
  const ref = deviceRef(db, installation);
  return db.runTransaction(async tx => {
    const device = await tx.get(ref);
    const key = device.get("tokenKey");
    if (device.get("uid") !== uid || device.get("binding") !== binding || !key || (tokenKey && tokenKey !== key)) return false;
    const claim = await tx.get(db.collection("pushTokenClaims").doc(key));
    tx.delete(ref);
    if (claim.get("installation") === installation) tx.delete(claim.ref);
    return true;
  });
}
