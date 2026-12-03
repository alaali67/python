# Implementation status

## Complete and tested (backend + desktop)
- Multi-school tenancy, roles, per-school permission matrix, teacher record-level scope, DB-level cross-school protection
- Accounts: one-time activation codes, login, refresh, password change/reset, suspension, device registry, lost-device revoke/wipe, rate limiting, audit log
- Students (register, guardians, history-preserving transfer/promote/graduate/archive, search, Excel/CSV import with duplicate detection), teachers, years/terms/classes/subjects, assignments
- Attendance (6 statuses, daily→annual summaries), teacher attendance
- Exams, marks (validation, missing ≠ 0, correction history, lock on approval, audited reopen), configurable grading, results (incomplete detection, approval requires official template)
- Lesson plans (6 kinds), submissions workflow (submitted → under review → returned/resubmitted → approved → archived), notifications
- Timetable with conflict detection, announcements with read receipts, private messages, library with verification flag and resumable downloads, accounting, reports (JSON/CSV, A4 print), encrypted backup/restore, sync push/pull with idempotency, conflicts, revocation
- Desktop dashboard for all of the above (Arabic/English, light/dark/auto, font size)

## Written but not yet compiled/tested on a device
- Flutter Android app: login + activation, language & theme choice, splash, role dashboards, my students/classes/subjects, attendance (mark-all-present), exams & marks, lesson plans (all 6 kinds, duplicate, submit/resubmit), timetable, library (download/open offline), announcements & messages, submissions tracking, sync center, notifications, settings (PIN lock, password, font size), approvals & reports for administrators

## Not implemented yet / remaining
| Item | Note |
|---|---|
| Encrypted local SQLite on the phone | tokens/PIN are encrypted; DB file is sandboxed but not encrypted — switch to sqflite_sqlcipher |
| Background sync via WorkManager | sync runs on open/resume/timer/save |
| Biometric unlock | PIN lock implemented |
| Native PDF generation in the phone | printing/PDF from the desktop dashboard (browser «Save as PDF») |
| Certificates template | report cards via results print; official certificate design needs owner template |
| Bundled Cairo/Tajawal font | app uses the phone's Arabic system font |
| Hijri date rendering | setting is stored; dates still shown in Gregorian |
| «البعد الرابع» integration | needs product identification (see ARCHITECTURE.md) |
| Mobile-side student management for admins | done in desktop dashboard |
| Dependency lockfile `pubspec.lock` | produced by the first `flutter pub get` (CI) — commit it afterwards |

## Owner decisions needed
Pilot district (Tarim vs Amd) and school · official grading template · server hosting & domain · release signing key · curriculum file permissions · «البعد الرابع» details.
