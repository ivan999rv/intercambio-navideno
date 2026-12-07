import {randomBytes} from "node:crypto";
import {isDeepStrictEqual} from "node:util";
import {FieldValue, Timestamp, type DocumentData, type DocumentReference,
  type DocumentSnapshot, type Firestore, type Transaction} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, validId} from "./access";
import {type Edge, canMatchDraw, sampleDraw, maxParticipants} from "./matching";
import {discloseGiftProfile} from "./gift-profile";
import {requireRevealAccess} from "./group-access";
import {eventKey, noticeRef, reminders} from "./notification-events";
import {mexicoCalendarDay} from "./platform-limits";

type Enrollment = {
  id: string;
  kind: "account" | "linked";
  sourceId: string;
  ownerUid: string;
  sourceAt: Timestamp;
  registeredAt: Timestamp;
};
type Candidate = Enrollment & {name: string; dependentId?: string; age?: number};
type Assignment = {
  drawId: string;
  giverName: string;
  ownerUid: string;
  giverRegisteredAt: Timestamp;
  recipientId: string;
  recipientName: string;
  recipientRegisteredAt: Timestamp;
};
type Location = {groupId: string; exchangeId: string};

const sameTime = (a: unknown, b: Timestamp) => a instanceof Timestamp && a.isEqual(b);
const validName = (value: unknown): value is string =>
  typeof value === "string" && value.trim().length > 0 && [...value].length <= 120;
const escapeKey = (id: string) => id.replaceAll("%", "%25").replaceAll("~", "%7E");
const inconsistent = () => new HttpsError("failed-precondition", "Los datos del intercambio no son consistentes.");
const denied = () => new HttpsError("permission-denied", "No tienes acceso a este intercambio o resultado.");

function enrollment(doc: DocumentSnapshot): Enrollment | null {
  const data = doc.data();
  if (!data || (data.kind !== "account" && data.kind !== "linked") ||
      !validId(data.sourceId, 149) || !validId(data.ownerUid, 128) ||
      doc.id !== `${data.kind}_${data.sourceId}` ||
      !(data.sourceAt instanceof Timestamp) || !(data.registeredAt instanceof Timestamp)) {
    return null;
  }
  return {id: doc.id, kind: data.kind, sourceId: data.sourceId, ownerUid: data.ownerUid,
    sourceAt: data.sourceAt, registeredAt: data.registeredAt};
}

function references(db: Firestore, {groupId, exchangeId}: Location) {
  const group = db.collection("groups").doc(groupId);
  const exchange = group.collection("exchanges").doc(exchangeId);
  return {group, exchange, registrations: exchange.collection("participants"),
    assignments: exchange.collection("assignments"), restrictions: exchange.collection("restrictions")};
}
type Refs = ReturnType<typeof references>;

function reader(tx: Transaction) {
  const pending = new Map<string, Promise<DocumentData | undefined>>();
  return (ref: DocumentReference) => {
    const cached = pending.get(ref.path);
    if (cached) return cached;
    const data = tx.get(ref).then((doc) => doc.data());
    pending.set(ref.path, data);
    return data;
  };
}

async function requireMember(read: ReturnType<typeof reader>, refs: Refs, actor: Actor, admin: boolean) {
  const member = await read(refs.group.collection("members").doc(actor.uid));
  if (!member || member.uid !== actor.uid ||
      !(admin ? ["owner", "admin"] : ["owner", "admin", "member"]).includes(member.role)) {
    throw denied();
  }
}

async function eligible(db: Firestore, read: ReturnType<typeof reader>, refs: Refs, item: Enrollment): Promise<Candidate | null> {
  const member = await read(refs.group.collection("members").doc(item.ownerUid));
  if (!member || member.uid !== item.ownerUid ||
      !["owner", "admin", "member"].includes(member.role) || !(member.joinedAt instanceof Timestamp)) {
    return null;
  }
  if (item.kind === "account") {
    return item.ownerUid === item.sourceId && member.joinedAt.isEqual(item.sourceAt) &&
      validName(member.displayName) ? {...item, name: member.displayName} : null;
  }
  const linkRef = refs.group.collection("linkedParticipants").doc(item.sourceId);
  const link = await read(linkRef);
  if (!link || link.guardianUid !== item.ownerUid ||
      typeof link.dependentId !== "string" || !/^[A-Za-z0-9]{20}$/.test(link.dependentId) ||
      item.sourceId !== `${item.ownerUid}_${link.dependentId}` ||
      !sameTime(link.linkedAt, item.sourceAt) || !sameTime(link.membershipJoinedAt, member.joinedAt)) {
    return null;
  }
  const [dependent, publication] = await Promise.all([
    read(db.collection("users").doc(item.ownerUid).collection("dependents").doc(link.dependentId)),
    read(linkRef.collection("details").doc("profile")),
  ]);
  if (!dependent || dependent.guardianUid !== item.ownerUid || dependent.active !== true ||
      !validName(dependent.displayName) || !publication ||
      !sameTime(publication.linkedAt, item.sourceAt) || publication.displayName !== dependent.displayName) {
    return null;
  }
  return {...item, name: publication.displayName, dependentId: link.dependentId, age: dependent.age};
}

