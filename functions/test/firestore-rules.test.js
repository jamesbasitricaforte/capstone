const fs = require("node:fs");
const path = require("node:path");
const test = require("node:test");
const assert = require("node:assert/strict");
const {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} = require("@firebase/rules-unit-testing");
const {
  doc,
  getDoc,
  setDoc,
  updateDoc,
  serverTimestamp,
  Timestamp,
  writeBatch,
} = require("firebase/firestore");

const projectId = "demo-local-vendor-marketplace";
let environment;

test.before(async () => {
  environment = await initializeTestEnvironment({
    projectId,
    firestore: {
      rules: fs.readFileSync(
        path.join(__dirname, "..", "..", "firestore.rules"),
        "utf8",
      ),
    },
  });
});

test.after(async () => {
  await environment?.cleanup();
});

test.beforeEach(async () => {
  await environment.clearFirestore();
  await environment.withSecurityRulesDisabled(async (context) => {
    const firestore = context.firestore();
    await Promise.all([
      setDoc(doc(firestore, "users/buyer-1"), {
        role: "Buyer",
        email: "buyer@example.com",
        account_status: "active",
      }),
      setDoc(doc(firestore, "users/vendor-1"), {
        role: "Vendor",
        email: "vendor1@example.com",
        account_status: "active",
        vendor_approval_status: "approved",
      }),
      setDoc(doc(firestore, "users/vendor-pending"), {
        role: "Vendor",
        email: "vendor@example.com",
        account_status: "active",
        vendor_approval_status: "pending",
      }),
      setDoc(doc(firestore, "listings/listing-1"), {
        id: "listing-1",
        owner_uid: "vendor-1",
        status: "active",
        moderation_status: "approved",
      }),
      setDoc(doc(firestore, "marketplace_transactions/order-1"), {
        kind: "order",
        buyer_uid: "buyer-1",
        vendor_uid: "vendor-1",
        status: "pending_vendor_confirmation",
        total: 25,
      }),
      setDoc(doc(firestore, "marketplace_reports/report-1"), {
        reporter_uid: "buyer-1",
        status: "pending",
      }),
      setDoc(
        doc(firestore, "marketplace_conversations/pair:buyer-1:vendor-1"),
        {
          listing_id: "listing-1",
          listing_name: "Produce",
          buyer_uid: "buyer-1",
          vendor_uid: "vendor-1",
          buyer_label: "Buyer",
          vendor_label: "Vendor",
          buyer_photo_url: null,
          vendor_photo_url: null,
          buyer_photo_bytes: null,
          vendor_photo_bytes: null,
          last_message: "",
          hidden_by: [],
          updated_at: serverTimestamp(),
        },
      ),
      setDoc(doc(firestore, "admin_notifications/notification-1"), {
        read: false,
      }),
      setDoc(doc(firestore, "admin_activity_logs/log-1"), {
        action: "vendor_approved",
      }),
    ]);
  });
});

test("verified allowlisted Super Admin can read protected records", async () => {
  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();

  await assertSucceeds(getDoc(doc(admin, "users/buyer-1")));
  await assertSucceeds(getDoc(doc(admin, "marketplace_transactions/order-1")));
  await assertSucceeds(getDoc(doc(admin, "marketplace_reports/report-1")));
  await assertSucceeds(
    getDoc(doc(admin, "admin_notifications/notification-1")),
  );
  await assertSucceeds(getDoc(doc(admin, "admin_activity_logs/log-1")));
});

