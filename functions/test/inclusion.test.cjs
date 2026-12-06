const test = require("node:test");
const assert = require("node:assert/strict");
const {inclusionRequest} = require("../lib/inclusion");

const base = {groupId: "g".repeat(20), subjectId: "s".repeat(20)};

test("incorporation accepts only the expected ids and fields for a transition", () => {
  for (const action of ["submit", "remind", "cancel", "approve", "reject"]) {
    assert.deepEqual(inclusionRequest({...base, action}), {...base, action, reason: undefined});
  }
  assert.equal(inclusionRequest({...base, action: "reject", reason: "  Motivo  "}).reason, "Motivo");
  for (const invalid of [
    [], null, {}, {...base, action: "write"}, {...base, action: "approve", status: "accepted"},
    {...base, action: "submit", requestedAt: 0}, {...base, action: "submit", reason: "texto"},
    {...base, action: "reject", reason: "🟥".repeat(301)}, {...base, action: "reject", subjectId: "a/b"},
    {...base, action: "reject", reason: {text: "texto"}},
  ]) {
    assert.throws(() => inclusionRequest(invalid), {code: "invalid-argument"});
  }
});