function requirePreparation(exchange?: DocumentData) {
  if (!exchange || !["draft", "open", "closed"].includes(exchange.status)) {
    throw new HttpsError("failed-precondition", "Este intercambio ya no está en preparación.");
  }
}

async function drawInputs(db: Firestore, tx: Transaction, read: ReturnType<typeof reader>, refs: Refs) {
  // Collection queries and all source documents are read in this transaction.
  // Direct client edits also check the final status of the exchange in their own commit.
  const [registrations, restrictions] = await Promise.all([
    tx.get(refs.registrations.limit(501)),
    tx.get(refs.restrictions.limit(10001)),
  ]);
  if (registrations.size > 500 || restrictions.size > 10000) {
    throw new HttpsError("resource-exhausted", "El intercambio excede el límite de registros o restricciones.");
  }
  const candidates = new Map<string, Candidate>();
  const roster = registrations.docs.map((doc) => {
    const item = enrollment(doc);
    if (!item) throw inconsistent();
    return item;
  });
  for (const person of await Promise.all(roster.map((item) => eligible(db, read, refs, item)))) {
    if (person) candidates.set(person.id, person);
  }
  if (candidates.size < 2 || candidates.size > maxParticipants) {
    throw new HttpsError("failed-precondition", `El sorteo requiere de 2 a ${maxParticipants} participantes elegibles.`, {reason: "participant-count"});
  }
  const edges: Edge[] = [];
  for (const doc of restrictions.docs) {
    const {giverId, recipientId, createdAt} = doc.data();
    if (!validId(giverId, 157) || !validId(recipientId, 157) || giverId === recipientId ||
        !(createdAt instanceof Timestamp) || doc.id !== `${escapeKey(giverId)}~${escapeKey(recipientId)}`) {
      throw inconsistent();
    }
    // Removing an enrollment leaves its restrictions available for cleanup.
    if (candidates.has(giverId) && candidates.has(recipientId)) {
      edges.push({giverId, recipientId});
    }
  }
  const ids = [...candidates.keys()].sort();
  const configuration = JSON.stringify([ids, restrictions.docs.map((doc) => doc.id)]);
  return {candidates, ids, edges, configuration};
}

export async function validateDraw(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    requirePreparation(await read(refs.exchange));
    const {candidates, ids, edges} = await drawInputs(db, tx, read, refs);
    if (canMatchDraw(ids, edges)) return {feasible: true, blockedNames: []};
    // Only identify people for whom every other recipient is explicitly blocked.
    const counts = new Map<string, number>();
    for (const edge of edges) counts.set(edge.giverId, (counts.get(edge.giverId) ?? 0) + 1);
    return {feasible: false, blockedNames: ids.filter((id) => counts.get(id) === ids.length - 1)
      .map((id) => candidates.get(id)!.name)};
  });
}

