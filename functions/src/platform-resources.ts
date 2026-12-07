import {FieldValue, Timestamp, type Firestore, type Transaction, type DocumentReference} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, validId} from "./access";
import {accessRef, adminRef, boundedText, dataObject, mode, settingsRef} from "./platform";
import {activeExchanges, effectiveLimits, mexicoCalendarDay} from "./platform-limits";
import {maxParticipants} from "./matching";
import {enqueueActivity} from "./notification-events";

const stamp = () => FieldValue.serverTimestamp();
const editable = ["draft", "open", "closed"];
export {mexicoCalendarDay} from "./platform-limits";
const denied = () => new HttpsError("permission-denied", "No tienes permiso para administrar este grupo.");
const exhausted = (message: string) => new HttpsError("resource-exhausted", message);
const groupKey = (value: unknown): value is string => typeof value === "string" && /^[a-zA-Z0-9]{20}$/.test(value);
const same = (a: unknown, b: unknown) => a instanceof Timestamp && b instanceof Timestamp && a.isEqual(b);

async function requireManager(tx: Transaction, group: DocumentReference, uid: string) {
  const [stored, member] = await tx.getAll(group, group.collection("members").doc(uid));
  const role = member.get("role");
  const ownerUid = stored.get("ownerUid");
  if (!validId(ownerUid, 128) || member.get("uid") !== uid || !(role === "admin" || (role === "owner" && ownerUid === uid))) {
    throw denied();
  }
  return ownerUid;
}

async function createGroup(db: Firestore, actor: Actor, data: Record<string, unknown>) {
  const id = data.id;
  if (!groupKey(id)) throw new HttpsError("invalid-argument", "Identificador de grupo inválido.");
  const name = boundedText(data.name, 80, true);
  const description = boundedText(data.description, 500);
  const group = db.collection("groups").doc(id);
  const profile = db.collection("users").doc(actor.uid);
  const operation = profile.collection("groupCreations").doc(id);
  const lock = db.collection("platformLocks").doc("owner_" + actor.uid);
  return db.runTransaction(async tx => {
    const [role, authorization, configuration, account, previous, mutex, already] = await tx.getAll(
      adminRef(db, actor.uid), accessRef(db, actor.uid), settingsRef(db), profile, operation, lock, group,
    );
    if (previous.exists && already.get("ownerUid") === actor.uid) return {id};
    if (already.exists || previous.exists) throw new HttpsError("already-exists", "Este grupo ya está registrado.");
    const isAdmin = role.get("active") === true;
    const kind = mode(authorization.get("mode"));
    if (!isAdmin && kind === "none") {
      throw new HttpsError("permission-denied", "Solicita autorización para crear un grupo.", {reason: "creation-authorization"});
    }
    const displayName = (account.get("displayName") as string | undefined)?.trim() || "Integrante";
    if (!isAdmin) {
      const max = effectiveLimits(configuration, authorization).groups;
      const owned = await tx.get(db.collection("groups").where("ownerUid", "==", actor.uid).limit(max));
      if (owned.size >= max) throw exhausted("Alcanzaste el límite de grupos de tu cuenta.");
    } else {
      const last = mutex.get("updatedAt");
      if (last instanceof Timestamp && Date.now() - last.toMillis() < 750) {
        throw exhausted("Espera un momento antes de crear otro grupo.");
      }
    }
    tx.set(lock, {updatedAt: stamp()});
    tx.create(group, {ownerUid: actor.uid, name, description, createdAt: stamp(), updatedAt: stamp()});
    tx.create(group.collection("members").doc(actor.uid), {uid: actor.uid, role: "owner", displayName, joinedAt: stamp()});
    tx.create(profile.collection("memberships").doc(id), {groupId: id, joinedAt: stamp()});
    tx.create(operation, {createdAt: stamp()});
    if (!isAdmin && kind === "once") tx.update(authorization.ref, {mode: "none", consumedAt: stamp()});
    return {id};
  });
}

