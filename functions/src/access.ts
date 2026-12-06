import {HttpsError, type CallableRequest} from "firebase-functions/v2/https";

export type Actor = {uid: string; authTime: unknown};
export const recentAuthSeconds = 5 * 60;

export function requireRecentAuth(authTime: unknown, now = Math.floor(Date.now() / 1000)): void {
  if (typeof authTime !== "number" || !Number.isSafeInteger(authTime) ||
      authTime > now || now - authTime > recentAuthSeconds) {
    throw new HttpsError("permission-denied", "Vuelve a confirmar tu identidad para continuar.",
      {reason: "recent-auth-required"});
  }
}

export function requireLocal(): void {
  const loopback = /^(127\.0\.0\.1|localhost):[1-9][0-9]{0,4}$/;
  if (process.env.FUNCTIONS_EMULATOR !== "true" ||
      !loopback.test(process.env.FIRESTORE_EMULATOR_HOST ?? "") ||
      !loopback.test(process.env.FIREBASE_AUTH_EMULATOR_HOST ?? "")) {
    throw new HttpsError("failed-precondition", "Esta función solo está habilitada en los emuladores locales.");
  }
}

export function requestActor(request: CallableRequest<unknown>): Actor {
  if (!request.auth) throw new HttpsError("unauthenticated", "Inicia sesión para continuar.");
  if (request.auth.token.email_verified !== true) {
    throw new HttpsError("permission-denied", "Verifica tu correo antes de continuar.",
      {reason: "email-unverified"});
  }
  return {uid: request.auth.uid, authTime: request.auth.token.auth_time};
}

export function validId(value: unknown, max: number): value is string {
  return typeof value === "string" && value.length > 0 && [...value].length <= max &&
    value !== "." && value !== ".." && !/[\/\u0000-\u001f\u007f]/.test(value);
}

export function drawRequest(value: unknown, extra: "none" | "giver" | "individual") {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Solicitud inválida.");
  }
  const data = value as Record<string, unknown>;
  const permitted = ["groupId", "exchangeId"];
  if (extra !== "none") permitted.push("giverId");
  if (extra === "giver") permitted.push("includeProfile");
  if (Object.keys(data).some((key) => !permitted.includes(key)) ||
      typeof data.groupId !== "string" || !/^[A-Za-z0-9]{20}$/.test(data.groupId) ||
      !validId(data.exchangeId, 80) ||
      (extra !== "none" && !validId(data.giverId, 157)) ||
      ("includeProfile" in data && typeof data.includeProfile !== "boolean")) {
    throw new HttpsError("invalid-argument", "Solicitud de sorteo inválida.");
  }
  return {
    groupId: data.groupId,
    exchangeId: data.exchangeId,
    giverId: validId(data.giverId, 157) ? data.giverId : undefined,
    includeProfile: data.includeProfile === true,
  };
}