export async function finalize(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  const drawId = randomBytes(16).toString("hex");
  let lastSample: {configuration: string; outcome: ReturnType<typeof sampleDraw>} | undefined;
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    const exchange = await read(refs.exchange);
    if (!exchange) throw new HttpsError("not-found", "No encontramos el intercambio.");
    if (exchange.status === "drawn" && typeof exchange.drawId === "string") {
      requireDraw(exchange);
      return {status: "drawn" as const};
    }
    requirePreparation(exchange);

    const {candidates, ids, edges, configuration} = await drawInputs(db, tx, read, refs);
    // Reuse the sample if Firestore retries the same inputs.
    if (lastSample?.configuration !== configuration) {
      lastSample = {configuration, outcome: sampleDraw(ids, edges)};
    }
    const outcome = lastSample.outcome;
    if (outcome.status === "impossible") {
      throw new HttpsError("failed-precondition", "No hay una asignación que respete todas las restricciones.");
    }
    if (outcome.status === "exhausted") {
      throw new HttpsError("resource-exhausted",
        "Existe una asignación válida, pero se agotaron los intentos del sorteo uniforme. Puedes reintentar o revisar las restricciones.",
        {reason: "uniform-sampling-limit"});
    }
    const group = await read(refs.group);
    const groupName = group?.name;
    if (typeof groupName !== "string" || typeof exchange.name !== "string") throw inconsistent();
    const result = outcome.assignments;
    for (const [giver, recipient] of result) {
      const from = candidates.get(giver)!;
      const to = candidates.get(recipient)!;
      const assignment: Assignment = {drawId, giverName: from.name, ownerUid: from.ownerUid,
        giverRegisteredAt: from.registeredAt, recipientId: recipient, recipientName: to.name,
        recipientRegisteredAt: to.registeredAt};
      tx.create(refs.assignments.doc(giver), assignment);
    }
    for (const uid of new Set([...candidates.values()].map((person) => person.ownerUid))) {
      tx.create(db.collection("users").doc(uid).collection("notifications").doc(drawId), {
        type: "drawAvailable", groupId: location.groupId, groupName,
        exchangeId: location.exchangeId, exchangeName: exchange.name,
        createdAt: FieldValue.serverTimestamp(),
      });
    }
    tx.update(refs.exchange, {status: "drawn", drawId, drawCount: result.size,
      drawnAt: FieldValue.serverTimestamp(), updatedAt: FieldValue.serverTimestamp()});
    return {status: "drawn" as const};
  });
}

function requireDraw(data?: DocumentData): {drawId: string; drawCount: number} {
  if (!data || !["drawn", "finished"].includes(data.status) ||
      typeof data.drawId !== "string" || !/^[a-f0-9]{32}$/.test(data.drawId) ||
      !(data.drawnAt instanceof Timestamp) ||
      !Number.isInteger(data.drawCount) || data.drawCount < 2 || data.drawCount > maxParticipants) {
    throw new HttpsError("failed-precondition", "Los resultados todavía no están disponibles.");
  }
  return {drawId: data.drawId, drawCount: data.drawCount};
}

function readAssignment(doc: DocumentSnapshot, drawId: string): Assignment {
  const data = doc.data();
  if (!data || data.drawId !== drawId || !validName(data.giverName) || !validName(data.recipientName) ||
      !validId(data.ownerUid, 128) || !validId(data.recipientId, 157) || doc.id === data.recipientId ||
      !(data.giverRegisteredAt instanceof Timestamp) || !(data.recipientRegisteredAt instanceof Timestamp)) {
    throw inconsistent();
  }
  return data as Assignment;
}

export async function listDrawGivers(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    await requireRevealAccess(tx, refs.group, actor.uid);
    const {drawId, drawCount} = requireDraw((await tx.get(refs.exchange)).data());
    const rows = await tx.get(refs.assignments.limit(maxParticipants + 1).select("drawId", "giverName"));
    if (rows.size !== drawCount) throw inconsistent();
    const givers = rows.docs.map((doc) => {
      const row = doc.data();
      if (row.drawId !== drawId || !validName(row.giverName)) throw inconsistent();
      return {id: doc.id, name: row.giverName};
    });
    return {givers};
  });
}

export async function revealAssignment(db: Firestore, actor: Actor, location: Location, giverId: string) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    await requireRevealAccess(tx, refs.group, actor.uid);
    const {drawId} = requireDraw((await tx.get(refs.exchange)).data());
    const doc = await tx.get(refs.assignments.doc(giverId));
    if (!doc.exists) throw new HttpsError("not-found", "Esta persona no recibió una asignación en el sorteo.");
    const {recipientName} = readAssignment(doc, drawId);
    tx.create(refs.group.collection("groupAccessEvents").doc(), {
      action: "reveal", actorUid: actor.uid, exchangeId: location.exchangeId,
      createdAt: FieldValue.serverTimestamp(),
    });
    return {giverId, recipientName};
  });
}

