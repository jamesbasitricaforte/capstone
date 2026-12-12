# Local Produce Connect

A Flutter marketplace using Firebase Authentication and Cloud Firestore for
buyer and vendor accounts, product listings, orders, reservations, reviews,
product comments, chat, favorites, notifications, and vendor map locations.
Product and profile images use existing HTTPS image URLs; this project does not
use Firebase Storage or another image-hosting integration.

## Run the app

```powershell
flutter pub get
flutter run
```

Enable Email/Password in Firebase Authentication and configure Firestore for
the `new-project-c0fa2` Firebase project. Android and Web are configured with
their registered Firebase app IDs in `google-services.json` and
`lib/firebase_options.dart`. Firebase Auth registrations send an email
verification link; Admin access requires that verified email.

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
server timestamps. Orders and transaction records are monitoring-only. The app
records the selected payment method (cash on pickup or a manual GCash
reference) on each order, but it does not connect to a live payment provider or
move money. Account suspension updates the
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

## Firebase project and data migration

The configured Firebase project is `new-project-c0fa2`. No Firebase data
migration or remote deployment is performed by local app configuration changes.

## Added security controls

- Android Firebase requests use Firebase App Check with Play Integrity in
  release builds and the debug provider in debug builds. Register the debug
  token only in Firebase Console for development; never ship a debug token.
- Android release builds disable cleartext network traffic, and Android OS
  app-data backups are disabled.
- Android release builds require a private signing key from
  `android/key.properties`; that file is excluded from Git. Do not distribute
  release builds signed with the debug key.
- Signed-in users can change a password only after re-authenticating with the
  current password. The operation is performed through Firebase Authentication.
- The Profile page includes Security and Privacy guidance and a security
  incident report form. Reports are stored in `marketplace_reports` with
  `target_type: "security"` and are visible only to the reporter and Admin.
- Successful sign-in, account creation, sign-out, and password-change events
  are written to `security_events`. The collection is append-only and is
  readable only by the Admin allowlist.
- Authentication state changes and app resume checks restore or revoke the
  local session when Firebase signs an account out or the profile becomes
  suspended.

## Manual Firebase configuration and recovery

- Register the Android app in Firebase App Check, configure Play Integrity,
  add the release signing certificate SHA-256 fingerprint, and register the
  development debug token separately. After confirming valid tokens in
  monitoring, enable enforcement for Firestore and other used Firebase
  services. Enforcement is a Firebase Console setting; app code alone does not
  turn it on. The web app needs its own valid Firebase web-app registration and
  App Check provider before enforcement can safely cover web clients.
- Create `android/key.properties` locally with `storeFile`, `storePassword`,
  `keyAlias`, and `keyPassword` for the private release keystore. Keep both
  the keystore and properties file out of Git and restrict access to them.
- Enable scheduled Firestore backups in Firebase Console/Google Cloud only if
  the required billing plan and retention policy are acceptable. A realistic
  baseline is a daily export retained for at least 30 days, followed by periodic
  restore tests in a separate project or emulator.
- Restrict backup credentials and exported files to project administrators.
  Verify exports by restoring a copy and comparing document counts, user
  ownership fields, listing IDs, order IDs, and report IDs.
- The Node.js sources in `functions/` are not configured in `firebase.json`.
  Deploy or remove them only after deciding whether custom-claim-based Admin
  authorization will replace or supplement the current verified-email allowlist.

## Build and verification

```powershell
flutter analyze
flutter test
```

Run the Firestore Rules emulator tests from CMD or PowerShell:

```cmd
firebase emulators:exec --project demo-local-vendor-marketplace --only firestore "npm --prefix functions run test:rules"
```

### Voice calls

Voice calls use `flutter_webrtc` with WebRTC signaling carried over Firestore:
the caller stores an SDP `offer` on `calls/{callId}`, the receiver stores the
`answer`, and both sides exchange ICE candidates through the
`callerCandidates` and `receiverCandidates` sub-collections. Calls connect
directly peer-to-peer when the network allows it. For mobile data or strict
carrier NAT, configure a TURN relay at build time:

```powershell
flutter run ^
  --dart-define=VOICE_TURN_URL=turn:turn.example.com:3478 ^
  --dart-define=VOICE_TURN_USERNAME=user ^
  --dart-define=VOICE_TURN_CREDENTIAL=secret
```

`VOICE_TURN_USERNAME` and `VOICE_TURN_CREDENTIAL` are optional. Without
`VOICE_TURN_URL`, only the built-in STUN servers are used. Both participants
must be signed in and allow microphone access; on Android the app also declares
the Bluetooth permissions needed to route call audio to a headset.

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