async function editExchange(db: Firestore, actor: Actor, data: Record<string, unknown>, creating: boolean) {
  const groupId = data.groupId;
  const id = data.exchangeId;
  if (!groupKey(groupId) || !validId(id, 80)) throw new HttpsError("invalid-argument", "Intercambio inválido.");
  const name = boundedText(data.name, 80, true);
  const description = boundedText(data.description, 500);
  const rawDate = data.date;
  if (typeof rawDate !== "number" || !Number.isSafeInteger(rawDate) || rawDate % 86400000 !== 0 ||
      rawDate < Date.UTC(1900, 0, 1) || rawDate >= Date.UTC(2200, 0, 1)) {
    throw new HttpsError("invalid-argument", "Elige una fecha válida.");
  }
  const budget = data.budgetCents;
  if (budget != null && (typeof budget !== "number" || !Number.isSafeInteger(budget) || budget < 1 || budget > 100000000)) {
    throw new HttpsError("invalid-argument", "El presupuesto está fuera del intervalo permitido.");
  }
  const group = db.collection("groups").doc(groupId);
  const exchanges = group.collection("exchanges");
  const exchange = exchanges.doc(id);
  const lock = db.collection("platformLocks").doc("exchange_" + groupId);
  const today = mexicoCalendarDay(new Date());
  const noticeId = db.collection("notificationEvents").doc().id;
  return db.runTransaction(async tx => {
    const ownerUid = await requireManager(tx, group, actor.uid);
    const [previous, configuration, owner, deletion] = await tx.getAll(exchange, settingsRef(db), accessRef(db, ownerUid),
      group.collection("exchangeDeletions").doc(id), lock);
    if (creating && (previous.exists || deletion.exists)) {
      if (previous.get("creatorUid") === actor.uid && !deletion.exists) return {id};
      throw new HttpsError("already-exists", "Este intercambio ya está registrado.");
    }
    if (!creating && (!previous.exists || !editable.includes(previous.get("status")))) {
      throw new HttpsError("failed-precondition", "El intercambio ya no admite cambios.");
    }
    const date = Timestamp.fromMillis(rawDate);
    const oldDate = previous.get("date");
    const dateChanged = !same(oldDate, date);
    const changed = dateChanged || name !== previous.get("name") || description !== previous.get("description") ||
      (budget ?? null) !== (previous.get("budgetCents") ?? null);
    if (!creating && !changed) return {id};
    const wasActive = oldDate instanceof Timestamp && oldDate.toMillis() >= today;
    if (rawDate >= today && (creating || !wasActive)) {
      const max = effectiveLimits(configuration, owner).exchanges;
      const current = await tx.get(activeExchanges(group, today).limit(max));
      if (current.size >= max) throw exhausted(`El grupo alcanzó su límite de intercambios activos (${max}).`);
    }
    tx.set(lock, {updatedAt: stamp()});
    if (creating) {
      tx.create(exchange, {name, description, date, status: "draft", creatorUid: actor.uid,
        createdAt: stamp(), updatedAt: stamp(), ...(budget == null ? {} : {budgetCents: budget})});
    } else {
      tx.update(exchange, {name, description, date, updatedAt: stamp(), budgetCents: budget ?? FieldValue.delete()});
    }
    enqueueActivity(tx, db, noticeId, {type: creating ? "exchangeCreated" : dateChanged ? "exchangeRescheduled" : "exchangeEdited",
      groupId, actorUid: actor.uid, exchangeId: id, exchangeName: name});
    return {id};
  });
}

async function cancelExchange(db: Firestore, actor: Actor, data: Record<string, unknown>) {
  const {groupId, exchangeId} = data;
  if (!groupKey(groupId) || !validId(exchangeId, 80)) throw new HttpsError("invalid-argument", "Intercambio inválido.");
  const group = db.collection("groups").doc(groupId);
  const exchange = group.collection("exchanges").doc(exchangeId);
  const notice = db.collection("notificationEvents").doc();
  return db.runTransaction(async (tx) => {
    await requireManager(tx, group, actor.uid);
    const current = await tx.get(exchange);
    if (current.get("status") === "canceled") return {id: exchangeId};
    if (!editable.includes(current.get("status"))) {
      throw new HttpsError("failed-precondition", "El intercambio ya no admite cambios.");
    }
    tx.update(exchange, {status: "canceled", updatedAt: stamp()});
    enqueueActivity(tx, db, notice.id, {type: "exchangeCanceled", groupId, actorUid: actor.uid,
      exchangeId, exchangeName: current.get("name")});
    return {id: exchangeId};
  });
}

function participantIds(value: unknown): string[] {
  if (!Array.isArray(value) || value.length > 250 ||
      !value.every(id => validId(id, 157) && /^(account|linked)_.+/.test(id))) {
    throw new HttpsError("invalid-argument", "La selección de participantes no es válida.");
  }
  return [...new Set<string>(value)];
}