export async function listOwnGifts(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, false);
    const {drawId, drawCount} = requireDraw(await read(refs.exchange));
    const found = await tx.get(refs.assignments.where("ownerUid", "==", actor.uid)
      .select("drawId", "giverRegisteredAt").limit(maxParticipants + 1));
    if (found.size > drawCount) throw inconsistent();
    const gifts = await Promise.all(found.docs.map(async (doc) => {
      const row = doc.data();
      if (row.drawId !== drawId || !(row.giverRegisteredAt instanceof Timestamp)) throw inconsistent();
      const giver = enrollment(await tx.get(refs.registrations.doc(doc.id)));
      if (!giver || giver.ownerUid !== actor.uid ||
          !giver.registeredAt.isEqual(row.giverRegisteredAt)) return null;
      const person = await eligible(db, read, refs, giver);
      return person ? {id: person.id, name: person.name} : null;
    }));
    return {gifts: gifts.filter((gift) => gift !== null)};
  });
}

export async function participantPreferences(db: Firestore, actor: Actor, location: Location, participantId: string) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    const exchange = await read(refs.exchange);
    if (!exchange || exchange.status === "deleting") throw denied();
    const registration = refs.registrations.doc(participantId);
    const entry = enrollment(await tx.get(registration));
    const target = entry ? await eligible(db, read, refs, entry) : null;
    if (!target) throw denied();
    const account = db.collection("users").doc(target.ownerUid);
    const owner = target.dependentId ? account.collection("dependents").doc(target.dependentId) : account;
    const [specific, profile] = await Promise.all([
      read(registration.collection("private").doc("preferences")),
      read(owner.collection("personal").doc("gifts")),
    ]);
    const current = specific && sameTime(specific.registeredAt, target.registeredAt) ? specific : undefined;
    // Legacy overrides without an explicit sharing list stay private in this new view.
    const scoped = current && !Object.hasOwn(current, "shared") ? {...current, shared: []} : current;
    return discloseGiftProfile(profile, scoped, true, target.dependentId ? {age: target.age} : undefined);
  });
}

function giftName(target: Candidate, user: DocumentData | undefined, fallback: string) {
  if (target.dependentId) return target.name;
  return validName(user?.displayName) ? user.displayName : fallback;
}

export async function personalResult(db: Firestore, actor: Actor, location: Location, giverId: string,
    includeProfile = false) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, false);
    const giver = enrollment(await tx.get(refs.registrations.doc(giverId)));
    if (!giver || giver.ownerUid !== actor.uid || !await eligible(db, read, refs, giver)) throw denied();
    const exchange = await read(refs.exchange);
    const {drawId} = requireDraw(exchange);
    const assignmentDoc = await tx.get(refs.assignments.doc(giverId));
    if (!assignmentDoc.exists) {
      throw new HttpsError("not-found", "Este perfil no recibió una asignación en el sorteo.");
    }
    const assignment = readAssignment(assignmentDoc, drawId);
    if (assignment.ownerUid !== actor.uid || !giver.registeredAt.isEqual(assignment.giverRegisteredAt)) {
      throw denied();
    }
    const recipientRef = refs.registrations.doc(assignment.recipientId);
    const recipient = enrollment(await tx.get(recipientRef));
    const target = recipient && recipient.registeredAt.isEqual(assignment.recipientRegisteredAt) ?
      await eligible(db, read, refs, recipient) : null;
    let disclosed: ReturnType<typeof discloseGiftProfile> = {notes: null};
    let recipientName = assignment.recipientName;
    if (target) {
      const user = db.collection("users").doc(target.ownerUid);
      const owner = target.dependentId ? user.collection("dependents").doc(target.dependentId) : user;
      const [specific, profile, account] = await Promise.all([
        read(recipientRef.collection("private").doc("preferences")),
        read(owner.collection("personal").doc("gifts")),
        target.dependentId ? undefined : read(user),
      ]);
      recipientName = giftName(target, account, recipientName);
      disclosed = discloseGiftProfile(profile,
        specific && sameTime(specific.registeredAt, assignment.recipientRegisteredAt) ? specific : undefined,
        includeProfile, target.dependentId ? {age: target.age} : undefined);
    }
    const date = exchange?.date;
    if (!(date instanceof Timestamp)) throw inconsistent();
    const budget = exchange?.budgetCents;
    const budgetCents = Number.isSafeInteger(budget) && budget > 0 && budget <= 100000000 ? budget : null;
    return {recipientName, ...disclosed, budgetCents, deliveryDate: date.toMillis()};
  });
}

const dayMillis = 86_400_000;

function notificationDraw(data?: DocumentData) {
  if (!data || !["drawn", "finished"].includes(data.status) || !(data.date instanceof Timestamp)) return null;
  try { return requireDraw(data); } catch { return null; }
}

