import {HttpsError} from "firebase-functions/v2/https";
import {requireLocal} from "./access";

export const functionRegion = "us-central1";
export const productionProject = "toco-aaae8";
export const productionServiceAccount = `toco-functions-runtime@${productionProject}.iam.gserviceaccount.com`;

function runtimeProject(env: NodeJS.ProcessEnv) {
  let firebaseProject: unknown;
  if (env.FIREBASE_CONFIG) {
    try {
      firebaseProject = JSON.parse(env.FIREBASE_CONFIG)?.projectId;
    } catch {
      return null;
    }
    if (typeof firebaseProject !== "string") return null;
  }
  const projects = [env.GCLOUD_PROJECT, env.GOOGLE_CLOUD_PROJECT, firebaseProject].filter(Boolean);
  return projects.every(project => project === projects[0]) ? projects[0] as string | undefined : null;
}

export function workspaceRuntime(env = process.env): "local" | "production" | null {
  const project = runtimeProject(env);
  if (env.FUNCTIONS_EMULATOR === "true") {
    const local = /^(localhost|127\.0\.0\.1):([1-9][0-9]{0,4})$/;
    if (env.TOCO_ENV === "production" || !(project === productionProject || project?.startsWith("demo-")) ||
        !local.test(env.FIRESTORE_EMULATOR_HOST ?? "") || !local.test(env.FIREBASE_AUTH_EMULATOR_HOST ?? "")) return null;
    return "local";
  }
  if (env.TOCO_ENV !== "production" || project !== productionProject ||
      env.FIRESTORE_EMULATOR_HOST || env.FIREBASE_AUTH_EMULATOR_HOST || env.FUNCTIONS_EMULATOR) return null;
  return "production";
}

export function requireWorkspace() {
  const runtime = workspaceRuntime();
  if (!runtime) throw new HttpsError("failed-precondition", "El entorno de Tocó no está habilitado.");
  if (runtime === "local") requireLocal();
  return runtime;
}

export const appCheckEnforced = workspaceRuntime() === "production" && process.env.TOCO_ENFORCE_APP_CHECK === "true";

export const baseFunctionOptions = {region: functionRegion, minInstances: 0, cpu: 1, memory: "256MiB" as const,
  ...(process.env.FUNCTIONS_EMULATOR === "true" ? {} : {serviceAccount: productionServiceAccount})};
const base = baseFunctionOptions;
export const callableOptions = {...base, maxInstances: 2, concurrency: 20, timeoutSeconds: 35, enforceAppCheck: appCheckEnforced};
export const drawOptions = {...callableOptions, maxInstances: 1, concurrency: 1, timeoutSeconds: 60};
export const deletionOptions = {...drawOptions, timeoutSeconds: 240};
export const eventOptions = {...base, maxInstances: 2, concurrency: 8, retry: true, timeoutSeconds: 120};
export const scheduleOptions = {...base, maxInstances: 1, concurrency: 1, timeoutSeconds: 300};

const permanent = new Set(["invalid-argument", "permission-denied", "unauthenticated", "failed-precondition", "not-found",
  "already-exists", "out-of-range", "unimplemented", "data-loss", 3, 5, 6, 7, 9, 11, 12, 15, 16]);

export function permanentEventError(error: unknown) {
  return permanent.has((error as {code?: string | number} | null)?.code ?? "");
}

export async function processEvent(at: string, run: () => Promise<void>, now = Date.now()) {
  const timestamp = Date.parse(at);
  if (!workspaceRuntime() || !Number.isFinite(timestamp) || now - timestamp >= 60 * 60 * 1000) return;
  try {
    await run();
  } catch (error) {
    if (!permanentEventError(error)) throw error;
    // Log only the error classification. Event contents can contain private data.
    console.warn("Toco discarded a permanent notification event error", (error as {code?: unknown}).code);
  }
}
