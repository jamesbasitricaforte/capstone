const { initializeApp } = require("firebase-admin/app");
const { getAuth } = require("firebase-admin/auth");
const { FieldValue, getFirestore } = require("firebase-admin/firestore");
const {
  onDocumentCreated,
  onDocumentUpdated,
} = require("firebase-functions/v2/firestore");
const { HttpsError, onCall } = require("firebase-functions/v2/https");
const {
  requireAdmin,
  requiredText,
  validateAccountStatus,
  validateListingStatus,
  validateReportUpdate,
  validateVendorDecision,
} = require("./src/admin");

initializeApp();

const REGION = "us-central1";

// App Check enforcement stays off until Firebase Console enrollment and a
// monitor-mode review are complete. Set ENFORCE_APP_CHECK=true when ready.
const ENFORCE_APP_CHECK = process.env.ENFORCE_APP_CHECK === "true";
const callableOptions = { region: REGION, enforceAppCheck: ENFORCE_APP_CHECK };
const db = getFirestore();

function actorDetails(request, uid) {
  const token = request.auth?.token ?? {};
  return {
    admin_uid: uid,
    admin_email: typeof token.email === "string" ? token.email : "",
    admin_name: typeof token.name === "string" ? token.name : "",
  };
}

function addActivity(batch, request, uid, action, targetType, targetId, description) {
  batch.set(db.collection("admin_activity_logs").doc(), {
    ...actorDetails(request, uid),
    action,
    target_type: targetType,
    target_id: targetId,
    description,
    created_at: FieldValue.serverTimestamp(),
  });
}

