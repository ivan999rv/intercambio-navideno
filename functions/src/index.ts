import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {drawRequest, requestActor, requireLocal} from "./access";
import {finalize, listDrawGivers, listOwnGifts, participantPreferences, personalResult, revealAssignment, validateDraw} from "./draw";
import {deleteExchange as removeExchange} from "./exchange-deletion";
import {groupAccessRequest, manageGroupAccess as updateGroupAccess} from "./group-access";
import {inclusionRequest, manageInclusion as updateInclusion} from "./inclusion";
import {platformAction} from "./platform";
import {resourceAction} from "./platform-resources";

initializeApp();

export const managePlatform = onCall({region: "us-central1"}, (request) => safe(async () =>
  platformAction(getFirestore(), await activeActor(request), request.data)));

export const manageResources = onCall({region: "us-central1"}, (request) => safe(async () =>
  resourceAction(getFirestore(), await activeActor(request), request.data)));

export const manageInclusion = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  return updateInclusion(getFirestore(), actor, inclusionRequest(request.data));
}));

async function activeActor(request: CallableRequest<unknown>) {
  requireLocal();
  const actor = requestActor(request);
  const token = request.rawRequest.get("authorization")?.match(/^Bearer (\S+)$/i)?.[1];
  if (!token) throw new HttpsError("unauthenticated", "Inicia sesión para continuar.");
  try {
    await getAuth().verifyIdToken(token, true);
  } catch (error) {
    const code = (error as {code?: unknown}).code;
    if (code === "auth/user-disabled" || code === "auth/user-not-found" || code === "auth/id-token-revoked") {
      throw new HttpsError("unauthenticated", "La sesión ya no está activa. Inicia sesión de nuevo.",
        {reason: "session-ended"});
    }
    if (code === "auth/id-token-expired" || code === "auth/invalid-id-token") {
      throw new HttpsError("unauthenticated", "Es necesario renovar la sesión.", {reason: "token-stale"});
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
  return personalResult(getFirestore(), actor, location, location.giverId!, location.includeProfile);
}));

export const getMyDrawGifts = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  return listOwnGifts(getFirestore(), actor, drawRequest(request.data, "none"));
}));

export const manageGroupAccess = onCall({region: "us-central1"}, (request) => safe(async () =>
  updateGroupAccess(getFirestore(), await activeActor(request), groupAccessRequest(request.data))));

export const revealDraw = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  const location = drawRequest(request.data, "individual");
  return revealAssignment(getFirestore(), actor, location, location.giverId!);
}));
export const getDrawGivers = onCall({region: "us-central1"}, (request) => safe(async () =>
  listDrawGivers(getFirestore(), await activeActor(request), drawRequest(request.data, "none"))));

export const checkDraw = onCall({region: "us-central1"}, (request) => safe(async () =>
  validateDraw(getFirestore(), await activeActor(request), drawRequest(request.data, "none"))));

export const getParticipantPreferences = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  const location = drawRequest(request.data, "individual");
  return participantPreferences(getFirestore(), actor, location, location.giverId!);
}));

export const deleteExchange = onCall({region: "us-central1", timeoutSeconds: 240}, (request) => safe(async () =>
  removeExchange(getFirestore(), await activeActor(request), drawRequest(request.data, "none"))));
