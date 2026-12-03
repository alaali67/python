# Test report — 2026-12-01

## Executed here (real results)
**Backend acceptance tests: 19 passed, 0 failed** (pytest, SQLite, FastAPI TestClient)
```
test_01_teacher_cannot_see_other_teacher_private_records PASSED
test_02_user_cannot_access_other_school PASSED
test_02b_cross_school_reference_rejected PASSED
test_02c_database_constraint_blocks_cross_school_rows PASSED
test_03_unauthorized_direct_api_requests_rejected PASSED
test_04_07_08_11_offline_grades_sync_submission_and_approval PASSED
test_09_conflicting_edits_detected_and_logged PASSED
test_10_revoked_permission_blocks_sync PASSED
test_12_returned_submission_can_be_corrected_and_resubmitted PASSED
test_13_14_invalid_marks_rejected_and_missing_not_zero PASSED
test_timetable_conflict_detection PASSED
test_student_import_with_duplicates PASSED
test_activation_flow_and_password_never_exposed PASSED
test_lost_device_revocation PASSED
test_18_backup_can_actually_be_restored PASSED
test_23_demo_accounts_excluded_in_production PASSED
test_library_download_supports_resume PASSED
test_health_and_reports_arabic_csv PASSED
test_offline_exam_creation_then_marks_in_same_batch PASSED
============================= 19 passed in 11.16s ==============================
```
Mapping to section 18: #1 → test_01 · #2 → test_02/02b/02c (API + database constraint) · #3 → test_03 · #4, #7, #8, #11, #15 → test_04_07_08_11 · #9 → test_09 · #10 → test_10 · #12 → test_12 · #13, #14 → test_13_14 · #18 → test_18 (real encrypted backup → data changed → restore → verified) · #23 → test_23 · resumable book download → test_library_download_supports_resume · Arabic CSV export → test_health_and_reports_arabic_csv.

**Desktop dashboard (#20):** automated browser run (headless Chrome/Playwright) logged in as principal_a, superadmin and accountant and opened all 25 pages: no JavaScript errors, no API errors. Screenshots checked for RTL layout.

**Alembic migration:** generated and applied to an empty database (43 tables); PostgreSQL DDL exported.

## NOT executed here (environment limitation — no Flutter/Android SDK access)
| Test | Status | Where it runs |
|---|---|---|
| flutter analyze / flutter test (Dart unit tests in mobile_app/test) | not run | GitHub Actions workflow |
| APK build & install (#24), supported devices (#19) | not run | GitHub Actions + a real phone |
| #5, #6, #21, #22 offline persistence after restart/airplane mode | design implemented (SQLite + durable queue + crash recovery); not device-tested | manual test on phone (steps in INSTALLATION_GUIDE) |
| #16 Arabic printing | print layout implemented (A4 RTL CSS); not printed on paper | browser print preview |
| #17 downloaded books offline | resumable download verified on server side; on-device open not tested | phone |
| PostgreSQL test run | configured in CI (service container) | GitHub Actions |

The Dart code has **not been compiled** in this environment. The first CI run may surface compile errors that must be fixed before the APK exists.
