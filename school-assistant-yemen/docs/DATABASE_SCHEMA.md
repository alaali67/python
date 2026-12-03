# Database schema

43 tables, created by Alembic migration `backend/migrations/versions/0001_initial_schema.py` (PostgreSQL DDL: `database/schema_postgresql.sql`).

| Group | Tables |
|---|---|
| Platform & security | schools, school_settings, users, roles, permissions, role_permissions (default + per-school override), user_school_memberships, devices, audit_log |
| Structure | academic_years, academic_terms, stages, grades (levels 1–12), classes, subjects, teachers, teacher_assignments |
| Students | students, guardians, student_guardians, student_enrollments (history-preserving: rows are closed, never deleted) |
| Attendance | attendance (unique student+day+subject), teacher_attendance |
| Assessment | grading_configurations, exams (exam_type covers monthly/participation/homework/semester/final → MonthlyAssessments), student_marks (NULL mark ≠ 0, `locked` after approval), mark_history (correction history), final_results |
| Planning | lesson_plans (plan_type: annual/semester/monthly/weekly/daily/lesson — merges AnnualPlans/SemesterPlans), timetables (unique class+slot and teacher+slot) |
| Workflow & comms | submissions, submission_reviews, announcements, announcement_reads (read receipts), messages, notifications |
| Library | library_items (metadata, verification status), library_files (sha256, size) |
| Finance | revenues, expenses |
| Sync | processed_operations (= server-side PendingOperations / idempotency), sync_log, conflict_log |

Conventions: `created_at`, `updated_at` (indexed, drives incremental sync), `version` (optimistic concurrency) on syncable tables; unique `(id, school_id)` on parent tables and composite FKs on children.
