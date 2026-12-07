import {Timestamp, type DocumentReference, type DocumentSnapshot} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {maxParticipants} from "./matching";

export const defaults = {groups: 3, exchanges: 3, participants: maxParticipants};
export type LimitKey = keyof typeof defaults;
export type Limits = Record<LimitKey, number>;
export type Overrides = Partial<Limits>;
export type LimitPatch = Partial<Record<LimitKey, number | null>>;
export const limitKeys = Object.keys(defaults) as LimitKey[];
const maximum = {groups: 100, exchanges: 100, participants: maxParticipants};
const active = ["draft", "open", "closed", "drawn", "finished"];
const zone = new Intl.DateTimeFormat("en-CA", {timeZone: "America/Mexico_City", year: "numeric", month: "2-digit", day: "2-digit"});

export function mexicoCalendarDay(now: Date) {
  const parts = Object.fromEntries(zone.formatToParts(now).map(part => [part.type, part.value]));
  return Date.UTC(Number(parts.year), Number(parts.month) - 1, Number(parts.day));
}

export function activeExchanges(group: DocumentReference, today: number) {
  return group.collection("exchanges").where("status", "in", active)
    .where("date", ">=", Timestamp.fromMillis(today));
}

function validLimit(key: LimitKey, value: unknown): value is number {
  return typeof value === "number" && Number.isInteger(value) && value >= 1 && value <= maximum[key];
}

export function overrides(data: unknown): Overrides {
  const result: Overrides = {};
  if (data && typeof data === "object" && !Array.isArray(data)) {
    const values = data as Record<string, unknown>;
    for (const key of limitKeys) if (validLimit(key, values[key])) result[key] = values[key];
  }
  return result;
}

export function limits(doc: DocumentSnapshot): Limits {
  return {...defaults, ...overrides(doc.data())};
}

export function effectiveLimits(settings: DocumentSnapshot, account: DocumentSnapshot): Limits {
  return {...limits(settings), ...overrides(account.get("limits"))};
}

export function parseLimits(data: Record<string, unknown>, partial: false): Limits;
export function parseLimits(data: Record<string, unknown>, partial: true): LimitPatch;
export function parseLimits(data: Record<string, unknown>, partial: boolean): LimitPatch {
  const result: LimitPatch = {};
  if (Object.keys(data).some(key => !limitKeys.includes(key as LimitKey))) {
    throw new HttpsError("invalid-argument", "El cambio contiene un límite desconocido.");
  }
  for (const key of limitKeys) {
    if (partial && !Object.hasOwn(data, key)) continue;
    const value = data[key];
    if (partial && value === null) {
      result[key] = null;
    } else if (validLimit(key, value)) {
      result[key] = value;
    } else {
      throw new HttpsError("invalid-argument", "Ingresa límites enteros entre 1 y 100.");
    }
  }
  return result;
}

export function applyLimitPatch(before: Overrides, patch: LimitPatch): Overrides {
  const result = {...before};
  for (const key of limitKeys) {
    const value = patch[key];
    if (value === null) delete result[key];
    else if (value !== undefined) result[key] = value;
  }
  return result;
}
