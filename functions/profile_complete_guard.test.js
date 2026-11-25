"use strict";
const assert = require("assert");
const { isProfileCompleteData, assertProfileCompleteData } = require("./profile_complete_guard");

function httpsError(code, message, details) {
  const e = new Error(message);
  e.code = code;
  e.details = details;
  return e;
}

function test(name, fn) {
  fn();
  console.log("ok", name);
}

test("isProfileCompleteData exige a flag true", () => {
  assert.strictEqual(isProfileCompleteData(null), false);
  assert.strictEqual(isProfileCompleteData({}), false);
  assert.strictEqual(isProfileCompleteData({ profileComplete: false }), false);
  assert.strictEqual(isProfileCompleteData({ profileComplete: true }), true);
});

test("assertProfileCompleteData lança failed-precondition", () => {
  assert.throws(
    () => assertProfileCompleteData({ profileComplete: false }, { httpsError }),
    (e) => e.code === "failed-precondition" && e.details.code === "profile_incomplete",
  );
  assert.deepStrictEqual(
    assertProfileCompleteData({ profileComplete: true, name: "A" }, { httpsError }),
    { profileComplete: true, name: "A" },
  );
});

console.log("profile_complete_guard tests passed");
