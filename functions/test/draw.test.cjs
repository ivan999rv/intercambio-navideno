const test = require("node:test");
const assert = require("node:assert/strict");
const {drawRequest, requireRecentAuth, requestActor, requireLocal} = require("../lib/access");

test("only verified sessions qualify and administrator freshness uses auth_time", () => {
  assert.throws(() => requestActor({}), {code: "unauthenticated"});
  assert.throws(() => requestActor({auth: {uid: "test", token: {email_verified: false}}}), {code: "permission-denied"});
  assert.deepEqual(requestActor({auth: {uid: "test", token: {email_verified: true, auth_time: 850}}}),
    {uid: "test", authTime: 850});
  assert.doesNotThrow(() => requireRecentAuth(700, 1000));
  for (const invalid of [699, 1001, "1000", undefined]) {
    assert.throws(() => requireRecentAuth(invalid, 1000), {code: "permission-denied"});
  }
});

test("input validation rejects client assignments and arbitrary paths", () => {
  const base = {groupId: "a".repeat(20), exchangeId: "exchange"};
  assert.throws(() => drawRequest({...base, assignments: []}, "none"), {code: "invalid-argument"});
  assert.throws(() => drawRequest({...base, exchangeId: "../x"}, "none"), {code: "invalid-argument"});
  assert.throws(() => drawRequest({...base, scope: "all", giverId: "account_a"}, "none"), {code: "invalid-argument"});
  assert.throws(() => drawRequest({...base, scope: "all"}, "none"), {code: "invalid-argument"});
});

test("the local runtime guard refuses production and external service hosts", () => {
  const fields = ["FUNCTIONS_EMULATOR", "FIRESTORE_EMULATOR_HOST", "FIREBASE_AUTH_EMULATOR_HOST"];
  const previous = fields.map((field) => process.env[field]);
  try {
    for (const field of fields) delete process.env[field];
    assert.throws(requireLocal, {code: "failed-precondition"});
    process.env.FUNCTIONS_EMULATOR = "true";
    process.env.FIRESTORE_EMULATOR_HOST = "127.0.0.1:18080";
    process.env.FIREBASE_AUTH_EMULATOR_HOST = "auth.example.test:19099";
    assert.throws(requireLocal, {code: "failed-precondition"});
    process.env.FIREBASE_AUTH_EMULATOR_HOST = "127.0.0.1:19099";
    assert.doesNotThrow(requireLocal);
  } finally {
    fields.forEach((field, i) => {
      if (previous[i] === undefined) delete process.env[field];
      else process.env[field] = previous[i];
    });
  }
});
