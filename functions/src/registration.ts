import {FieldValue, type DocumentSnapshot, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {eventKey} from "./notification-events";

const settings = (db: Firestore) => db.doc("platformSettings/registration");
const failure = (reason: string, message: string) =>
  new HttpsError("failed-precondition", message, {reason});

function emailKey(email: unknown) {
  if (typeof email !== "string" || email.length > 254 ||
      !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email.trim())) {
    throw new HttpsError("invalid-argument", "Introduce un correo electrónico válido.");
  }
  return eventKey(email.trim().toLowerCase());
}

export function registrationCapacity(snapshot: DocumentSnapshot) {
  const total = snapshot.get("total");
  const maximum = snapshot.get("maximum");
  const initialized = Number.isSafeInteger(total) && total >= 0 &&
    Number.isSafeInteger(maximum) && maximum >= 1;
  return {
    initialized,
    total: initialized ? Number(total) : 0,
    maximum: initialized ? Number(maximum) : 50,
    open: initialized && snapshot.get("open") === true,
  };
}

function checkCapacity(snapshot: DocumentSnapshot) {
  const capacity = registrationCapacity(snapshot);
  if (!capacity.initialized) {
    throw failure("registration-setup", "El registro todavía no está configurado.");
  }
  if (!capacity.open) {
    throw failure("registration-paused", "Los nuevos registros están temporalmente suspendidos.");
  }
  if (capacity.total >= capacity.maximum) {
    throw failure("registration-full", "Tocó alcanzó su límite de cuentas.");
  }
  return capacity;
}

/** Preflight used by clients before opening a provider sign-up flow. */
export async function authorizeRegistration(db: Firestore) {
  const snapshot = await settings(db).get();
  return checkCapacity(snapshot);
}

/**
 * Reserves one account in the same transaction that admits it through
 * Identity Platform's beforeCreate hook. A retry with the same UID is
 * idempotent, while concurrent registrations serialize on the settings doc.
 */
export async function admitRegistration(db: Firestore, uid: string, email: unknown) {
  const key = emailKey(email);
  const account = db.doc(`registrationAccounts/${uid}`);
  await db.runTransaction(async tx => {
    const [current, registered] = await tx.getAll(settings(db), account);
    if (registered.exists) {
      if (registered.get("emailKey") !== key) {
        throw failure("registration-conflict", "La cuenta ya está asociada a otro correo.");
      }
      return;
    }

    const capacity = checkCapacity(current);
    tx.create(account, {
      emailKey: key,
      countedAt: FieldValue.serverTimestamp(),
    });
    tx.update(current.ref, {
      total: capacity.total + 1,
      updatedAt: FieldValue.serverTimestamp(),
    });
  }, {maxAttempts: 3});
}

export async function registrationPolicy(db: Firestore, uid: string, change?: {maximum: unknown; open: unknown}) {
  const operator = db.doc(`platformAdmins/${uid}`);
  if (!change) {
    const [role, config] = await db.getAll(operator, settings(db));
    if (role.get("active") !== true) {
      throw new HttpsError("permission-denied", "Solo superadministración puede consultar esta configuración.");
    }
    return registrationCapacity(config);
  }
  if (typeof change.open !== "boolean" || !Number.isSafeInteger(change.maximum) ||
      Number(change.maximum) < 1 || Number(change.maximum) > 50_000) {
    throw new HttpsError("invalid-argument", "Ingresa un límite entero entre 1 y 50,000.");
  }
  return db.runTransaction(async tx => {
    const [role, config] = await tx.getAll(operator, settings(db));
    if (role.get("active") !== true) {
      throw new HttpsError("permission-denied", "Solo superadministración puede cambiar esta configuración.");
    }
    const before = registrationCapacity(config);
    if (!before.initialized) {
      throw failure("registration-setup", "Primero inicializa el censo de cuentas desde el procedimiento administrativo.");
    }
    const after = {...before, maximum: Number(change.maximum), open: change.open};
    tx.update(config.ref, {maximum: after.maximum, open: after.open, updatedAt: FieldValue.serverTimestamp()});
    tx.create(db.collection("platformAudit").doc(), {
      action: "registrationPolicy", actorUid: uid, authorization: "none", result: "success",
      changes: {before, after}, createdAt: FieldValue.serverTimestamp(),
    });
    return after;
  });
}
