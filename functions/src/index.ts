import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore, Timestamp, type DocumentSnapshot} from "firebase-admin/firestore";
import {onDocumentCreated, onDocumentWritten} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {beforeUserCreated} from "firebase-functions/v2/identity";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {drawRequest, requestActor, validId} from "./access";
import {callableOptions, deletionOptions, drawOptions, eventOptions, processEvent, requireWorkspace, scheduleOptions, workspaceRuntime} from "./runtime";
import {reserveRequest, type requestPolicies} from "./request-quota";
import {admitRegistration, prepareRegistration, registrationPolicy} from "./registration";
import {finalize, listDrawGivers, listOwnGifts, notifyPaperChanges, participantPreferences, personalResult,
  revealAssignment, runReminders, validateDraw} from "./draw";
import {deleteExchange as removeExchange} from "./exchange-deletion";
import {groupAccessRequest, manageGroupAccess as updateGroupAccess} from "./group-access";
import {inclusionRequest, manageInclusion as updateInclusion} from "./inclusion";
import {dataObject, platformAction} from "./platform";
import {resourceAction} from "./platform-resources";
import {acceptAccountInvitation, inviteAccount} from "./account-invitations";
import {openNotice} from "./notification-access";
import {fanoutActivity, resumeActivity} from "./notification-events";
import {attachDevice, detachDevice, readPush, settingsRef, updatePush} from "./push-devices";
import {deliverNotice, notificationRuntime, resumePush} from "./push-delivery";

initializeApp();

function registrationRuntime() {
  const mode = requireWorkspace();
  return mode === "production" || (process.env.GCLOUD_PROJECT === "demo-toco-reglas" &&
    process.env.FIRESTORE_EMULATOR_HOST === "127.0.0.1:18080" && process.env.TOCO_TEST_REGISTRATION === "true");
}

export const authorizeRegistration = onCall(callableOptions, request => safe(async () => {
  if (!registrationRuntime()) throw new HttpsError("failed-precondition", "El registro privado no está habilitado en este entorno.");
  const {code, email} = dataObject(request.data);
  return prepareRegistration(getFirestore(), code, email);
}));

export const admitNewAccount = beforeUserCreated({region: "us-central1", memory: "256MiB", cpu: 1,
  minInstances: 0, maxInstances: 2, concurrency: 20, timeoutSeconds: 7}, async event => {
  if (!registrationRuntime()) return;
  if (!event.data) throw new HttpsError("failed-precondition", "Necesitas una invitación válida para registrarte.");
  await safe(() => admitRegistration(getFirestore(), event.data!.uid, event.data!.email));
});

export const managePlatform = onCall(callableOptions, request => safe(async () => {
  const actor = await limitedActor(request, "administrative");
  const data = dataObject(request.data);
  if (data.action === "registrationPolicy") return registrationPolicy(getFirestore(), actor.uid);
  if (data.action === "updateRegistrationPolicy") return registrationPolicy(getFirestore(), actor.uid,
    {maximum: data.maximum, open: data.open});
  return platformAction(getFirestore(), actor, data);
}));

export const manageResources = onCall(callableOptions, (request) => safe(async () => {
  const actor = await activeActor(request);
  if (dataObject(request.data).action === "selection") await reserveRequest(getFirestore(), actor.uid, "participants");
  return resourceAction(getFirestore(), actor, request.data);
}));

export const manageInclusion = onCall(callableOptions, (request) => safe(async () => {
  const actor = await activeActor(request);
  return updateInclusion(getFirestore(), actor, inclusionRequest(request.data));
}));

