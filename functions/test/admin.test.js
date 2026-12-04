const test = require("node:test");
const assert = require("node:assert/strict");
const {
  requireAdmin,
  validateAccountStatus,
  validateListingStatus,
  validateReportUpdate,
  validateVendorDecision,
} = require("../src/admin");

test("admin access requires both trusted custom claims", () => {
  assert.equal(
    requireAdmin({ auth: { uid: "admin-1", token: { admin: true, role: "Admin" } } }),
    "admin-1",
  );
  for (const token of [
    { admin: true, role: "Buyer" },
    { admin: false, role: "Admin" },
    { admin: true },
  ]) {
    assert.throws(
      () => requireAdmin({ auth: { uid: "user-1", token } }),
      { code: "permission-denied" },
    );
  }
  assert.throws(() => requireAdmin({}), { code: "permission-denied" });
});

test("vendor rejection requires a reason and approval discards it", () => {
  assert.deepEqual(validateVendorDecision("approved"), {
    decision: "approved",
    reason: "",
  });
  assert.throws(
    () => validateVendorDecision("rejected", " "),
    { code: "invalid-argument" },
  );
  assert.deepEqual(validateVendorDecision("rejected", "Incomplete details"), {
    decision: "rejected",
    reason: "Incomplete details",
  });
});

test("status and report validators reject unsafe transitions", () => {
  assert.equal(validateAccountStatus("suspended"), "suspended");
  assert.throws(() => validateAccountStatus("admin"), { code: "invalid-argument" });
  assert.deepEqual(validateListingStatus("removed", "Unsafe product"), {
    status: "removed",
    reason: "Unsafe product",
  });
  assert.throws(() => validateListingStatus("removed", ""), {
    code: "invalid-argument",
  });
  assert.throws(
    () => validateReportUpdate("resolved", ""),
    { code: "invalid-argument" },
  );
  assert.deepEqual(validateReportUpdate("under_review", "Investigating"), {
    status: "under_review",
    remark: "Investigating",
  });
});