async function addAdminNotification(
  notificationId,
  type,
  targetType,
  targetId,
  title,
  message,
) {
  const reference = db.collection("admin_notifications").doc(notificationId);
  try {
    await reference.create({
    type,
    target_type: targetType,
    target_id: targetId,
    title,
    message,
    read: false,
    created_at: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    if (error.code !== 6 && error.code !== "already-exists") throw error;
  }
}

exports.reviewVendorApplication = onCall(callableOptions, async (request) => {
  const adminUid = requireAdmin(request);
  const userId = requiredText(request.data?.userId, "User ID", 128);
  const { decision, reason } = validateVendorDecision(
    request.data?.decision,
    request.data?.reason,
  );
  const userRef = db.collection("users").doc(userId);
  const userSnapshot = await userRef.get();
  const profile = userSnapshot.data();
  if (!userSnapshot.exists || profile?.role !== "Vendor") {
    throw new HttpsError("not-found", "The vendor application was not found.");
  }
  if (profile.account_status === "suspended") {
    throw new HttpsError(
      "failed-precondition",
      "Reactivate this vendor account before reviewing its application.",
    );
  }

  const batch = db.batch();
  batch.update(userRef, {
    vendor_approval_status: decision,
    vendor_rejection_reason: decision === "rejected" ? reason : FieldValue.delete(),
    vendor_reviewed_at: FieldValue.serverTimestamp(),
    vendor_reviewed_by: adminUid,
  });
  batch.set(userRef.collection("notifications").doc(), {
    type: "vendor_application",
    title: decision === "approved" ? "Vendor application approved" : "Vendor application rejected",
    message: decision === "approved"
      ? "Your vendor application was approved. You can now publish listings."
      : `Your vendor application was rejected: ${reason}`,
    created_at: FieldValue.serverTimestamp(),
  });
  addActivity(
    batch,
    request,
    adminUid,
    `vendor_${decision}`,
    "user",
    userId,
    decision === "approved"
      ? "Approved a vendor application."
      : `Rejected a vendor application: ${reason}`,
  );
  await batch.commit();
  return { success: true };
});

exports.setUserAccountStatus = onCall(callableOptions, async (request) => {
  const adminUid = requireAdmin(request);
  const userId = requiredText(request.data?.userId, "User ID", 128);
  const status = validateAccountStatus(request.data?.status);
  const reason = requiredText(request.data?.reason, "A status-change reason", 1000);
  if (userId === adminUid) {
    throw new HttpsError("failed-precondition", "You cannot suspend your own account.");
  }

  const userRecord = await getAuth().getUser(userId);
  if (userRecord.customClaims?.admin === true ||
      userRecord.customClaims?.role === "Admin") {
    throw new HttpsError("failed-precondition", "An administrator account cannot be changed here.");
  }
  const userRef = db.collection("users").doc(userId);
  const profileSnapshot = await userRef.get();
  if (!profileSnapshot.exists) {
    throw new HttpsError("not-found", "The user profile was not found.");
  }
  const role = profileSnapshot.data()?.role;
  if (role !== "Buyer" && role !== "Vendor") {
    throw new HttpsError("failed-precondition", "Only buyer and vendor accounts can be changed.");
  }

  const batch = db.batch();
  batch.update(userRef, {
    account_status: status,
    account_status_reason: reason,
    account_status_updated_at: FieldValue.serverTimestamp(),
    account_status_updated_by: adminUid,
  });
  addActivity(
    batch,
    request,
    adminUid,
    status === "suspended" ? "account_suspended" : "account_reactivated",
    "user",
    userId,
    `${role} account set to ${status}: ${reason}`,
  );
  await batch.commit();
  try {
    await getAuth().updateUser(userId, { disabled: status === "suspended" });
    if (status === "suspended") {
      await getAuth().revokeRefreshTokens(userId);
    }
  } catch (error) {
    throw new HttpsError(
      "internal",
      `The account status was saved, but Firebase Authentication could not be updated: ${error.message}`,
    );
  }
  return { success: true };
});

exports.moderateListing = onCall(callableOptions, async (request) => {
  const adminUid = requireAdmin(request);
  const listingId = requiredText(request.data?.listingId, "Listing ID", 128);
  const { status, reason } = validateListingStatus(
    request.data?.status,
    request.data?.reason,
  );
  const listingRef = db.collection("listings").doc(listingId);
  const listingSnapshot = await listingRef.get();
  if (!listingSnapshot.exists) {
    throw new HttpsError("not-found", "The product listing was not found.");
  }
  const batch = db.batch();
  const update = {
    moderation_status: status,
    moderation_reason: status === "removed" ? reason : FieldValue.delete(),
    moderated_at: FieldValue.serverTimestamp(),
    moderated_by: adminUid,
  };
  if (status === "removed") update.status_before_moderation = listingSnapshot.data()?.status ?? "active";
  else update.status_before_moderation = FieldValue.delete();
  batch.update(listingRef, update);
  addActivity(
    batch,
    request,
    adminUid,
    status === "removed" ? "listing_removed" : "listing_restored",
    "listing",
    listingId,
    status === "removed" ? `Removed a product listing: ${reason}` : "Restored a product listing.",
  );
  await batch.commit();
  return { success: true };
});

exports.updateMarketplaceReport = onCall(callableOptions, async (request) => {
  const adminUid = requireAdmin(request);
  const reportId = requiredText(request.data?.reportId, "Report ID", 128);
  const { status, remark } = validateReportUpdate(
    request.data?.status,
    request.data?.remark,
  );
  const reportRef = db.collection("marketplace_reports").doc(reportId);
  const historyRef = reportRef.collection("history").doc();
  const reportSnapshot = await reportRef.get();
  if (!reportSnapshot.exists) {
    throw new HttpsError("not-found", "The complaint or report was not found.");
  }

  const before = reportSnapshot.data()?.status ?? "pending";
  const batch = db.batch();
  batch.update(reportRef, {
    status,
    admin_remark: remark,
    reviewed_at: FieldValue.serverTimestamp(),
    reviewed_by: adminUid,
    updated_at: FieldValue.serverTimestamp(),
  });
  batch.set(historyRef, {
    ...actorDetails(request, adminUid),
    previous_status: before,
    new_status: status,
    remark,
    action: "report_status_changed",
    created_at: FieldValue.serverTimestamp(),
  });
  addActivity(
    batch,
    request,
    adminUid,
    `report_${status}`,
    "report",
    reportId,
    `Changed report status from ${before} to ${status}${remark ? `: ${remark}` : ""}`,
  );
  await batch.commit();
  return { success: true };
});

exports.markAdminNotificationRead = onCall(callableOptions, async (request) => {
  requireAdmin(request);
  const notificationId = requiredText(
    request.data?.notificationId,
    "Notification ID",
    128,
  );
  const notificationRef = db.collection("admin_notifications").doc(notificationId);
  const snapshot = await notificationRef.get();
  if (!snapshot.exists) {
    throw new HttpsError("not-found", "The notification was not found.");
  }
  await notificationRef.update({
    read: true,
    read_at: FieldValue.serverTimestamp(),
  });
  return { success: true };
});

exports.onVendorApplicationCreated = onDocumentCreated(
  { region: REGION, document: "users/{userId}" },
  async (event) => {
    const profile = event.data?.data();
    if (profile?.role !== "Vendor") return;
    await addAdminNotification(
      `vendor-${event.params.userId}`,
      "vendor_application",
      "user",
      event.params.userId,
      "New vendor application",
      `${profile.company_name || profile.full_name || "A vendor"} submitted an application.`,
    );
  },
);

exports.onListingCreated = onDocumentCreated(
  { region: REGION, document: "listings/{listingId}" },
  async (event) => {
    const listing = event.data?.data();
    if (!listing) return;
    await addAdminNotification(
      `listing-${event.params.listingId}`,
      "new_listing",
      "listing",
      event.params.listingId,
      "New product listing",
      `${listing.name || "A product"} was posted by ${listing.vendor || "a vendor"}.`,
    );
  },
);

exports.onMarketplaceReportCreated = onDocumentCreated(
  { region: REGION, document: "marketplace_reports/{reportId}" },
  async (event) => {
    const report = event.data?.data();
    if (!report) return;
    await addAdminNotification(
      `report-${event.params.reportId}`,
      "new_report",
      "report",
      event.params.reportId,
      "New complaint or report",
      `${report.target_type || "Marketplace"} report: ${report.reason || "No reason provided"}`,
    );
  },
);

exports.onMarketplaceTransactionCreated = onDocumentCreated(
  { region: REGION, document: "marketplace_transactions/{transactionId}" },
  async (event) => {
    const transaction = event.data?.data();
    if (!transaction || transaction.kind !== "order") return;
    await addAdminNotification(
      `order-${event.params.transactionId}`,
      "order_issue",
      "transaction",
      event.params.transactionId,
      "New marketplace order",
      `Order status: ${transaction.status || "pending"}. No payment processing is configured.`,
    );
  },
);

exports.onUserAccountStatusChanged = onDocumentUpdated(
  { region: REGION, document: "users/{userId}" },
  async (event) => {
    const before = event.data?.before.data();
    const after = event.data?.after.data();
    if (!before || !after || before.account_status === after.account_status) return;
    await addAdminNotification(
      `account-${event.params.userId}-${event.id}`,
      "account_status",
      "user",
      event.params.userId,
      "Account status changed",
      `${after.role || "User"} account status is now ${after.account_status || "active"}.`,
    );
  },
);
