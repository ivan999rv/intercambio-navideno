import {getAuth} from "firebase-admin/auth";
import {FieldPath, FieldValue, Timestamp, type DocumentSnapshot, type Firestore, type Query, type Transaction} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, validId} from "./access";
import {activeExchanges, applyLimitPatch, effectiveLimits, limitKeys, limits, mexicoCalendarDay, overrides, parseLimits} from "./platform-limits";
import {registrationCapacity} from "./registration";

export const accessRef = (db: Firestore, uid: string) => db.collection("platformAccess").doc(uid);
export const adminRef = (db: Firestore, uid: string) => db.collection("platformAdmins").doc(uid);
export const settingsRef = (db: Firestore) => db.collection("platformSettings").doc("limits");
const requests = (db: Firestore) => db.collection("platformRequests");
const audit = (db: Firestore) => db.collection("platformAudit");
const day = 86400000;
const stamp = () => FieldValue.serverTimestamp();

export function dataObject(value: unknown): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) {
    throw new HttpsError("invalid-argument", "Solicitud inválida.");
  }
  return value as Record<string, unknown>;
}
export function boundedText(value: unknown, max: number, required = false): string {
  if (typeof value !== "string" || [...value.trim()].length > max || (required && !value.trim())) {
    throw new HttpsError("invalid-argument", "Completa los campos con valores válidos.");
  }
  return value.trim();
}
export function mode(value: unknown): "none" | "once" | "permanent" {
  return value === "once" || value === "permanent" ? value : "none";
}
function grant(value: unknown) {
  if (value !== "once" && value !== "permanent") throw new HttpsError("invalid-argument", "Selecciona una autorización.");
  return value;
}
function needAdmin(doc: DocumentSnapshot) {
  if (doc.get("active") !== true) throw new HttpsError("permission-denied", "Tu cuenta no tiene acceso a Superadministración.");
}
function rate(doc: DocumentSnapshot, field: string, seconds: number) {
  const last = doc.get(field);
  if (last instanceof Timestamp && Date.now() - last.toMillis() < seconds * 1000) {
    throw new HttpsError("resource-exhausted", "Espera un momento antes de repetir la operación.");
  }
}
function log(tx: Transaction, db: Firestore, actor: Actor, action: string, target: string | null, authorization: string,
    changes?: {before: Record<string, unknown>; after: Record<string, unknown>}) {
  tx.create(audit(db).doc(), {action, actorUid: actor.uid, targetUid: target, authorization, result: "success",
    createdAt: stamp(), ...(changes ? {changes} : {})});
}
function notice(tx: Transaction, db: Firestore, uid: string, type: string, reason?: string) {
  tx.create(db.collection("users").doc(uid).collection("notifications").doc(), {
    type, groupId: "", groupName: "", createdAt: stamp(), ...(reason ? {reason} : {}),
  });
}

async function requestAccess(db: Firestore, actor: Actor, data: Record<string, unknown>, cancel: boolean) {
  const why = cancel ? "" : boundedText(data.reason, 500, true);
  const ref = accessRef(db, actor.uid);
  const ticket = requests(db).doc();
  return db.runTransaction(async tx => {
    const [state, admin] = await tx.getAll(ref, adminRef(db, actor.uid));
    if (cancel) {
      const pending = state.get("pendingId");
      if (!validId(pending, 80)) throw new HttpsError("failed-precondition", "No tienes solicitudes pendientes.");
      const current = await tx.get(requests(db).doc(pending));
      if (current.get("uid") !== actor.uid || current.get("status") !== "pending") {
        throw new HttpsError("failed-precondition", "La solicitud ya fue resuelta.");
      }
      tx.update(current.ref, {status: "canceled", resolvedAt: stamp(), resolvedBy: actor.uid});
      tx.set(ref, {pendingId: null, requestStatus: "canceled", resolvedAt: stamp()}, {merge: true});
      return {status: "canceled"};
    }
    if (state.get("pendingId")) throw new HttpsError("already-exists", "Ya tienes una solicitud pendiente.");
    if (admin.get("active") === true || mode(state.get("mode")) !== "none") {
      throw new HttpsError("failed-precondition", "Tu cuenta ya tiene autorización.");
    }
    const lastRejected = state.get("lastRejected");
    if (lastRejected instanceof Timestamp && Date.now() - lastRejected.toMillis() < day) {
      throw new HttpsError("failed-precondition", "Puedes volver a solicitar autorización 24 horas después del rechazo.");
    }
    rate(state, "requestedAt", 60);
    const admins = await tx.get(db.collection("platformAdmins").where("active", "==", true).limit(30));
    tx.create(ticket, {uid: actor.uid, reason: why, status: "pending", createdAt: stamp()});
    tx.set(ref, {pendingId: ticket.id, requestStatus: "pending", requestedAt: stamp(), resolvedAt: null, decisionReason: null}, {merge: true});
    for (const recipient of admins.docs) notice(tx, db, recipient.id, "creationRequested");
    return {status: "pending"};
  });
}