test("admin Firestore operations write constrained status and audit fields", async () => {
  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();

  const accountBatch = writeBatch(admin);
  accountBatch.update(doc(admin, "users/buyer-1"), {
    account_status: "suspended",
    account_status_reason: "Repeated policy violations",
    account_status_updated_at: serverTimestamp(),
    account_status_updated_by: "admin-1",
  });
  accountBatch.set(doc(admin, "admin_activity_logs/suspend-action"), {
    admin_uid: "admin-1",
    admin_email: "jamesbasitricaforte@gmail.com",
    admin_name: "Super Admin",
    action: "account_suspended",
    target_type: "user",
    target_id: "buyer-1",
    description: "Buyer suspended: Repeated policy violations",
    created_at: serverTimestamp(),
  });
  await assertSucceeds(accountBatch.commit());
  const suspendedBuyer = environment.authenticatedContext("buyer-1", {
    email: "buyer@example.com",
  }).firestore();
  await assertFails(
    setDoc(doc(suspendedBuyer, "marketplace_reports/report-2"), {
      reporter_uid: "buyer-1",
      reporter_email: "buyer@example.com",
      target_type: "user",
      target_id: "vendor-1",
      reason: "Report reason",
      details: "",
      status: "pending",
      created_at: serverTimestamp(),
    }),
  );

  const vendorBatch = writeBatch(admin);
  vendorBatch.update(doc(admin, "users/vendor-pending"), {
    vendor_approval_status: "rejected",
    vendor_rejection_reason: "Missing application details",
    vendor_reviewed_at: serverTimestamp(),
    vendor_reviewed_by: "admin-1",
  });
  vendorBatch.set(doc(admin, "users/vendor-pending/notifications/notice-1"), {
    type: "vendor_application",
    title: "Vendor application rejected",
    message: "Missing application details",
    created_at: serverTimestamp(),
  });
  vendorBatch.set(doc(admin, "admin_activity_logs/vendor-action"), {
    admin_uid: "admin-1",
    admin_email: "jamesbasitricaforte@gmail.com",
    admin_name: "Super Admin",
    action: "vendor_rejected",
    target_type: "user",
    target_id: "vendor-pending",
    description: "Rejected a vendor application.",
    created_at: serverTimestamp(),
  });
  await assertSucceeds(vendorBatch.commit());

  const listingBatch = writeBatch(admin);
  listingBatch.update(doc(admin, "listings/listing-1"), {
    moderation_status: "removed",
    moderation_reason: "Inappropriate listing",
    moderated_at: serverTimestamp(),
    moderated_by: "admin-1",
    status_before_moderation: "active",
  });
  listingBatch.set(doc(admin, "admin_activity_logs/listing-action"), {
    admin_uid: "admin-1",
    admin_email: "jamesbasitricaforte@gmail.com",
    admin_name: "Super Admin",
    action: "listing_removed",
    target_type: "listing",
    target_id: "listing-1",
    description: "Removed a product listing.",
    created_at: serverTimestamp(),
  });
  await assertSucceeds(listingBatch.commit());
});

test("report reviews require an immutable history entry and audit log", async () => {
  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();
  const batch = writeBatch(admin);
  batch.update(doc(admin, "marketplace_reports/report-1"), {
    status: "under_review",
    admin_remark: "Investigating",
    reviewed_at: serverTimestamp(),
    reviewed_by: "admin-1",
    updated_at: serverTimestamp(),
  });
  batch.set(doc(admin, "marketplace_reports/report-1/history/event-1"), {
    admin_uid: "admin-1",
    admin_email: "jamesbasitricaforte@gmail.com",
    admin_name: "Super Admin",
    previous_status: "pending",
    new_status: "under_review",
    remark: "Investigating",
    action: "report_status_changed",
    created_at: serverTimestamp(),
  });
  batch.set(doc(admin, "admin_activity_logs/report-action-1"), {
    admin_uid: "admin-1",
    admin_email: "jamesbasitricaforte@gmail.com",
    admin_name: "Super Admin",
    action: "report_under_review",
    target_type: "report",
    target_id: "report-1",
    description: "Changed report status from pending to under_review: Investigating",
    created_at: serverTimestamp(),
  });

  await assertSucceeds(batch.commit());
  await assertFails(
    updateDoc(doc(admin, "marketplace_reports/report-1/history/event-1"), {
      remark: "Edited history",
    }),
  );
});

test("Super Admin authorization requires verified allowlisted email", async () => {
  const unverified = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: false,
  }).firestore();
  const otherEmail = environment.authenticatedContext("other-admin", {
    email: "other@example.com",
    email_verified: true,
  }).firestore();

  await assertFails(getDoc(doc(unverified, "users/buyer-1")));
  await assertFails(getDoc(doc(otherEmail, "users/buyer-1")));
});

