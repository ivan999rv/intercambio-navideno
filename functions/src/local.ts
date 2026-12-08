// The emulator test launcher selects this entry point in its temporary package.
export * from "./index";
import {activeActor, notificationTick, safe} from "./index";
import {getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {requireLocal} from "./access";
import {dataObject} from "./platform";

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