async function resolveAccess(db: Firestore, actor: Actor, data: Record<string, unknown>, action: string) {
  const requestId = data.requestId;
  const decision = action === "approve" || action === "reject";
  const kind = action === "grant" || action === "approve" ? grant(data.mode) : "none";
  const reason = action === "reject" ? boundedText(data.reason ?? "", 500) : "";
  return db.runTransaction(async tx => {
    const admin = await tx.get(adminRef(db, actor.uid));
    needAdmin(admin);
    rate(admin, "lastMutation", 1);
    let ticket: DocumentSnapshot | undefined;
    if (decision) {
      if (!validId(requestId, 80)) throw new HttpsError("invalid-argument", "Solicitud inválida.");
      ticket = await tx.get(requests(db).doc(requestId));
      if (ticket.get("status") !== "pending") throw new HttpsError("failed-precondition", "La solicitud ya fue resuelta.");
    }
    const uid = decision ? ticket?.get("uid") : data.uid;
    if (!validId(uid, 128)) throw new HttpsError("invalid-argument", "Cuenta inválida.");
    if (uid === actor.uid) throw new HttpsError("permission-denied", "No puedes modificar tu propia autorización.");
    const [state, profile, otherAdmin] = await tx.getAll(accessRef(db, uid), db.collection("users").doc(uid), adminRef(db, uid));
    if (!profile.exists && action !== "reject") throw new HttpsError("not-found", "La cuenta no está registrada en Tocó.");
    if (otherAdmin.get("active") === true) throw new HttpsError("failed-precondition", "La cuenta ya tiene acceso global.");
    const previousMode = mode(state.get("mode"));
    if (!decision && data.expectedMode !== undefined && data.expectedMode !== previousMode) {
      throw new HttpsError("failed-precondition", "La autorización cambió. Actualiza la cuenta antes de guardar.");
    }
    if (decision && state.get("pendingId") !== ticket!.id) {
      throw new HttpsError("failed-precondition", "La solicitud ya fue resuelta.");
    }
    if (action === "grant" && validId(state.get("pendingId"), 80)) {
      ticket = await tx.get(requests(db).doc(state.get("pendingId")));
      if (ticket.get("status") !== "pending" || ticket.get("uid") !== uid) {
        throw new HttpsError("failed-precondition", "La solicitud ya fue resuelta.");
      }
    }
    if (action === "revoke" && mode(state.get("mode")) === "none") return {status: "unchanged"};
    if (action === "grant" && mode(state.get("mode")) === kind && !ticket) return {status: "unchanged"};
    if (kind !== "none") {
      const recipient = await getAuth().getUser(uid).catch(error => {
        if (error.code === "auth/user-not-found") throw new HttpsError("not-found", "La cuenta ya no está disponible.");
        throw error;
      });
      if (recipient.disabled || !recipient.emailVerified) {
        throw new HttpsError("failed-precondition", "La cuenta debe estar activa y verificada.");
      }
    }
    const rejected = action === "reject";
    const updated = rejected ? {} : {mode: kind, authorizationUpdatedAt: stamp()};
    if (ticket) {
      const status = rejected ? "rejected" : "approved";
      tx.update(ticket.ref, {status, authorization: kind, decisionReason: reason, resolvedAt: stamp(), resolvedBy: actor.uid});
      Object.assign(updated, {pendingId: null, requestStatus: status, resolvedAt: stamp(), decisionReason: reason,
        ...(rejected ? {lastRejected: stamp()} : {})});
    }
    tx.set(state.ref, updated, {merge: true});
    tx.update(admin.ref, {lastMutation: stamp()});
    log(tx, db, actor, action, uid, kind, {
      before: {authorization: previousMode}, after: {authorization: rejected ? previousMode : kind},
    });
    notice(tx, db, uid, rejected ? "creationRejected" : ticket ? "creationApproved" :
      action === "grant" ? "creationGranted" : "creationRevoked", reason);
    return {status: "saved"};
  });
}

