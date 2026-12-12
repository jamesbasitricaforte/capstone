# Security Policy

## Supported versions

Security fixes are applied to the current `main` branch and the latest
released build of the marketplace app.

## Reporting a vulnerability

Please do **not** open a public issue for a security problem.

1. Use **Report a security problem** in the app (Profile → Security and
   privacy). Reports are stored in the restricted `marketplace_reports`
   collection and reviewed by the administrator.
2. Or email the project administrator directly.

Include, when possible:

- The screen or feature affected.
- Steps to reproduce.
- The account role used (Buyer, Vendor, or Admin).
- Any error message, screenshot, or request/response detail that does **not**
  contain a password, token, or other secret.

## Response targets

| Severity | Acknowledgement | Target fix |
|---|---|---|
| Critical (account takeover, data exposure) | 1 business day | 3 business days |
| High (privilege escalation, bypass) | 3 business days | 10 business days |
| Medium / Low | 10 business days | Next release |

## Scope

In scope: authentication, authorization, account and role management, listing
and order data, messaging and call metadata, image uploads, audit logs, and
Firestore security rules.

Out of scope: denial-of-service against third-party services, social
engineering, and issues that require a rooted device or a compromised
administrator account.

## Security controls in this project

- Firebase Authentication with email verification and reauthentication before
  sensitive credential changes.
- Role-based access control (Buyer, Vendor, Admin) enforced in Firestore rules
  and in Admin-only callable functions.
- Ownership checks for profiles, listings, orders, conversations, and reports.
- Firebase App Check providers (Play Integrity on Android, reCAPTCHA v3 on web)
  with enforcement planned to be enabled one service at a time from the
  Firebase Console.
- Upload hardening: signature allow-list, size and dimension limits, and
  rejection of polyglot files that embed active content.
- HTTPS-only external media and cleartext traffic disabled on Android.
- Audit records in `security_events` and `admin_activity_logs`.
- Password reset, account suspension, and refresh-token revocation.
- Automated checks: `flutter analyze`, `flutter test`, dependency audit, and
  Firebase rules tests.

## Dependency and update policy

- Run `flutter pub outdated` and `npm audit` before each release.
- Upgrade direct dependencies to current resolved versions at least once per
  release cycle.
- Treat high and critical advisories as release blockers.
- Rerun the Firestore rules tests after any rule or role change.

## Backup and recovery

Backups and restores are administrator responsibilities because they depend on
the Firebase/Google Cloud plan. The documented procedure is in
`SECURITY_IMPLEMENTATION_REPORT.md` (Backup and recovery procedure). Restores
must be tested in a separate environment and recorded with operator,
timestamp, scope, and result.

## Incident response

1. Confirm and classify the report.
2. Contain: suspend the account, revoke refresh tokens, or remove the listing.
3. Preserve evidence in `security_events`, `admin_activity_logs`, and report
   history; do not edit or delete those records.
4. Fix and deploy the smallest safe change.
5. Verify with tests and a rules test run.
6. Record the timeline, root cause, and preventive action.