async function currentGiver(db: Firestore, tx: Transaction, read: ReturnType<typeof reader>, refs: Refs,
    row: DocumentSnapshot, drawId: string) {
  const assignment = readAssignment(row, drawId);
  const giver = enrollment(await tx.get(refs.registrations.doc(row.id)));
  if (!giver || giver.ownerUid !== assignment.ownerUid || !giver.registeredAt.isEqual(assignment.giverRegisteredAt)) return null;
  return eligible(db, read, refs, giver);
}

export async function canOpenPaperNotice(db: Firestore, location: Location, uid: string, giverId: string, now: Date) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    const [exchange, row] = await Promise.all([read(refs.exchange), tx.get(refs.assignments.doc(giverId))]);
    const draw = notificationDraw(exchange);
    if (!draw || !row.exists || exchange!.date.toMillis() < mexicoCalendarDay(now)) return false;
    const giver = await currentGiver(db, tx, read, refs, row, draw.drawId);
    if (giver?.ownerUid !== uid) return false;
    const assignment = readAssignment(row, draw.drawId);
    const recipient = enrollment(await tx.get(refs.registrations.doc(assignment.recipientId)));
    return !!recipient && recipient.registeredAt.isEqual(assignment.recipientRegisteredAt) && !!await eligible(db, read, refs, recipient);
  });
}

export async function reminderForExchange(db: Firestore, location: Location, date: number,
    template: typeof reminders[number], now: Date, dueAt: Date) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    const [exchange, group] = await Promise.all([read(refs.exchange), read(refs.group)]);
    const draw = notificationDraw(exchange);
    if (!draw || !group || exchange!.date.toMillis() !== date || exchange!.drawnAt.toMillis() > dueAt.getTime() ||
        (exchange!.updatedAt instanceof Timestamp && exchange!.updatedAt.toMillis() > dueAt.getTime())) return 0;
    const rows = await tx.get(refs.assignments.limit(maxParticipants + 1));
    if (rows.size !== draw.drawCount) return 0;
    const recipients = new Set((await Promise.all(rows.docs.map(row => currentGiver(db, tx, read, refs, row, draw.drawId))))
      .flatMap(giver => giver ? [giver.ownerUid] : []));
    if (recipients.size === 0) return 0;
    const id = eventKey("reminder", refs.exchange.path, draw.drawId, template.type);
    const notices = await tx.getAll(...[...recipients].map(uid => noticeRef(db, uid, id)));
    const missing = notices.filter(doc => !doc.exists);
    for (const doc of missing) tx.create(doc.ref, {type: template.type, ...location, groupName: group.name,
      exchangeName: exchange!.name, createdAt: Timestamp.fromDate(now), deliveryDate: Timestamp.fromMillis(date)});
    return missing.length;
  });
}

const mexicoClock = new Intl.DateTimeFormat("en-GB", {timeZone: "America/Mexico_City", hourCycle: "h23", hour: "2-digit", minute: "2-digit", second: "2-digit"});

export function reminderSlots(now: Date) {
  const [hour, min, sec] = mexicoClock.format(now).split(":").map(Number);
  const calendarDay = mexicoCalendarDay(now);
  const elapsed = (min * 60 + sec) * 1000 + now.getUTCMilliseconds();
  const dueAt = new Date(now.getTime() - elapsed);
  return reminders.filter(item => item.hour === hour).map(template =>
    ({template, date: calendarDay - template.days * dayMillis, dueAt}));
}

export async function runReminders(db: Firestore, now: Date) {
  let delivered = 0;
  for (const {template, date, dueAt} of reminderSlots(now)) {
    const query = db.collectionGroup("exchanges").where("date", "==", Timestamp.fromMillis(date))
      .where("status", "in", ["drawn", "finished"]).limit(100);
    let page = await query.get();
    while (!page.empty) {
      for (const exchange of page.docs) {
        const group = exchange.ref.parent.parent;
        if (group?.parent.path === "groups") {
          delivered += await reminderForExchange(db, {groupId: group.id, exchangeId: exchange.id}, date, template, now, dueAt);
        }
      }
      if (page.size < 100) break;
      page = await query.startAfter(page.docs.at(-1)!).get();
    }
  }
  return delivered;
}

type ProfileChange = {recipientId: string; at: Timestamp; location?: Location};