const asMillis = (value: unknown) => value instanceof Timestamp ? value.toMillis() : null;
const pageSize = 15;

function identityText(value: unknown, length: number) {
  return typeof value === "string" ? [...value.trim()].slice(0, length).join("") : "";
}

async function identities(db: Firestore, values: unknown[]) {
  const uids = [...new Set(values.filter((uid): uid is string => validId(uid, 128)))];
  if (!uids.length) return new Map();
  const [profiles, accounts] = await Promise.all([
    db.getAll(...uids.map(uid => db.collection("users").doc(uid)), {fieldMask: ["displayName"]}),
    getAuth().getUsers(uids.map(uid => ({uid}))),
  ]);
  const byUid = new Map(accounts.users.map(account => [account.uid, account]));
  return new Map(profiles.map(profile => {
    const account = byUid.get(profile.id);
    return [profile.id, !account ? {name: "Cuenta eliminada", email: null, status: "deleted"} : {
      name: identityText(profile.get("displayName"), 120) || identityText(account.displayName, 120) || "Cuenta sin nombre",
      email: identityText(account.email, 254) || null,
      status: profile.exists ? "registered" : "incomplete",
    }];
  }));
}

function targetUid(data: Record<string, unknown>) {
  if (!validId(data.uid, 128)) throw new HttpsError("invalid-argument", "Cuenta inválida.");
  return data.uid;
}

async function updateUserLimits(db: Firestore, actor: Actor, data: Record<string, unknown>) {
  const uid = targetUid(data);
  const patch = parseLimits(dataObject(data.limits), true);
  return db.runTransaction(async tx => {
    const [admin, account, profile] = await tx.getAll(adminRef(db, actor.uid), accessRef(db, uid), db.collection("users").doc(uid));
    needAdmin(admin);
    if (!profile.exists) throw new HttpsError("not-found", "La cuenta no está registrada en Tocó.");
    const before = overrides(account.get("limits"));
    const after = applyLimitPatch(before, patch);
    if (limitKeys.every(key => before[key] === after[key])) return {status: "unchanged"};
    rate(admin, "lastMutation", 1);
    if (!Object.keys(after).length) tx.update(account.ref, {limits: FieldValue.delete()});
    else tx.set(account.ref, {limits: after}, {mergeFields: ["limits"]});
    tx.update(admin.ref, {lastMutation: stamp()});
    log(tx, db, actor, "userLimits", uid, mode(account.get("mode")), {before: {limits: before}, after: {limits: after}});
    return {status: "saved"};
  });
}

async function userPolicy(db: Firestore, uid: string) {
  const [settings, account, admin, profile] = await db.getAll(
    settingsRef(db), accessRef(db, uid), adminRef(db, uid), db.collection("users").doc(uid),
  );
  if (!profile.exists) throw new HttpsError("not-found", "La cuenta no está registrada en Tocó.");
  const groups = await db.collection("groups").where("ownerUid", "==", uid).count().get();
  return {authorization: mode(account.get("mode")), globalAdmin: admin.get("active") === true,
    general: limits(settings), custom: overrides(account.get("limits")), effective: effectiveLimits(settings, account),
    groups: groups.data().count};
}