test("Super Admin can only update notification read state", async () => {
  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();
  await assertSucceeds(
    updateDoc(doc(admin, "admin_notifications/notification-1"), {
      read: true,
      read_at: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(admin, "admin_notifications/notification-1"), {
      title: "Forged notification",
    }),
  );
});

test("security reports and audit events are privacy protected", async () => {
  const buyer = environment.authenticatedContext("buyer-1", {
    email: "buyer@example.com",
  }).firestore();
  await assertSucceeds(
    setDoc(doc(buyer, "marketplace_reports/security-1"), {
      reporter_uid: "buyer-1",
      reporter_email: "buyer@example.com",
      target_type: "security",
      target_id: "application",
      reason: "Suspicious account access",
      details: "I found an account using my old login.",
      status: "pending",
      created_at: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    setDoc(doc(buyer, "security_events/event-1"), {
      user_uid: "buyer-1",
      user_role: "Buyer",
      action: "password_changed",
      target_id: "buyer-1",
      result: "success",
      created_at: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(buyer, "security_events/event-1"), {
      result: "blocked",
    }),
  );
  await assertFails(
    getDoc(doc(buyer, "security_events/event-1")),
  );

  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();
  await assertSucceeds(getDoc(doc(admin, "security_events/event-1")));
  await assertSucceeds(getDoc(doc(admin, "marketplace_reports/security-1")));
});

test("buyers and vendors cannot modify admin records or protected roles", async () => {
  const buyer = environment.authenticatedContext("buyer-1").firestore();
  await assertFails(
    updateDoc(doc(buyer, "marketplace_transactions/order-1"), {
      total: 999,
    }),
  );
  for (const userId of ["buyer-1", "vendor-1"]) {
    const user = environment.authenticatedContext(userId).firestore();
    await assertFails(getDoc(doc(user, "users/other-user")));
    await assertFails(
      getDoc(doc(user, "admin_notifications/notification-1")),
    );
    await assertFails(getDoc(doc(user, "admin_activity_logs/log-1")));
    await assertFails(
      setDoc(doc(user, `admin_activity_logs/${userId}-forged`), {
        action: "vendor_approved",
      }),
    );
  }
  await assertFails(
    updateDoc(doc(buyer, "users/buyer-1"), {
      role: "super_admin",
    }),
  );
  await assertFails(
    updateDoc(doc(buyer, "users/buyer-1"), {
      account_status: "suspended",
    }),
  );
  const admin = environment.authenticatedContext("admin-1", {
    email: "jamesbasitricaforte@gmail.com",
    email_verified: true,
  }).firestore();
  await assertFails(
    updateDoc(doc(admin, "marketplace_transactions/order-1"), {
      total: 999,
    }),
  );
});

test("voice calls become accept-ready only after an offer is written", async () => {
  const caller = environment.authenticatedContext("buyer-1").firestore();
  const receiver = environment.authenticatedContext("vendor-1").firestore();
  const callReference = doc(caller, "calls/call-1");

  await assertSucceeds(
    setDoc(callReference, {
      callId: "call-1",
      conversationId: "pair:buyer-1:vendor-1",
      callerId: "buyer-1",
      callerName: "Buyer",
      callerPhoto: null,
      receiverId: "vendor-1",
      receiverName: "Vendor",
      receiverPhoto: null,
      callType: "voice",
      status: "calling",
      offer: null,
      answer: null,
      createdAt: serverTimestamp(),
      acceptedAt: null,
      connectedAt: null,
      endedAt: null,
      endedBy: null,
      updatedAt: serverTimestamp(),
    }),
  );

  await assertFails(
    updateDoc(doc(receiver, "calls/call-1"), {
      status: "accepted",
      acceptedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );

  await assertSucceeds(
    updateDoc(callReference, {
      status: "ringing",
      offer: { type: "offer", sdp: "test-offer-sdp" },
      updatedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(doc(receiver, "calls/call-1"), {
      status: "accepted",
      acceptedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(caller, "calls/call-1"), {
      status: "missed",
      endedAt: serverTimestamp(),
      endedBy: "buyer-1",
      updatedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    setDoc(doc(caller, "calls/call-1/callerCandidates/candidate-1"), {
      candidate: "candidate:1 1 UDP 1 192.0.2.1 12345 typ host",
      sdpMid: "audio",
      sdpMLineIndex: 0,
      createdAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(doc(receiver, "calls/call-1"), {
      status: "connecting",
      answer: { type: "answer", sdp: "test-answer-sdp" },
      updatedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    setDoc(doc(receiver, "calls/call-1/receiverCandidates/candidate-1"), {
      candidate: "candidate:2 1 UDP 1 192.0.2.2 12346 typ host",
      sdpMid: "audio",
      sdpMLineIndex: 0,
      createdAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(doc(caller, "calls/call-1"), {
      status: "connected",
      connectedAt: serverTimestamp(),
      updatedAt: serverTimestamp(),
    }),
  );
  const unauthorized = environment.authenticatedContext("other-user").firestore();
  await assertFails(getDoc(doc(unauthorized, "calls/call-1")));
  await assertFails(
    updateDoc(doc(receiver, "calls/call-1"), {
      status: "ended",
      endedAt: serverTimestamp(),
      endedBy: "buyer-1",
      updatedAt: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    updateDoc(doc(caller, "calls/call-1"), {
      status: "ended",
      endedAt: serverTimestamp(),
      endedBy: "buyer-1",
      durationSeconds: 30,
      updatedAt: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(receiver, "calls/call-1"), {
      callerId: "vendor-1",
    }),
  );
});

test("marketplace orders accept GCash and cash-on-pickup payment fields", async () => {
  await environment.withSecurityRulesDisabled(async (context) => {
    const firestore = context.firestore();
    await Promise.all([
      setDoc(doc(firestore, "listings/listing-gcash"), {
        id: "listing-gcash",
        owner_uid: "vendor-1",
        vendor_uid: "vendor-1",
        status: "active",
        moderation_status: "approved",
        availability: true,
        price: 25,
        quantity: "10",
      }),
      setDoc(doc(firestore, "listings/listing-cash"), {
        id: "listing-cash",
        owner_uid: "vendor-1",
        vendor_uid: "vendor-1",
        status: "active",
        moderation_status: "approved",
        availability: true,
        price: 40,
        quantity: "10",
      }),
    ]);
  });

  const buyer = environment.authenticatedContext("buyer-1", {
    email: "buyer@example.com",
  }).firestore();

  const orderData = (id, listingId, overrides) => ({
    id,
    kind: "order",
    buyer_uid: "buyer-1",
    buyer_email: "buyer@example.com",
    buyer_name: "Marketplace Buyer",
    vendor_uid: "vendor-1",
    listing_id: listingId,
    listing: { id: listingId },
    quantity: 2,
    unit_price: 25,
    total: 50,
    status: "pending_vendor_confirmation",
    buyer_hidden: false,
    payment_method: "cash_on_pickup",
    payment_status: "pay_on_pickup",
    payment_reference: null,
    payment_payer_number: null,
    created_at: serverTimestamp(),
    ...overrides,
  });

  const gcashBatch = writeBatch(buyer);
  gcashBatch.update(doc(buyer, "listings/listing-gcash"), {
    quantity: "8",
    availability: true,
    status: "active",
    updated_at: serverTimestamp(),
    last_inventory_transaction_id: "order-gcash",
  });
  gcashBatch.set(
    doc(buyer, "marketplace_transactions/order-gcash"),
    orderData("order-gcash", "listing-gcash", {
      payment_method: "gcash",
      payment_status: "pending_verification",
      payment_reference: "GCASH-REF-123456",
      payment_payer_number: "09171234567",
    }),
  );
  await assertSucceeds(gcashBatch.commit());

  const invalidGcashBatch = writeBatch(buyer);
  invalidGcashBatch.update(doc(buyer, "listings/listing-cash"), {
    quantity: "8",
    availability: true,
    status: "active",
    updated_at: serverTimestamp(),
    last_inventory_transaction_id: "order-invalid-gcash",
  });
  invalidGcashBatch.set(
    doc(buyer, "marketplace_transactions/order-invalid-gcash"),
    orderData("order-invalid-gcash", "listing-cash", {
      unit_price: 40,
      total: 80,
      payment_method: "gcash",
      payment_status: "pending_verification",
      payment_reference: "short",
    }),
  );
  await assertFails(invalidGcashBatch.commit());

  const cashBatch = writeBatch(buyer);
  cashBatch.update(doc(buyer, "listings/listing-gcash"), {
    quantity: "7",
    availability: true,
    status: "active",
    updated_at: serverTimestamp(),
    last_inventory_transaction_id: "order-cash",
  });
  cashBatch.set(
    doc(buyer, "marketplace_transactions/order-cash"),
    orderData("order-cash", "listing-gcash", {
      quantity: 1,
      total: 25,
    }),
  );
  await assertSucceeds(cashBatch.commit());

  const invalidCashBatch = writeBatch(buyer);
  invalidCashBatch.update(doc(buyer, "listings/listing-cash"), {
    quantity: "9",
    availability: true,
    status: "active",
    updated_at: serverTimestamp(),
    last_inventory_transaction_id: "order-invalid-cash",
  });
  invalidCashBatch.set(
    doc(buyer, "marketplace_transactions/order-invalid-cash"),
    orderData("order-invalid-cash", "listing-cash", {
      unit_price: 40,
      total: 40,
      quantity: 1,
      payment_reference: "SHOULD-NOT-BE-HERE",
    }),
  );
  await assertFails(invalidCashBatch.commit());
});

test("vendors can review other vendors but not their own store", async () => {
  await environment.withSecurityRulesDisabled(async (context) => {
    const firestore = context.firestore();
    await Promise.all([
      setDoc(doc(firestore, "users/vendor-2"), {
        role: "Vendor",
        email: "vendor2@example.com",
        account_status: "active",
        vendor_approval_status: "approved",
      }),
      setDoc(doc(firestore, "marketplace_transactions/completed-order"), {
        kind: "order",
        buyer_uid: "vendor-2",
        vendor_uid: "vendor-1",
        status: "completed",
        total: 50,
      }),
    ]);
  });

  const reviewer = environment.authenticatedContext("vendor-2", {
    email: "vendor2@example.com",
  }).firestore();
  await assertSucceeds(
    setDoc(doc(reviewer, "vendor_reviews/vendor-1_vendor-2_completed-order"), {
      id: "vendor-1_vendor-2_completed-order",
      vendor_uid: "vendor-1",
      buyer_uid: "vendor-2",
      buyer_name: "Vendor Two",
      buyer_photo_url: null,
      order_id: "completed-order",
      rating: 5,
      comment: "Reliable fellow vendor",
      is_verified_purchase: true,
      created_at: serverTimestamp(),
    }),
  );

  const owner = environment.authenticatedContext("vendor-1", {
    email: "vendor1@example.com",
  }).firestore();
  await assertFails(
    setDoc(doc(owner, "vendor_reviews/vendor-1_vendor-1_store"), {
      id: "vendor-1_vendor-1_store",
      vendor_uid: "vendor-1",
      buyer_uid: "vendor-1",
      buyer_name: "Vendor One",
      buyer_photo_url: null,
      order_id: null,
      rating: 5,
      comment: "Reviewing my own store",
      is_verified_purchase: false,
      created_at: serverTimestamp(),
    }),
  );
});

test("listing comments are public to read and restricted to buyers and vendors", async () => {
  const guest = environment.unauthenticatedContext().firestore();
  const buyer = environment.authenticatedContext("buyer-1", {
    email: "buyer@example.com",
  }).firestore();
  const vendor = environment.authenticatedContext("vendor-1", {
    email: "vendor1@example.com",
  }).firestore();

  await assertSucceeds(
    setDoc(doc(buyer, "listings/listing-1/comments/comment-1"), {
      listing_id: "listing-1",
      author_uid: "buyer-1",
      author_name: "Marketplace Buyer",
      author_role: "Buyer",
      text: "Is this available on Saturday?",
      created_at: serverTimestamp(),
    }),
  );
  await assertSucceeds(
    setDoc(doc(vendor, "listings/listing-1/comments/comment-2"), {
      listing_id: "listing-1",
      author_uid: "vendor-1",
      author_name: "Vendor One",
      author_role: "Vendor",
      text: "Yes, until noon.",
      created_at: serverTimestamp(),
    }),
  );
  await assertSucceeds(getDoc(doc(guest, "listings/listing-1/comments/comment-1")));
  await assertSucceeds(
    getDoc(doc(guest, "listings/listing-1/comments/comment-2")),
  );

  await assertFails(
    setDoc(doc(buyer, "listings/listing-1/comments/comment-3"), {
      listing_id: "listing-1",
      author_uid: "buyer-1",
      author_name: "Marketplace Buyer",
      author_role: "Vendor",
      text: "Pretending to be a vendor",
      created_at: serverTimestamp(),
    }),
  );
  await assertFails(
    updateDoc(doc(buyer, "listings/listing-1/comments/comment-1"), {
      text: "Edited comment",
    }),
  );
  await assertFails(
    setDoc(doc(guest, "listings/listing-1/comments/comment-4"), {
      listing_id: "listing-1",
      author_uid: "guest-1",
      author_name: "Guest",
      author_role: "Buyer",
      text: "Guest comment",
      created_at: serverTimestamp(),
    }),
  );
});

