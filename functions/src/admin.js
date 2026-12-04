const { HttpsError } = require("firebase-functions/v2/https");

function requireAdmin(request) {
  const token = request.auth?.token;
  if (token?.admin !== true || token?.role !== "Admin") {
    throw new HttpsError("permission-denied", "Administrator access is required.");
  }
  return request.auth.uid;
}

function requiredText(value, field, maximumLength) {
  if (typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} is required.`);
  }
  const normalized = value.trim();
  if (normalized.length === 0 || normalized.length > maximumLength) {
    throw new HttpsError(
      "invalid-argument",
      `${field} must be between 1 and ${maximumLength} characters.`,
    );
  }
  return normalized;
}

function validateVendorDecision(decision, reason) {
  if (decision !== "approved" && decision !== "rejected") {
    throw new HttpsError("invalid-argument", "Choose approved or rejected.");
  }
  if (decision === "rejected") {
    return {
      decision,
      reason: requiredText(reason, "A rejection reason", 1000),
    };
  }
  return { decision, reason: "" };
}

function validateAccountStatus(status) {
  if (status !== "active" && status !== "suspended") {
    throw new HttpsError("invalid-argument", "Choose active or suspended.");
  }
  return status;
}

function validateListingStatus(status, reason) {
  if (status !== "approved" && status !== "removed") {
    throw new HttpsError("invalid-argument", "Choose approved or removed.");
  }
  return {
    status,
    reason: status === "removed"
      ? requiredText(reason, "A removal reason", 1000)
      : "",
  };
}

function validateReportUpdate(status, remark) {
  const allowedStatuses = ["pending", "under_review", "resolved", "rejected"];
  if (!allowedStatuses.includes(status)) {
    throw new HttpsError("invalid-argument", "Choose a valid report status.");
  }
  const normalizedRemark = typeof remark === "string" ? remark.trim() : "";
  if (normalizedRemark.length > 2000) {
    throw new HttpsError(
      "invalid-argument",
      "Admin remarks must be 2,000 characters or fewer.",
    );
  }
  if (["resolved", "rejected"].includes(status) && normalizedRemark.length === 0) {
    throw new HttpsError(
      "invalid-argument",
      "Add a remark before resolving or rejecting a report.",
    );
  }
  return { status, remark: normalizedRemark };
}

module.exports = {
  requireAdmin,
  requiredText,
  validateAccountStatus,
  validateListingStatus,
  validateReportUpdate,
  validateVendorDecision,
};
