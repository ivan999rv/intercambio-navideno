import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {getFirestore, Timestamp, type DocumentSnapshot} from "firebase-admin/firestore";
import {onDocumentCreated, onDocumentWritten} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {drawRequest, requestActor, requireLocal, validId} from "./access";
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

export const managePlatform = onCall({region: "us-central1"}, (request) => safe(async () =>
  platformAction(getFirestore(), await activeActor(request), request.data)));

export const manageResources = onCall({region: "us-central1"}, (request) => safe(async () =>
  resourceAction(getFirestore(), await activeActor(request), request.data)));

export const manageInclusion = onCall({region: "us-central1"}, (request) => safe(async () => {
  const actor = await activeActor(request);
  return updateInclusion(getFirestore(), actor, inclusionRequest(request.data));
}));

async function activeActor(request: CallableRequest<unknown>, notifications = false) {
  if (notifications) notificationRuntime();
  else requireLocal();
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

export const manageNotifications = onCall({region: "us-central1"}, request => safe(async () => {
  const actor = await activeActor(request, true);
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
      return action === "open" ? openNotice(db, actor.uid, data.id) : acceptAccountInvitation(db, actor, data.id);
    default: throw new HttpsError("invalid-argument", "Operación de notificaciones desconocida.");
  }
}));

const firestoreEvent = {region: "us-central1", retry: true, timeoutSeconds: 120} as const;

export const publishNotificationEvent = onDocumentCreated({...firestoreEvent, document: "notificationEvents/{id}"}, async event => {
  notificationRuntime();
  if (event.data) await fanoutActivity(getFirestore(), event.data.ref);
});

export const deliverAndroidNotification = onDocumentCreated({...firestoreEvent, document: "users/{uid}/notifications/{id}"}, async event => {
  await deliverNotice(getFirestore(), event.params.uid, event.params.id);
});

function giftChangeTime(snapshot: DocumentSnapshot | undefined, eventTime: string) {
  return snapshot?.updateTime ?? Timestamp.fromDate(new Date(eventTime));
}

function basicGiftChange(before?: DocumentSnapshot, after?: DocumentSnapshot) {
  return before?.exists && after?.exists && (before.get("displayName") !== after.get("displayName") || before.get("age") !== after.get("age"));
}

export const onPersonalGiftChanged = onDocumentWritten({...firestoreEvent, document: "users/{uid}/personal/gifts"}, async event => {
  notificationRuntime();
  await notifyPaperChanges(getFirestore(), {recipientId: `account_${event.params.uid}`, at: giftChangeTime(event.data?.after, event.time)});
});

export const onDependentGiftChanged = onDocumentWritten({...firestoreEvent,
  document: "users/{uid}/dependents/{dependentId}/personal/gifts"}, async event => {
  notificationRuntime();
  await notifyPaperChanges(getFirestore(), {recipientId: `linked_${event.params.uid}_${event.params.dependentId}`,
    at: giftChangeTime(event.data?.after, event.time)});
});

export const onAccountNameChanged = onDocumentWritten({...firestoreEvent, document: "users/{uid}"}, async event => {
  notificationRuntime();
  if (!basicGiftChange(event.data?.before, event.data?.after)) return;
  await notifyPaperChanges(getFirestore(), {recipientId: `account_${event.params.uid}`, at: giftChangeTime(event.data?.after, event.time)});
});

export const onDependentDetailsChanged = onDocumentWritten({...firestoreEvent, document: "users/{uid}/dependents/{dependentId}"}, async event => {
  notificationRuntime();
  if (!basicGiftChange(event.data?.before, event.data?.after)) return;
  await notifyPaperChanges(getFirestore(), {recipientId: `linked_${event.params.uid}_${event.params.dependentId}`,
    at: giftChangeTime(event.data?.after, event.time)});
});

export const onExchangeGiftChanged = onDocumentWritten({...firestoreEvent,
  document: "groups/{groupId}/exchanges/{exchangeId}/participants/{participantId}/private/preferences"}, async event => {
  notificationRuntime();
  const {groupId, exchangeId, participantId} = event.params;
  await notifyPaperChanges(getFirestore(), {recipientId: participantId, location: {groupId, exchangeId},
    at: giftChangeTime(event.data?.after, event.time)});
});

async function notificationTick(now: Date, includeReminders = true) {
  const db = getFirestore();
  const timestamp = Timestamp.fromDate(now);
  const reminders = includeReminders ? await runReminders(db, now) : 0;
  const activities = await resumeActivity(db, timestamp);
  const queued = await resumePush(db, timestamp);
  return {reminders, activities, queued};
}

export const runNotificationSchedule = onSchedule({region: "us-central1", schedule: "0 * * * *", timeZone: "America/Mexico_City",
  timeoutSeconds: 300}, async event => {
  if (notificationRuntime() !== "live") return;
  const now = new Date();
  const slot = Math.floor(Date.parse(event.scheduleTime) / 3_600_000);
  await notificationTick(now, slot === Math.floor(now.getTime() / 3_600_000));
});

export const testNotificationClock = onCall({region: "us-central1", timeoutSeconds: 120}, request => safe(async () => {
  requireLocal();
  if (process.env.GCLOUD_PROJECT !== "demo-toco-reglas" ||
      process.env.FIRESTORE_EMULATOR_HOST !== "127.0.0.1:18080" ||
      process.env.FIREBASE_AUTH_EMULATOR_HOST !== "127.0.0.1:19099") {
    throw new HttpsError("failed-precondition", "El reloj de pruebas requiere los emuladores aislados.");
  }
  const actor = await activeActor(request);
  if ((await getFirestore().collection("platformAdmins").doc(actor.uid).get()).get("active") !== true) {
    throw new HttpsError("permission-denied", "No puedes ejecutar las pruebas de recordatorios.");
  }
  const {now} = dataObject(request.data);
  if (typeof now !== "number" || !Number.isSafeInteger(now) || now < Date.UTC(2000, 0, 1) || now >= Date.UTC(2200, 0, 1)) {
    throw new HttpsError("invalid-argument", "Fecha de prueba inválida.");
  }
  return notificationTick(new Date(now));
}));