async function userUsage(db: Firestore, uid: string, data: Record<string, unknown>) {
  let owned = db.collection("groups").where("ownerUid", "==", uid).orderBy(FieldPath.documentId());
  if (data.cursor !== undefined) {
    if (!validId(data.cursor, 80)) throw new HttpsError("invalid-argument", "Página inválida.");
    owned = owned.startAfter(data.cursor);
  }
  const page = await owned.limit(6).get();
  const today = mexicoCalendarDay(new Date());
  const groups = await Promise.all(page.docs.slice(0, 5).map(async group => {
    const active = activeExchanges(group.ref, today);
    const [count, examples] = await Promise.all([active.count().get(), active.orderBy("date").limit(3).get()]);
    const exchanges = await Promise.all(examples.docs.map(async exchange => ({
      name: identityText(exchange.get("name"), 80) || "Intercambio",
      participants: (await exchange.ref.collection("participants").count().get()).data().count,
    })));
    return {name: identityText(group.get("name"), 80) || "Grupo", active: count.data().count, exchanges};
  }));
  return {groups, cursor: page.size > 5 ? page.docs[4].id : null};
}

async function overview(db: Firestore) {
  const [users, groups, exchanges, creators, pending, configuration, registration] = await Promise.all([
    db.collection("users").count().get(), db.collection("groups").count().get(),
    db.collectionGroup("exchanges").count().get(), db.collection("platformAccess").where("mode", "in", ["once", "permanent"]).count().get(),
    requests(db).where("status", "==", "pending").count().get(), settingsRef(db).get(),
    db.doc("platformSettings/registration").get(),
  ]);
  return {users: users.data().count, groups: groups.data().count, exchanges: exchanges.data().count,
    creators: creators.data().count, pending: pending.data().count, limits: limits(configuration),
    registration: registrationCapacity(registration)};
}

function cursorFor(doc: DocumentSnapshot, field: string | null) {
  return field === null ? {id: doc.id} : {id: doc.id, value: doc.get(field)};
}

async function listUsers(db: Firestore, data: Record<string, unknown>) {
  const search = boundedText(data.search ?? "", 120);
  const field = search ? (data.field === "email" ? "email" : "displayName") : null;
  const filter = data.filter;
  let query: Query = db.collection("users");
  if (field) {
    query = query.where(field, ">=", search).where(field, "<=", search + "\uf8ff").orderBy(field);
  }
  query = query.orderBy(FieldPath.documentId());
  if (data.cursor) {
    const cursor = dataObject(data.cursor);
    if (!validId(cursor.id, 128)) throw new HttpsError("invalid-argument", "Página inválida.");
    query = field ? query.startAfter(boundedText(cursor.value, 254), cursor.id) : query.startAfter(cursor.id);
  }
  const batch = await query.limit(pageSize + 1).get();
  const visible = batch.docs.slice(0, pageSize);
  const [states, roles, configuration] = visible.length ? await Promise.all([
    db.getAll(...visible.map(doc => accessRef(db, doc.id))),
    db.getAll(...visible.map(doc => adminRef(db, doc.id))),
    settingsRef(db).get(),
  ]) : [[], [], null] as const;
  const matching = visible.flatMap((doc, i) => {
    const authorization = mode(states[i].get("mode"));
    return !["once", "permanent", "none"].includes(filter as string) || filter === authorization ?
      [{doc, authorization, state: states[i], globalAdmin: roles[i].get("active") === true}] : [];
  });
  const items = await Promise.all(matching.map(async ({doc, authorization, state, globalAdmin}) => ({
    uid: doc.id, name: identityText(doc.get("displayName"), 120), email: identityText(doc.get("email"), 254),
    createdAt: asMillis(doc.get("createdAt")), authorization, requestStatus: state.get("requestStatus") ?? null,
    globalAdmin, groupLimit: globalAdmin ? null : effectiveLimits(configuration!, state).groups,
    customLimits: Object.keys(overrides(state.get("limits"))).length,
    groups: (await db.collection("groups").where("ownerUid", "==", doc.id).count().get()).data().count,
  })));
  return {items, cursor: batch.size > pageSize ? cursorFor(visible[visible.length - 1], field) : null};
}

