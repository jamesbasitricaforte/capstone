const { initializeApp } = require("firebase-admin/app");
const { FieldPath, getFirestore } = require("firebase-admin/firestore");

async function backfill(collectionName, updateForDocument) {
  const collection = getFirestore().collection(collectionName);
  let cursor;
  let updated = 0;
  while (true) {
    let query = collection.orderBy(FieldPath.documentId()).limit(400);
    if (cursor) query = query.startAfter(cursor);
    const snapshot = await query.get();
    if (snapshot.empty) break;

    const batch = getFirestore().batch();
    let pageUpdated = 0;
    for (const document of snapshot.docs) {
      const updates = updateForDocument(document.data());
      if (Object.keys(updates).length === 0) continue;
      batch.update(document.ref, updates);
      updated++;
      pageUpdated++;
    }
    if (pageUpdated > 0) await batch.commit();
    cursor = snapshot.docs[snapshot.docs.length - 1];
    if (snapshot.docs.length < 400) break;
  }
  return updated;
}

async function main() {
  const projectId = process.env.GCLOUD_PROJECT || process.env.FIREBASE_PROJECT_ID;
  if (!projectId) {
    throw new Error("Set GCLOUD_PROJECT or FIREBASE_PROJECT_ID to the existing Firebase project ID.");
  }
  initializeApp({ projectId });

  const userUpdates = await backfill("users", (data) => ({
    ...(data.account_status == null ? { account_status: "active" } : {}),
    ...(data.role === "Vendor" && data.vendor_approval_status == null
      ? { vendor_approval_status: "approved" }
      : {}),
  }));
  const listingUpdates = await backfill("listings", (data) => ({
    ...(data.moderation_status == null
      ? { moderation_status: "approved" }
      : {}),
  }));
  console.log(
    `Backfill complete for ${projectId}: updated ${userUpdates} user profile(s) and ${listingUpdates} listing(s).`,
  );
}

main().catch((error) => {
  console.error(error.message);
  process.exitCode = 1;
});
