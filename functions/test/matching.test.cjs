const {test} = require("node:test");
const assert = require("node:assert/strict");
const {sampleDraw, exactCountLimit, maxParticipants, maxShuffleAttempts} = require("../lib/matching");

const edge = (giverId, recipientId) => ({giverId, recipientId});
const people = (size) => Array.from({length: size}, (_, i) => `familia${Math.floor(i / 4)}_${i % 4 === 0 ? "admin" : i % 4 === 1 ? "cargo" : "integrante"}_${i}`);
const key = (map) => JSON.stringify([...map.entries()].sort(([first], [second]) => first.localeCompare(second)));
function enumerate(ids, blocked) {
  const permutations = [];
  function next(chosen, left) {
    if (!left.length) {
      permutations.push(key(new Map(ids.map((id, index) => [id, chosen[index]]))));
      return;
    }
    const giver = ids[chosen.length];
    for (const recipient of left) {
      if (recipient !== giver && !blocked.some((item) => item.giverId === giver && item.recipientId === recipient)) {
        next([...chosen, recipient], left.filter((id) => id !== recipient));
      }
    }
  }
  next([], ids);
  return permutations.sort();
}

function validate(outcome, ids, restrictions) {
  assert.equal(outcome.status, "assigned");
  const result = outcome.assignments;
  assert.equal(result.size, ids.length);
  assert.equal(new Set(result.values()).size, ids.length);
  for (const giver of ids) {
    assert.ok(ids.includes(result.get(giver)));
    assert.notEqual(result.get(giver), giver);
  }
  for (const restriction of restrictions) {
    assert.notEqual(result.get(restriction.giverId), restriction.recipientId);
  }
  return result;
}

function seeded(seed) {
  let value = seed >>> 0;
  return (limit) => {
    const cutoff = Math.floor(0x100000000 / limit) * limit;
    do {
      value ^= value << 13;
      value ^= value >>> 17;
      value ^= value << 5;
      value >>>= 0;
    } while (value >= cutoff);
    return value % limit;
  };
}

test("each exact rank corresponds to one and only one permitted assignment", () => {
  for (let size = 2; size <= 7; size++) {
    const ids = people(size);
    const restrictions = size <= 3 ? [] : [
      edge(ids[0], ids[1]), edge(ids[1], ids[0]), edge(ids[2], ids[0]),
    ];
    const expected = enumerate(ids, restrictions);
    const actual = expected.map((_, rank) => {
      const index = (limit) => {
        assert.equal(limit, expected.length);
        return rank;
      };
      const draw = validate(sampleDraw(ids, restrictions, index), ids, restrictions);
      assert.deepEqual(draw, sampleDraw(ids.slice().reverse(), restrictions.slice().reverse(), index).assignments);
      return key(draw);
    });
    assert.deepEqual(actual.sort(), expected);
  }
});

test("reciprocal pairs, independent cycles and one long cycle are in the support", () => {
  const ids = ["a", "b", "c", "d"];
  const results = enumerate(ids, []);
  const samples = results.map((_, rank) => sampleDraw(ids, [], () => rank).assignments);
  assert.equal(samples.length, 9);
  assert.equal(samples.filter((draw) => draw.get(draw.get("a")) === "a").length, 3);
  assert.ok(samples.some((draw) => draw.get("a") === "b" && draw.get("b") === "c" &&
    draw.get("c") === "d" && draw.get("d") === "a"));
});

