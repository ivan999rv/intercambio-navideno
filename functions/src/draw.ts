import {randomBytes} from "node:crypto";
import {FieldValue, Timestamp, type DocumentData, type DocumentReference,
  type DocumentSnapshot, type Firestore, type Transaction} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {type Actor, requireRecentAuth, validId} from "./access";
import {type Edge, match, maxParticipants} from "./matching";

type Enrollment = {
  id: string;
  kind: "account" | "linked";
  sourceId: string;
  ownerUid: string;
  sourceAt: Timestamp;
  registeredAt: Timestamp;
};
type Candidate = Enrollment & {name: string};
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
  return {...item, name: publication.displayName};
}

export async function finalize(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  const seed = randomBytes(32);
  const drawId = randomBytes(16).toString("hex");
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    const exchange = await read(refs.exchange);
    if (!exchange) throw new HttpsError("not-found", "No encontramos el intercambio.");
    if (exchange.status === "drawn" && typeof exchange.drawId === "string") {
      requireDraw(exchange);
      return {status: "drawn" as const};
    }
    if (exchange.status !== "closed") {
      throw new HttpsError("failed-precondition", "Cierra las inscripciones antes de realizar el sorteo.");
    }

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
      throw new HttpsError("failed-precondition", `El sorteo requiere de 2 a ${maxParticipants} participantes elegibles.`);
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
    const result = match([...candidates.keys()], edges, seed);
    if (!result) throw new HttpsError("failed-precondition", "No hay una asignación que respete todas las restricciones.");
    for (const [giver, recipient] of result) {
      const from = candidates.get(giver)!;
      const to = candidates.get(recipient)!;
      const assignment: Assignment = {drawId, giverName: from.name, ownerUid: from.ownerUid,
        giverRegisteredAt: from.registeredAt, recipientId: recipient, recipientName: to.name,
        recipientRegisteredAt: to.registeredAt};
      tx.create(refs.assignments.doc(giver), assignment);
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

export async function personalResult(db: Firestore, actor: Actor, location: Location, giverId: string) {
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
    let notes = null;
    if (recipient && recipient.registeredAt.isEqual(assignment.recipientRegisteredAt) &&
        await eligible(db, read, refs, recipient)) {
      const data = await read(recipientRef.collection("private").doc("preferences"));
      if (data && sameTime(data.registeredAt, assignment.recipientRegisteredAt)) {
        const safe = (v: unknown) => typeof v === "string" && [...v].length <= 500 ? v : "";
        notes = {likes: safe(data.likes), preferences: safe(data.preferences), ideas: safe(data.ideas)};
      }
    }
    const date = exchange?.date;
    if (!(date instanceof Timestamp)) throw inconsistent();
    const budget = exchange?.budgetCents;
    const budgetCents = Number.isSafeInteger(budget) && budget > 0 && budget <= 100000000 ? budget : null;
    return {recipientName: assignment.recipientName, notes, budgetCents, deliveryDate: date.toMillis()};
  });
}

export async function administrativeResult(db: Firestore, actor: Actor, location: Location, giverId?: string) {
  requireRecentAuth(actor.authTime);
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    const {drawId, drawCount} = requireDraw(await read(refs.exchange));
    const selected = giverId ? [await tx.get(refs.assignments.doc(giverId))] :
      (await tx.get(refs.assignments.limit(maxParticipants + 1))).docs;
    if (!giverId && selected.length !== drawCount) throw inconsistent();
    const assignments = selected.map((doc) => readAssignment(doc, drawId));
    if (new Set(assignments.map((item) => item.recipientId)).size !== assignments.length) throw inconsistent();
    return {assignments: assignments.map(({giverName, recipientName}) => ({giverName, recipientName}))};
  });
}

export async function listDrawGivers(db: Firestore, actor: Actor, location: Location) {
  const refs = references(db, location);
  return db.runTransaction(async (tx) => {
    const read = reader(tx);
    await requireMember(read, refs, actor, true);
    const {drawId, drawCount} = requireDraw(await read(refs.exchange));
    const docs = await tx.get(refs.assignments.limit(maxParticipants + 1));
    if (docs.size !== drawCount) throw inconsistent();
    return {givers: docs.docs.map((doc) => ({id: doc.id, name: readAssignment(doc, drawId).giverName}))};
  });
}