export async function notifyPaperChanges(db: Firestore, change: ProfileChange, now = new Date()) {
  const since = now.getTime() - change.at.toMillis();
  // Point-in-time Firestore reads are available for the prior hour.
  if (since >= dayMillis / 24 || since < 0) return 0;
  const query = (change.location ? references(db, change.location).assignments : db.collectionGroup("assignments"))
    .where("recipientId", "==", change.recipientId).limit(100);
  let created = 0;
  let page = await query.get();
  while (!page.empty) {
    for (const row of page.docs) {
      const exchangeRef = row.ref.parent.parent;
      const groupRef = exchangeRef?.parent.parent;
      if (exchangeRef && exchangeRef.parent.id === "exchanges" && groupRef?.parent.path === "groups") {
        created += await paperChangeForAssignment(db, {groupId: groupRef.id, exchangeId: exchangeRef.id}, row.ref, change, now);
      }
    }
    if (page.size < 100) break;
    page = await query.startAfter(page.docs.at(-1)!).get();
  }
  return created;
}

async function paperProjectionAt(db: Firestore, refs: Refs, assignment: Assignment, at: Timestamp) {
  return db.runTransaction(async tx => {
    const read = reader(tx);
    const recipientRef = refs.registrations.doc(assignment.recipientId);
    const recipient = enrollment(await tx.get(recipientRef));
    if (!recipient || !recipient.registeredAt.isEqual(assignment.recipientRegisteredAt)) return null;
    const target = await eligible(db, read, refs, recipient);
    if (!target) return null;
    const user = db.collection("users").doc(target.ownerUid);
    const owner = target.dependentId ? user.collection("dependents").doc(target.dependentId) : user;
    const [profile, specific, basic] = await Promise.all([read(owner.collection("personal").doc("gifts")),
      read(recipientRef.collection("private").doc("preferences")), target.dependentId ? undefined : read(user)]);
    return {name: giftName(target, basic, assignment.recipientName), ...discloseGiftProfile(profile,
      specific && sameTime(specific.registeredAt, recipient.registeredAt) ? specific : undefined,
      true, target.dependentId ? {age: target.age} : undefined)};
  }, {readOnly: true, readTime: at});
}

async function paperChangeForAssignment(db: Firestore, location: Location, rowRef: DocumentReference,
    change: ProfileChange, now: Date) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    const [exchange, group, row] = await Promise.all([read(refs.exchange), read(refs.group), tx.get(rowRef)]);
    const draw = notificationDraw(exchange);
    if (!draw || !group || !row.exists || row.get("recipientId") !== change.recipientId ||
        exchange!.date.toMillis() < mexicoCalendarDay(now) || change.at.toMillis() <= exchange!.drawnAt.toMillis()) return 0;
    const assignment = readAssignment(row, draw.drawId);
    const [giver, recipient] = await Promise.all([
      currentGiver(db, tx, read, refs, row, draw.drawId), tx.get(refs.registrations.doc(change.recipientId)),
    ]);
    const entry = enrollment(recipient);
    if (!entry || !entry.registeredAt.isEqual(assignment.recipientRegisteredAt) || !giver || giver.ownerUid === entry.ownerUid) return 0;
    const target = await eligible(db, read, refs, entry);
    if (!target) return 0;
    const windowRef = db.collection("paperNoticeWindows").doc(eventKey(refs.exchange.path, draw.drawId, giver.id));
    const window = await tx.get(windowRef);
    const at = Math.floor(change.at.toMillis());
    if (at < (window.get("until")?.toMillis() ?? 0)) return 0;
    const currentTime = change.at;
    const previousTime = new Timestamp(currentTime.seconds - (currentTime.nanoseconds < 1000 ? 1 : 0),
      (currentTime.nanoseconds + 999_999_000) % 1_000_000_000);
    const [before, after] = await Promise.all([paperProjectionAt(db, refs, assignment, previousTime),
      paperProjectionAt(db, refs, assignment, currentTime)]);
    if (!before || !after || isDeepStrictEqual(before, after)) return 0;
    const id = eventKey("paper", windowRef.id, String(at));
    tx.set(windowRef, {until: Timestamp.fromMillis(at + 5 * 60 * 1000),
      expireAt: Timestamp.fromMillis(exchange!.date.toMillis() + 7 * dayMillis)});
    tx.create(noticeRef(db, giver.ownerUid, id), {type: "paperUpdated", ...location, groupName: group.name,
      exchangeName: exchange!.name, giverId: giver.id, createdAt: Timestamp.fromDate(now)});
    return 1;
  });
}