async function selection(db: Firestore, actor: Actor, data: Record<string, unknown>) {
  const {groupId, exchangeId} = data;
  if (!groupKey(groupId) || !validId(exchangeId, 80)) throw new HttpsError("invalid-argument", "Intercambio inválido.");
  const additions = participantIds(data.add);
  const removals = participantIds(data.remove);
  const group = db.collection("groups").doc(groupId);
  const exchange = group.collection("exchanges").doc(exchangeId);
  const participants = exchange.collection("participants");
  return db.runTransaction(async tx => {
    const ownerUid = await requireManager(tx, group, actor.uid);
    const [current, configuration, owner] = await tx.getAll(exchange, settingsRef(db), accessRef(db, ownerUid));
    if (!current.exists || !editable.includes(current.get("status"))) {
      throw new HttpsError("failed-precondition", "El intercambio ya no admite cambios.");
    }
    const before = await tx.get(participants.limit(501));
    if (before.size > 500) throw exhausted("Contacta con soporte para ajustar esta lista anterior.");
    const lookup = new Map(before.docs.map(doc => [doc.id, doc]));
    const finalIds = new Set(lookup.keys());
    const adding = new Set(additions);
    for (const id of removals) if (!adding.has(id)) finalIds.delete(id);
    for (const id of additions) finalIds.add(id);
    const includesNew = additions.some(id => !lookup.has(id));
    const max = effectiveLimits(configuration, owner).participants;
    if (includesNew && (finalIds.size > maxParticipants || (finalIds.size > max && finalIds.size > before.size))) {
      throw exhausted(`Este intercambio alcanzó su límite de participantes (${max}).`);
    }
    const eligible = await Promise.all(additions.map(async id => {
      const kind = id.startsWith("account_") ? "account" : "linked";
      const sourceId = id.slice(kind.length + 1);
      if (!validId(sourceId, 149)) throw denied();
      if (kind === "account") {
        if (!validId(sourceId, 128)) throw denied();
        const member = await tx.get(group.collection("members").doc(sourceId));
        if (member.get("uid") !== sourceId || !(member.get("joinedAt") instanceof Timestamp)) throw denied();
        return {id, kind, sourceId, ownerUid: sourceId, sourceAt: member.get("joinedAt") as Timestamp};
      }
      const link = await tx.get(group.collection("linkedParticipants").doc(sourceId));
      const ownerUid = link.get("guardianUid");
      const dependentId = link.get("dependentId");
      if (!validId(ownerUid, 128) || !groupKey(dependentId) || sourceId !== ownerUid + "_" + dependentId) throw denied();
      const [member, dependent, publication] = await tx.getAll(group.collection("members").doc(ownerUid),
        db.collection("users").doc(ownerUid).collection("dependents").doc(dependentId), link.ref.collection("details").doc("profile"));
      const sourceAt = link.get("linkedAt");
      if (member.get("uid") !== ownerUid || !same(member.get("joinedAt"), link.get("membershipJoinedAt")) ||
          dependent.get("guardianUid") !== ownerUid || dependent.get("active") !== true ||
          publication.get("displayName") !== dependent.get("displayName") || !same(publication.get("linkedAt"), sourceAt)) throw denied();
      return {id, kind, sourceId, ownerUid, sourceAt: sourceAt as Timestamp};
    }));
    for (const id of removals) if (!adding.has(id) && lookup.has(id)) tx.delete(participants.doc(id));
    for (const {id, ...person} of eligible) {
      if (!same(lookup.get(id)?.get("sourceAt"), person.sourceAt)) {
        tx.set(participants.doc(id), {...person, registeredAt: stamp()});
      }
    }
    // The same exchange write serializes selections and is read by the draw.
    tx.update(exchange, {updatedAt: stamp()});
    return {count: finalIds.size};
  });
}

export async function resourceAction(db: Firestore, actor: Actor, value: unknown) {
  const data = dataObject(value);
  switch (data.action) {
    case "createGroup": return createGroup(db, actor, data);
    case "createExchange": return editExchange(db, actor, data, true);
    case "editExchange": return editExchange(db, actor, data, false);
    case "cancelExchange": return cancelExchange(db, actor, data);
    case "selection": return selection(db, actor, data);
    default: throw new HttpsError("invalid-argument", "Operación inválida.");
  }
}
