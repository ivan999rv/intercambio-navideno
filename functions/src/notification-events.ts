import {createHash} from "node:crypto";
import {FieldPath, Timestamp, type DocumentData, type DocumentReference,
  type Firestore, type Transaction} from "firebase-admin/firestore";

export function eventKey(...parts: string[]) {
  return createHash("sha256").update(JSON.stringify(parts)).digest("hex");
}

export const reminders = [
  {type: "reminderWeek", days: -7, hour: 10, title: "¡Ya casi es el intercambio!", body: "Tienes una semana para preparar tu regalo. Consulta tu papelito y encuentra la sorpresa perfecta."},
  {type: "reminderThree", days: -3, hour: 10, title: "¡Solo faltan 3 días!", body: "¿Ya tienes listo tu regalo? El intercambio está cada vez más cerca."},
  {type: "reminderTomorrow", days: -1, hour: 10, title: "¡Mañana es el intercambio!", body: "Prepara tu regalo y disfruta la emoción de compartir."},
  {type: "reminderToday", days: 0, hour: 8, title: "¡Llegó el gran día!", body: "Hoy es el intercambio. Es momento de compartir las sorpresas."},
  {type: "reminderThanks", days: 1, hour: 10, title: "¡Gracias por compartir!", body: "Esperamos que hayas disfrutado la magia de regalar con Tocó."},
] as const;

const activityTitles = {
  exchangeCreated: "Nuevo intercambio", exchangeEdited: "Se actualizó un intercambio",
  exchangeRescheduled: "Cambió la fecha de un intercambio", exchangeCanceled: "Se canceló un intercambio",
  drawAvailable: "¡Tu intercambio ya tiene una sorpresa para ti!", accountInvitation: "Tienes una invitación a un grupo",
  requested: "Nueva solicitud de incorporación", reminded: "Recordatorio de incorporación",
  accepted: "Incorporación autorizada", rejected: "Solicitud de incorporación rechazada", canceled: "Solicitud cancelada",
  creationRequested: "Nueva solicitud para crear grupos", creationApproved: "Solicitud para crear grupos aprobada",
  creationRejected: "Solicitud para crear grupos rechazada", creationGranted: "Puedes crear grupos",
  creationRevoked: "Autorización para crear grupos retirada", groupAdminAdded: "Te designaron administrador de un grupo",
  groupAdminRemoved: "Cambió tu rol en un grupo",
} as const;

export const categories = ["activity", "reminders", "paper"] as const;
export type Category = typeof categories[number];

export function notificationCopy(type: unknown): {category: Category; title: string; body: string} | null {
  const reminder = reminders.find((item) => item.type === type);
  if (reminder) return {category: "reminders", title: reminder.title, body: reminder.body};
  if (type === "paperUpdated") return {category: "paper", title: "¡Tu papelito tiene novedades!",
    body: "La persona que te Tocó ha actualizado su información. Consulta las novedades antes de elegir su regalo."};
  if (typeof type !== "string" || !Object.hasOwn(activityTitles, type)) return null;
  return {category: "activity", title: activityTitles[type as keyof typeof activityTitles],
    body: "Abre Tocó para consultar la notificación."};
}

export function noticeRef(db: Firestore, uid: string, id: string) {
  return db.collection("users").doc(uid).collection("notifications").doc(id);
}

export type GroupActivity = {
  type: "exchangeCreated" | "exchangeEdited" | "exchangeRescheduled" | "exchangeCanceled" | "requested" | "reminded";
  groupId: string; actorUid: string; groupName?: string; exchangeId?: string;
  exchangeName?: string; requestId?: string; managersOnly?: boolean;
};

export function enqueueActivity(tx: Transaction, db: Firestore, id: string, data: GroupActivity, now = Timestamp.now()) {
  tx.create(db.collection("notificationEvents").doc(id), {...data, createdAt: now, dueAt: now});
}

async function fanoutPage(db: Firestore, ref: DocumentReference, now: Timestamp) {
  return db.runTransaction(async (tx) => {
    const event = (await tx.get(ref)).data() as (GroupActivity & {createdAt: Timestamp; cursor?: string}) | undefined;
    if (!event || !(event.createdAt instanceof Timestamp)) return false;
    const group = db.collection("groups").doc(event.groupId);
    const groupDoc = await tx.get(group);
    if (!groupDoc.exists || now.toMillis() - event.createdAt.toMillis() > 24 * 60 * 60 * 1000) {
      tx.delete(ref);
      return false;
    }
    let query = group.collection("members").orderBy(FieldPath.documentId()).limit(150);
    if (event.managersOnly) query = query.where("role", "in", ["owner", "admin"]);
    if (event.cursor) query = query.startAfter(event.cursor);
    const page = await tx.get(query);
    const targets = page.docs.filter(doc => doc.id !== event.actorUid && doc.get("uid") === doc.id &&
      doc.get("joinedAt") instanceof Timestamp && doc.get("joinedAt").toMillis() <= event.createdAt.toMillis());
    const payload: DocumentData = {type: event.type, groupId: event.groupId,
      groupName: event.groupName ?? groupDoc.get("name") ?? "", createdAt: event.createdAt};
    if (event.exchangeId) Object.assign(payload, {exchangeId: event.exchangeId, exchangeName: event.exchangeName ?? ""});
    if (event.requestId) Object.assign(payload, {requestId: event.requestId, administrative: true});
    // This cursor and the notices advance together, even if delivery is retried.
    for (const target of targets) tx.create(noticeRef(db, target.id, ref.id), payload);
    if (page.size < 150) tx.delete(ref);
    else tx.update(ref, {cursor: page.docs.at(-1)!.id});
    return page.size === 150;
  });
}

export async function fanoutActivity(db: Firestore, ref: DocumentReference, now = Timestamp.now()) {
  for (let page = 0; page < 10; page++) if (!await fanoutPage(db, ref, now)) return;
}

export async function resumeActivity(db: Firestore, now: Timestamp) {
  const pending = await db.collection("notificationEvents").where("dueAt", "<=", now).orderBy("dueAt").limit(100).get();
  for (const event of pending.docs) await fanoutActivity(db, event.ref, now);
  return pending.size;
}
