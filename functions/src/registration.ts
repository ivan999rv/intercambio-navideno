import {FieldValue, Timestamp, type DocumentSnapshot, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {eventKey} from "./notification-events";

const matchCode = /^[A-Z2-7]{26}$/;
const ticketLifetime = 10 * 60_000;
const settings = (db: Firestore) => db.doc("platformSettings/registration");
const failure = (reason: string, message: string) => new HttpsError("failed-precondition", message, {reason});
const required = () => failure("invite-required", "Necesitas una invitación válida para registrarte.");
const used = () => failure("invite-used", "Esta invitación ya se utilizó.");

function emailKey(email: unknown) {
  if (typeof email !== "string" || email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) throw required();
  return eventKey(email.trim().toLowerCase());
}

function checkInvite(invite: DocumentSnapshot, now: number) {
  if (!invite.exists) throw required();
  if (invite.get("status") === "revoked") throw failure("invite-revoked", "Esta invitación fue revocada.");
  if (invite.get("status") === "used") throw used();
  const expires = invite.get("expiresAt");
  if (invite.get("status") !== "active" || !(expires instanceof Timestamp)) throw required();
  if (expires.toMillis() <= now) throw failure("invite-expired", "Esta invitación ya venció.");
  return expires.toMillis();
}

export function registrationCapacity(snapshot: DocumentSnapshot) {
  const total = snapshot.get("total");
  const maximum = snapshot.get("maximum");
  const initialized = Number.isSafeInteger(total) && total >= 0 && Number.isSafeInteger(maximum) && maximum >= 1;
  return {initialized, total: initialized ? Number(total) : 0, maximum: initialized ? Number(maximum) : 50,
    open: initialized && snapshot.get("open") === true};
}

function checkCapacity(snapshot: DocumentSnapshot) {
  const capacity = registrationCapacity(snapshot);
  if (!capacity.open) throw failure("registration-paused", "Los nuevos registros están temporalmente suspendidos.");
  if (capacity.total >= capacity.maximum) throw failure("registration-full", "Tocó alcanzó su límite de cuentas.");
  return capacity;
}

export async function prepareRegistration(db: Firestore, code: unknown, email: unknown) {
  if (typeof code !== "string" || !matchCode.test(code)) throw required();
  const key = emailKey(email);
  const ticket = db.doc(`registrationTickets/${key}`);
  const hold = db.doc(`registrationHolds/${code}`);
  return db.runTransaction(async tx => {
    const invite = await tx.get(db.doc(`inviteCodes/${code}`));
    checkInvite(invite, Date.now());
    const [claim, capacity, current, existing] = await tx.getAll(db.doc(`registrationClaims/${code}`),
      settings(db), hold, ticket);
    const now = Date.now();
    const expires = checkInvite(invite, now);
    if (claim.exists) throw used();
    checkCapacity(capacity);
    const priorExpiry = current.get("expiresAt")?.toMillis() ?? 0;
    const ticketExpiry = existing.get("expiresAt")?.toMillis() ?? 0;
    if (priorExpiry > now && current.get("emailKey") !== key) throw used();
    if (ticketExpiry > now && existing.get("code") !== code) throw failure("invite-pending", "Termina el registro que ya empezaste con este correo.");
    if (priorExpiry > now && ticketExpiry > now) return {expiresAt: ticketExpiry};
    const expiresAt = Math.min(expires, now + ticketLifetime);
    tx.set(ticket, {code, expiresAt: Timestamp.fromMillis(expiresAt)});
    tx.set(hold, {emailKey: key, expiresAt: Timestamp.fromMillis(expiresAt)});
    return {expiresAt};
  }, {maxAttempts: 3});
}

export async function admitRegistration(db: Firestore, uid: string, email: unknown) {
  const key = emailKey(email);
  const ticketRef = db.doc(`registrationTickets/${key}`);
  const account = db.doc(`registrationAccounts/${uid}`);
  await db.runTransaction(async tx => {
    // Uninvited Auth calls stop after the cheapest lookup.
    const ticket = await tx.get(ticketRef);
    const code = ticket.get("code");
    const ticketExpiry = ticket.get("expiresAt")?.toMillis() ?? 0;
    if (typeof code !== "string" || !matchCode.test(code) || ticketExpiry <= Date.now()) throw required();
    const [current, registered] = await tx.getAll(settings(db), account);
    if (registered.exists) {
      if (registered.get("emailKey") !== key) throw required();
      return;
    }
    const holdRef = db.doc(`registrationHolds/${code}`);
    const claimRef = db.doc(`registrationClaims/${code}`);
    const [invite, hold, claim] = await tx.getAll(db.doc(`inviteCodes/${code}`), holdRef, claimRef);
    const now = Date.now();
    checkInvite(invite, now);
    if (claim.exists) throw used();
    if (ticketExpiry <= now || (hold.get("expiresAt")?.toMillis() ?? 0) <= now ||
        hold.get("emailKey") !== key) throw required();
    const capacity = checkCapacity(current);
    // Reserve before Auth persists its user. Joining the group remains a separate, confirmed action.
    tx.create(claimRef, {uid, createdAt: FieldValue.serverTimestamp()});
    tx.create(account, {emailKey: key, code, countedAt: FieldValue.serverTimestamp()});
    tx.update(current.ref, {total: capacity.total + 1});
    // Keep the ticket until TTL so an Auth retry with the same UID remains idempotent.
    tx.delete(holdRef);
  }, {maxAttempts: 3});
}

export async function registrationPolicy(db: Firestore, uid: string, change?: {maximum: unknown; open: unknown}) {
  const operator = db.doc(`platformAdmins/${uid}`);
  if (!change) {
    const [role, config] = await db.getAll(operator, settings(db));
    if (role.get("active") !== true) throw new HttpsError("permission-denied", "Solo superadministración puede consultar esta configuración.");
    return registrationCapacity(config);
  }
  if (typeof change.open !== "boolean" || !Number.isSafeInteger(change.maximum) || Number(change.maximum) < 1 || Number(change.maximum) > 50_000) {
    throw new HttpsError("invalid-argument", "Ingresa un límite entero entre 1 y 50,000.");
  }
  return db.runTransaction(async tx => {
    const [role, config] = await tx.getAll(operator, settings(db));
    if (role.get("active") !== true) throw new HttpsError("permission-denied", "Solo superadministración puede cambiar esta configuración.");
    const before = registrationCapacity(config);
    if (!before.initialized) throw failure("registration-setup", "Primero inicializa el censo de cuentas desde el procedimiento administrativo.");
    const after = {...before, maximum: Number(change.maximum), open: change.open};
    tx.update(config.ref, {maximum: after.maximum, open: after.open, updatedAt: FieldValue.serverTimestamp()});
    tx.create(db.collection("platformAudit").doc(), {action: "registrationPolicy", actorUid: uid, authorization: "none",
      result: "success", changes: {before, after}, createdAt: FieldValue.serverTimestamp()});
    return after;
  });
}
