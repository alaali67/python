# Project requirements (extracted from the 10-page specification + master prompt)

## Confirmed requirements (from the owner's documents)
- Multi-school platform, ~10 schools × ~15 users initially, no hard-coded limits; Arabic RTL first.
- Independent Android app (not a shrunk web page) + desktop administration interface + central DB + sync.
- Strict privacy: a teacher sees only own school/classes/subjects/students/plans/submissions; other teachers cannot see them; enforced on the server and database, not by hiding buttons.
- Roles: super admin, principal, deputy, student affairs, teacher, exam officer, accountant; class/subject level permissions.
- Modules: school admin, students, teachers, classes & subjects, attendance (6 statuses), exams, grades, final results, teacher planning (annual→lesson), timetables, correspondence, curriculum library (grades 1–12, old Yemeni curriculum, on-demand download), accounting (optional), reports/printing (PDF/Excel), backup & audit.
- Offline-first with durable queue, conflict review (no silent overwrite of sensitive academic data), Arabic sync statuses.
- Teacher → administration submission workflow with review/approve/return; sync ≠ approval.
- Do not use a shared Microsoft Access file over the internet.

## Items requiring owner confirmation (kept configurable)
| Item | Status in the system |
|---|---|
| Pilot district: Amd (PDF) vs Tarim (latest instruction) | `district` is a field per school; demo school A = Tarim, B = Amd; `pilot_confirmed=false` until approved |
| Pilot school (الزبير بن العوام بجاحز) | Not pre-created; add via super admin when confirmed |
| Official Yemeni grading rules | Not invented. Grading template is configurable; results can only be *approved* with a template flagged “officially approved” |
| «البعد الرابع» desktop environment | Not assumed — see ARCHITECTURE.md §Integration; standalone desktop dashboard delivered |
| Curriculum books / كتب اليمن | No books included; upload only authorized files; items start “unverified” |
| Windows 7 / unsupported Windows 10 | Dashboard runs in any modern browser; obsolete systems are not given weakened security |

## Proposed improvements implemented
Excel/CSV student import with duplicate detection, school logo & report headers/signatures, Hijri/Gregorian display setting, adjustable font size, dark mode, lesson-plan duplication, incomplete grade-sheet detection, storage usage display for books, encrypted backups.
