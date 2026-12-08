import {Timestamp, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {setTimeout as delay} from "node:timers/promises";
import {eventKey} from "./notification-events";

export const requestPolicies = {
  draw: {count: 6, window: 60_000},
  personal: {count: 40, window: 60_000},
  administrative: {count: 30, window: 60_000},
  deletion: {count: 4, window: 60_000},
  participants: {count: 12, window: 60_000},
} as const;

export async function reserveRequest(db: Firestore, uid: string, type: keyof typeof requestPolicies) {
  const {count, window} = requestPolicies[type];
  const ref = db.collection("requestQuotas").doc(eventKey(uid, type));
  // Conditional writes avoid holding a read lock while concurrent requests compete for the same quota.
  for (let attempt = 0; attempt < count + 2; attempt++) {
    try {
      const snapshot = await ref.get();
      const now = Date.now();
      const bucket = Math.max(Math.floor(now / window), Number(snapshot.get("bucket") ?? 0));
      const previous = snapshot.get("bucket") === bucket ? Number(snapshot.get("count")) : 0;
      if (previous >= count) throw new HttpsError("resource-exhausted", "Espera un momento antes de intentar de nuevo.",
        {retryAfterSeconds: Math.ceil(((bucket + 1) * window - now) / 1000)});
      const next = {bucket, count: previous + 1, expireAt: Timestamp.fromMillis(now + 86_400_000)};
      if (snapshot.updateTime) await ref.update(next, {lastUpdateTime: snapshot.updateTime});
      else await ref.create(next);
      return;
    } catch (error) {
      const code = (error as {code?: unknown})?.code;
      if (code === 4 || code === 14) break;
      if (code !== 5 && code !== 6 && code !== 9 && code !== 10) throw error;
      await delay(Math.min(4 * 2 ** attempt, 40));
    }
  }
  throw new HttpsError("unavailable", "El límite de solicitudes no está disponible temporalmente. Inténtalo de nuevo.");
}
