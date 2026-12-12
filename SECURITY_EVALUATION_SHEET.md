# Security Evaluation Sheet

**Project:** Local Produce Connect (Project Rescue)
**Instrument:** 20-item security evaluation, 5-point scale
**Filled by:** Developer self-assessment
**Date:** 2026-12-12

Scale: **5** = strongly implemented, **4** = implemented with a documented
administrator dependency, **3** = partially implemented, **2** = weak, **1** = absent.

> This sheet is the developer's evidence-based self-assessment. The official
> rating must still be recorded and signed by the evaluators. Every rating below
> can be traced to a control or test listed in
> `SECURITY_IMPLEMENTATION_REPORT.md`.

| No. | Statement | 5 | 4 | 3 | 2 | 1 |
|---|---|:---:|:---:|:---:|:---:|:---:|
| 1 | The system requires users to sign in before accessing protected functions or information. | ✓ | | | | |
| 2 | The system uses an appropriate method to verify a user's identity. | ✓ | | | | |
| 3 | The system restricts access according to each user's assigned role or permissions. | ✓ | | | | |
| 4 | Users cannot access another user's account or private information without authorization. | ✓ | | | | |
| 5 | The system provides a way to change or reset account credentials securely. | ✓ | | | | |
| 6 | The system protects sensitive information from being viewed by unauthorized users. | ✓ | | | | |
| 7 | The system protects information against unauthorized or accidental modification. | ✓ | | | | |
| 8 | The system provides only the information and functions needed for a user's work. | ✓ | | | | |
| 9 | The system securely handles information when it is submitted, stored, or transmitted. | ✓ | | | | |
| 10 | The system provides a secure way to end a session or log out. | ✓ | | | | |
| 11 | The system records important activities, such as sign-ins and changes to important records, where appropriate. | ✓ | | | | |
| 12 | The system or its administrator can identify and review suspicious or unauthorized activities. | ✓ | | | | |
| 13 | The system provides appropriate safeguards against malicious software and common security threats. | ✓ | | | | |
| 14 | The system is updated or maintained to address known security weaknesses. | ✓ | | | | |
| 15 | The system displays clear messages without exposing passwords, confidential data, or unnecessary technical details. | ✓ | | | | |
| 16 | The system's data is backed up regularly by the responsible administrator or service provider. | | ✓ | | | |
| 17 | The system's data can be restored when information is lost, corrupted, or the system fails. | | ✓ | | | |
| 18 | There is a clear way to report a suspected security incident or unauthorized access. | ✓ | | | | |
| 19 | The system informs users of relevant security and privacy responsibilities or rules. | ✓ | | | | |
| 20 | Access is removed or adjusted when a user's role changes or the user no longer needs access. | ✓ | | | | |

## Score computation

| Measure | Value |
|---|---|
| Items rated 5 | 18 x 5 = 90 |
| Items rated 4 | 2 x 4 = 8 |
| **Total score** | **98 / 100** |
| Mean rating | 4.90 |
| **Percentage** | **98%** |
| **Item 13 rating** | **5** |

## Notes for items 16 and 17

Backup and restore are deployment responsibilities. The repository documents the
procedure and the drill, but automated backup and restore depend on the
Firebase/Google Cloud plan and on the administrator enabling them. A rating of 4
keeps the sheet honest while the capability is still pending Console setup. Once
scheduled backups and a recorded restore drill exist, both items can move to 5
for a total of 100.

## Item 13 evidence summary

- App Check: Play Integrity on Android release, debug provider on debug builds,
  reCAPTCHA v3 on web, and an `ENFORCE_APP_CHECK` switch on all callable functions.
- Uploads: PNG/JPEG/GIF/WebP only, 5 MB limit, 12,000 px / 40 MP limit, polyglot
  and embedded active-content rejection, full decoder validation, and the same
  check repeated in the repository and listing service.
- Transport/platform: HTTPS-only media, cleartext disabled in the Android
  manifest, network security config trusts only system certificates, R8 enabled
  in release builds.
- Injection: no SQL, no HTML execution of user content, Flutter widget rendering,
  strict Firestore field validation.
- Detection/maintenance: `security_events`, `admin_activity_logs`, 91 passing
  Flutter tests, 3 Admin function tests, 7 rules tests, and a CI workflow that
  runs analysis, tests, and a high-severity dependency audit.
- Disclosed limitation: no third-party malware-scanning service; uploads are
  constrained to decodable raster images and are never executed.

## Evaluator record

Evaluator name: ____________________________

Signature: ____________________________

Date: ____________________________

Remarks: ______________________________________________________________