async function listEvents(db: Firestore, data: Record<string, unknown>, history: boolean) {
  let query: Query = history ? audit(db) : requests(db);
  if (!history && data.pending === true) query = query.where("status", "==", "pending");
  if (!history && validId(data.uid, 128)) query = query.where("uid", "==", data.uid);
  query = query.orderBy("createdAt", "desc").orderBy(FieldPath.documentId());
  if (data.cursor) {
    const cursor = dataObject(data.cursor);
    if (!validId(cursor.id, 128) || typeof cursor.seconds !== "number" ||
        !Number.isInteger(cursor.seconds) || cursor.seconds < 0 || cursor.seconds > 253402300799 ||
        typeof cursor.nanos !== "number" || !Number.isInteger(cursor.nanos) || cursor.nanos < 0 || cursor.nanos >= 1000000000) {
      throw new HttpsError("invalid-argument", "Página inválida.");
    }
    query = query.startAfter(new Timestamp(cursor.seconds, cursor.nanos), cursor.id);
  }
  const page = await query.limit(pageSize + 1).get();
  const docs = page.docs.slice(0, pageSize);
  const identity = await identities(db, docs.flatMap(doc => history ? [doc.get("actorUid"), doc.get("targetUid")] : [doc.get("uid")]));
  const items = docs.map(doc => {
    const createdAt = asMillis(doc.get("createdAt"));
    if (history) {
      const actorUid = doc.get("actorUid") ?? null;
      const targetUid = doc.get("targetUid") ?? null;
      return {id: doc.id, action: doc.get("action"), authorization: doc.get("authorization") ?? null,
        result: doc.get("result") ?? null, changes: doc.get("changes") ?? null, createdAt,
        actorUid, targetUid, actor: identity.get(actorUid) ?? null, target: identity.get(targetUid) ?? null};
    }
    const uid = doc.get("uid") ?? null;
    return {id: doc.id, uid, requester: identity.get(uid) ?? null, status: doc.get("status"), reason: doc.get("reason") ?? null,
      authorization: doc.get("authorization") ?? null, decisionReason: doc.get("decisionReason") ?? null,
      createdAt, resolvedAt: asMillis(doc.get("resolvedAt"))};
  });
  const last = docs[docs.length - 1];
  const time = last?.get("createdAt") as Timestamp | undefined;
  return {items, cursor: page.size > pageSize && time ? {id: last.id, seconds: time.seconds, nanos: time.nanoseconds} : null};
}

export async function platformAction(db: Firestore, actor: Actor, value: unknown) {
  const data = dataObject(value);
  const action = data.action;
  if (action === "request" || action === "cancel") return requestAccess(db, actor, data, action === "cancel");
  if (action === "grant" || action === "revoke" || action === "approve" || action === "reject") {
    return resolveAccess(db, actor, data, action);
  }
  if (action === "userLimits") return updateUserLimits(db, actor, data);
  if (action === "limits") {
    const next = parseLimits(dataObject(data.limits), false);
    return db.runTransaction(async tx => {
      const [admin, current] = await tx.getAll(adminRef(db, actor.uid), settingsRef(db));
      needAdmin(admin);
      rate(admin, "lastMutation", 1);
      tx.set(settingsRef(db), {...next, updatedAt: stamp()});
      tx.update(admin.ref, {lastMutation: stamp()});
      log(tx, db, actor, "limits", null, "none", {before: {limits: limits(current)}, after: {limits: next}});
      return {status: "saved"};
    });
  }
  needAdmin(await adminRef(db, actor.uid).get());
  switch (action) {
    case "overview": return overview(db);
    case "users": return listUsers(db, data);
    case "userPolicy": return userPolicy(db, targetUid(data));
    case "userUsage": return userUsage(db, targetUid(data), data);
    case "requests": return listEvents(db, data, false);
    case "history": return listEvents(db, data, true);
    default: throw new HttpsError("invalid-argument", "Operación inválida.");
  }
}