test("fixed-seed frequencies match exhaustive theoretical probabilities", (t) => {
  for (const [id, ids] of [["familias agrupadas", people(4)], ["restricciones dirigidas y mutuas", people(5)]]) {
    const restrictions = ids.length === 4 ? [] : [
      edge(ids[0], ids[1]), edge(ids[1], ids[0]), edge(ids[2], ids[3]),
    ];
    const expected = enumerate(ids, restrictions);
    const observed = new Map(expected.map((value) => [value, 0]));
    const random = seeded(0x3a968e13 + ids.length);
    const count = 12000;
    for (let index = 0; index < count; index++) {
      const ordered = index % 2 ? ids : ids.slice().reverse();
      const outcome = validate(sampleDraw(ordered, restrictions, random), ids, restrictions);
      const value = key(outcome);
      assert.ok(observed.has(value));
      observed.set(value, observed.get(value) + 1);
    }
    const ideal = count / expected.length;
    let chiSquare = 0;
    for (const hits of observed.values()) {
      const difference = hits - ideal;
      assert.ok(Math.abs(difference) < 6 * Math.sqrt(ideal));
      chiSquare += difference ** 2 / ideal;
    }
    t.diagnostic(`${id}: n=${count}, resultados=${expected.length}, esperados=${ideal.toFixed(2)}, observados=${Math.min(...observed.values())}..${Math.max(...observed.values())}, chi²=${chiSquare.toFixed(2)}`);
  }
});

test("large-group rejection preserves uniform recipient probabilities with bounded attempts", (t) => {
  const ids = people(exactCountLimit + 1);
  const random = seeded(0x5c377af1);
  const observed = new Map(ids.slice(1).map((id) => [id, 0]));
  const count = 12000;
  let attempts = 0;
  for (let index = 0; index < count; index++) {
    const outcome = sampleDraw(index % 2 ? ids : ids.slice().reverse(), [], random);
    const map = validate(outcome, ids, []);
    attempts += outcome.attempts;
    const current = map.get(ids[0]);
    observed.set(current, observed.get(current) + 1);
  }
  const ideal = count / (ids.length - 1);
  const chiSquare = [...observed.values()].reduce((sum, actual) => {
    assert.ok(Math.abs(actual - ideal) < 6 * Math.sqrt(ideal));
    return sum + (actual - ideal) ** 2 / ideal;
  }, 0);
  t.diagnostic(`rechazo: n=${count}, esperados por destinatario=${ideal}, observados=${Math.min(...observed.values())}..${Math.max(...observed.values())}, chi²=${chiSquare.toFixed(2)}, intentos medios=${(attempts / count).toFixed(2)}`);
});

test("dense solvable, mathematically impossible and exhausted draws are distinguishable", (t) => {
  const dense = (ids) => ids.flatMap((giver, index) =>
    ids.filter((id) => id !== giver && id !== ids[(index + 1) % ids.length])
      .map((id) => edge(giver, id)));
  const small = people(exactCountLimit);
  assert.equal(validate(sampleDraw(small, dense(small)), small, dense(small)).get(small[0]), small[1]);
  const large = people(exactCountLimit + 1);
  const blockers = dense(large);
  let calls = 0;
  const started = performance.now();
  const exhausted = sampleDraw(large, blockers, (limit) => { calls++; return limit - 1; });
  const elapsed = performance.now() - started;
  assert.deepEqual(exhausted, {status: "exhausted", attempts: maxShuffleAttempts});
  assert.equal(calls, (large.length - 1) * maxShuffleAttempts);
  assert.deepEqual(sampleDraw(large, [...blockers, edge(large[0], large[1])], () => assert.fail("unnecessary draw")), {status: "impossible"});
  assert.throws(() => sampleDraw(large, blockers, () => 0, Infinity), RangeError);
  t.diagnostic(`límite adverso: ${calls} elecciones, ${elapsed.toFixed(1)} ms con generador de prueba`);
});

test("production generator completes feasible groups from 2 through 100", (t) => {
  const started = performance.now();
  for (let size = 2; size <= maxParticipants; size++) {
    const ids = people(size);
    const restrictions = size > 3 ? [edge(ids[0], ids[2]), edge(ids[2], ids[0])] : [];
    validate(sampleDraw(ids, restrictions), ids, restrictions);
  }
  assert.throws(() => sampleDraw(people(maxParticipants + 1), []));
  t.diagnostic(`99 tamaños con generador criptográfico: ${(performance.now() - started).toFixed(1)} ms`);
});

