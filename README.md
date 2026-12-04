# Local Produce Connect

A Flutter marketplace using Firebase Authentication and Cloud Firestore for
buyer and vendor accounts, product listings, orders, reservations, reviews,
chat, favorites, notifications, and vendor map locations. Product and profile
images use existing HTTPS image URLs; this project does not use Firebase
Storage or another image-hosting integration.

## Run the app

```powershell
flutter pub get
flutter run
```

Enable Email/Password in Firebase Authentication and configure Firestore for
the existing Firebase project. The app uses the existing Firebase
initialization and `firebase_options.dart`. Firebase Auth registrations send an
email verification link; Admin access requires that verified email.

## Admin access and security

The app has a separate Admin sign-in entry. The initial Super Admin is the
single verified Firebase Authentication email
`jamesbasitricaforte@gmail.com`, allowlisted in both
`lib/data/admin_authorization.dart` and `firestore.rules`. Firestore Rules—not
the dashboard UI or a `users` document role—authorize every protected read and
write. Buyers and vendors cannot grant themselves Admin access.

1. In Firebase Console, open **Authentication → Sign-in method** and enable
   **Email/Password**.
2. In **Authentication → Users**, check whether the allowlisted account already
   exists and is enabled. If it does not, create it in the console with a
   strong, unique password. Never put the password in source code, Firestore,
   screenshots, or Git.
3. Use **Administrator sign in** in the app. If the account exists but is not
   email-verified, sign in there to send a verification link, verify the email,
   then sign in again. If Firebase reports the account is disabled, enable it
   in the Firebase Console first. The Admin dashboard does not have a public
   registration flow.
4. Deploy the Firestore rules and indexes:

   ```powershell
   firebase deploy --project new-project-c0fa2 --only firestore
   ```

The initial account does not need a custom claim or a Firestore `role` field
set to Admin. The trusted Firebase ID-token claims `email` and
`email_verified` must match the allowlist. Adding or changing the Super Admin
requires editing the allowlist in both locations and deploying the rules; this
is intentionally not user-editable in the app.

Admin operations use the existing Firestore collections and are authorized by
Firestore Rules. Reports retain their review history; activity entries use
server timestamps. Orders and transaction records are monitoring-only, and
payment processing is not implemented. Account suspension updates the
Firestore account status and Firestore Rules block restricted marketplace
actions; without a trusted server, it cannot disable the Firebase
Authentication account itself.

## Firebase deployment

```cmd
firebase deploy --project new-project-c0fa2 --only firestore
```

The Admin dashboard does not call a Node.js backend. The legacy `functions/`
sources are not configured in `firebase.json` or deployed by this command. Any
Cloud Functions already deployed to Firebase remain active until removed from
the Firebase project separately.

The dashboard uses these additional Firestore collections:

- `marketplace_reports`: buyer/vendor-submitted user and listing reports.
- `marketplace_reports/{reportId}/history`: immutable report review history.
- `admin_notifications`: notifications retained by the existing project.
- `admin_activity_logs`: append-only records of Super Admin actions.

Additional fields are used on existing `users` and `listings` documents for
account status, vendor application review, and product moderation.
Specifically, user profiles may gain
`account_status`, `account_status_reason`, `account_status_updated_at`,
`account_status_updated_by`, `vendor_approval_status`,
`vendor_rejection_reason`, `vendor_reviewed_at`, and `vendor_reviewed_by`.
Listings may gain `moderation_status`, `moderation_reason`, `moderated_at`,
`moderated_by`, and `status_before_moderation`. Orders use their existing status
and transaction fields and remain read-only to Admin clients. The deployed
`firestore.rules` and `firestore.indexes.json` are part of the security and
query implementation; deploy them together.

## Build and verification

```powershell
flutter analyze
flutter test
```

Run the Firestore Rules emulator tests from CMD or PowerShell:

```cmd
firebase emulators:exec --project demo-local-vendor-marketplace --only firestore "npm --prefix functions run test:rules"
```

## Manual checks

1. Confirm a Buyer and a Vendor can sign in as before, and neither can enter
   the Admin dashboard.
2. Sign in with the enabled, email-verified allowlisted account and verify
   Super Admin dashboard access; confirm an unverified or other email is denied.
3. Review a vendor application as approved and rejected; confirm the reason,
   vendor status, vendor notification, and activity log.
4. Suspend and reactivate test Buyer/Vendor accounts; verify the changed
   account can no longer perform protected marketplace actions while
   suspended.
5. Remove and restore a test listing; verify it is hidden from marketplace
   listing feeds while removed and that the reason is recorded.
6. Submit a complaint/report as a Buyer or Vendor; update its status and remark
   as Admin; verify report history, notification, and activity log.
7. Verify Admin can view orders and transaction status but cannot edit their
   financial or payment records.
8. Mark a notification read and confirm the unread count changes.