export async function activeActor(request: CallableRequest<unknown>) {
  requireWorkspace();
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

async function limitedActor(request: CallableRequest<unknown>, limit: keyof typeof requestPolicies) {
  const actor = await activeActor(request);
  await reserveRequest(getFirestore(), actor.uid, limit);
  return actor;
}

export async function safe<T>(operation: () => Promise<T>): Promise<T> {
  try {
    return await operation();
  } catch (error) {
    if (error instanceof HttpsError) throw error;
    throw new HttpsError("internal", "No se pudo completar la operación. Inténtalo de nuevo.");
  }
}

export const finalizeDraw = onCall(drawOptions, (request) => safe(async () => {
  const actor = await limitedActor(request, "draw");
  return finalize(getFirestore(), actor, drawRequest(request.data, "none"));
}));

export const getMyDrawResult = onCall(callableOptions, (request) => safe(async () => {
  const actor = await limitedActor(request, "personal");
  const location = drawRequest(request.data, "giver");
  return personalResult(getFirestore(), actor, location, location.giverId!, location.includeProfile);
}));

export const getMyDrawGifts = onCall(callableOptions, (request) => safe(async () => {
  const actor = await limitedActor(request, "personal");
  return listOwnGifts(getFirestore(), actor, drawRequest(request.data, "none"));
}));

export const manageGroupAccess = onCall(callableOptions, (request) => safe(async () =>
  updateGroupAccess(getFirestore(), await activeActor(request), groupAccessRequest(request.data))));

export const revealDraw = onCall(callableOptions, (request) => safe(async () => {
  const actor = await limitedActor(request, "administrative");
  const location = drawRequest(request.data, "individual");
  return revealAssignment(getFirestore(), actor, location, location.giverId!);
}));
export const getDrawGivers = onCall(callableOptions, (request) => safe(async () =>
  listDrawGivers(getFirestore(), await limitedActor(request, "administrative"), drawRequest(request.data, "none"))));

export const checkDraw = onCall(drawOptions, (request) => safe(async () =>
  validateDraw(getFirestore(), await limitedActor(request, "draw"), drawRequest(request.data, "none"))));

export const getParticipantPreferences = onCall(callableOptions, (request) => safe(async () => {
  const actor = await limitedActor(request, "administrative");
  const location = drawRequest(request.data, "individual");
  return participantPreferences(getFirestore(), actor, location, location.giverId!);
}));

export const deleteExchange = onCall(deletionOptions, (request) => safe(async () =>
  removeExchange(getFirestore(), await limitedActor(request, "deletion"), drawRequest(request.data, "none"))));

export const manageNotifications = onCall(callableOptions, request => safe(async () => {
  const actor = await activeActor(request);
  const db = getFirestore();
  const {action, ...data} = dataObject(request.data);
  switch (action) {
    case "settings": return readPush((await settingsRef(db, actor.uid).get()).data());
    case "update": return updatePush(db, actor.uid, data);
    case "attach": return attachDevice(db, actor.uid, data, notificationRuntime() === "mock");
    case "detach": return {detached: await detachDevice(db, actor.uid, data.installation, data.binding)};
    case "invite": return inviteAccount(db, actor, data);
    case "open":
    case "acceptInvitation":
      if (!validId(data.id, 64)) throw new HttpsError("invalid-argument", "Notificación inválida.");
      if (action === "open") await reserveRequest(db, actor.uid, "personal");
      return action === "open" ? openNotice(db, actor.uid, data.id) : acceptAccountInvitation(db, actor, data.id);
    default: throw new HttpsError("invalid-argument", "Operación de notificaciones desconocida.");
  }
}));

export const publishNotificationEvent = onDocumentCreated({...eventOptions, document: "notificationEvents/{id}"}, event => processEvent(event.time, async () => {
  if (event.data) await fanoutActivity(getFirestore(), event.data.ref);
}));

export const deliverAndroidNotification = onDocumentCreated({...eventOptions, document: "users/{uid}/notifications/{id}"}, event => processEvent(event.time, async () => {
  await deliverNotice(getFirestore(), event.params.uid, event.params.id);
}));

function giftChangeTime(snapshot: DocumentSnapshot | undefined, eventTime: string) {
  return snapshot?.updateTime ?? Timestamp.fromDate(new Date(eventTime));
}

function basicGiftChange(before?: DocumentSnapshot, after?: DocumentSnapshot) {
  return before?.exists && after?.exists && (before.get("displayName") !== after.get("displayName") || before.get("age") !== after.get("age"));
}

export const onPersonalGiftChanged = onDocumentWritten({...eventOptions, document: "users/{uid}/personal/gifts"}, event => processEvent(event.time, async () => {
  await notifyPaperChanges(getFirestore(), {recipientId: `account_${event.params.uid}`, at: giftChangeTime(event.data?.after, event.time)});
}));

export const onDependentGiftChanged = onDocumentWritten({...eventOptions,
  document: "users/{uid}/dependents/{dependentId}/personal/gifts"}, event => processEvent(event.time, async () => {
  await notifyPaperChanges(getFirestore(), {recipientId: `linked_${event.params.uid}_${event.params.dependentId}`,
    at: giftChangeTime(event.data?.after, event.time)});
}));

export const onAccountNameChanged = onDocumentWritten({...eventOptions, document: "users/{uid}"}, event => processEvent(event.time, async () => {
  if (!basicGiftChange(event.data?.before, event.data?.after)) return;
  await notifyPaperChanges(getFirestore(), {recipientId: `account_${event.params.uid}`, at: giftChangeTime(event.data?.after, event.time)});
}));

export const onDependentDetailsChanged = onDocumentWritten({...eventOptions, document: "users/{uid}/dependents/{dependentId}"}, event => processEvent(event.time, async () => {
  if (!basicGiftChange(event.data?.before, event.data?.after)) return;
  await notifyPaperChanges(getFirestore(), {recipientId: `linked_${event.params.uid}_${event.params.dependentId}`,
    at: giftChangeTime(event.data?.after, event.time)});
}));

export const onExchangeGiftChanged = onDocumentWritten({...eventOptions,
  document: "groups/{groupId}/exchanges/{exchangeId}/participants/{participantId}/private/preferences"}, event => processEvent(event.time, async () => {
  const {groupId, exchangeId, participantId} = event.params;
  await notifyPaperChanges(getFirestore(), {recipientId: participantId, location: {groupId, exchangeId},
    at: giftChangeTime(event.data?.after, event.time)});
}));

export async function notificationTick(now: Date, includeReminders = true) {
  const db = getFirestore();
  const timestamp = Timestamp.fromDate(now);
  const reminders = includeReminders ? await runReminders(db, now) : 0;
  const activities = await resumeActivity(db, timestamp);
  const queued = await resumePush(db, timestamp);
  return {reminders, activities, queued};
}

export const runNotificationSchedule = onSchedule({...scheduleOptions, schedule: "0 * * * *", timeZone: "America/Mexico_City",
  retryCount: 0}, async event => {
  if (workspaceRuntime() !== "production") return;
  const now = new Date();
  const slot = Math.floor(Date.parse(event.scheduleTime) / 3_600_000);
  await notificationTick(now, slot === Math.floor(now.getTime() / 3_600_000));
});
