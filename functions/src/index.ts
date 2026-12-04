import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {drawRequest, requestActor, requireLocal} from "./access";
import {administrativeResult, finalize, listDrawGivers, personalResult} from "./draw";

initializeApp();

async function activeActor(request: CallableRequest<unknown>) {
  requireLocal();
  const actor = requestActor(request);
  const token = request.rawRequest.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) throw new HttpsError("unauthenticated", "Inicia sesión para continuar.");
  try {
    await getAuth().verifyIdToken(token, true);
  } catch (error) {
    const code = (error as {code?: unknown}).code;
    if (code === "auth/user-disabled" || code === "auth/user-not-found" ||
        code === "auth/id-token-revoked" || code === "auth/id-token-expired") {
      throw new HttpsError("unauthenticated", "Inicia sesión de nuevo para continuar.");
    }
    throw error;
  }
  return actor;
}

async function safe<T>(operation: () => Promise<T>): Promise<T> {
  try {
    return await operation();
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    throw new HttpsError("internal", "No se pudo completar la operación. Inténtalo de nuevo.");
  }
}

export const finalizeDraw = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  return finalize(getFirestore(), actor, drawRequest(request.data, "none"));
}));

export const getMyDrawResult = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  const location = drawRequest(request.data, "giver");
  return personalResult(getFirestore(), actor, location, location.giverId!);
}));

export const revealDraw = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  const location = drawRequest(request.data, "admin");
  return administrativeResult(getFirestore(), actor, location, location.giverId);
}));

export const getDrawGivers = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  return listDrawGivers(getFirestore(), actor, drawRequest(request.data, "none"));
}));
