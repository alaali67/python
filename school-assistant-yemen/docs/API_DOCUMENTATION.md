# API documentation

Interactive docs: `https://<server>/api/docs` · machine-readable: `docs/openapi.json`.
Auth: `POST /api/auth/login` → `access_token` (12 h) + `refresh_token` (30 d); send `Authorization: Bearer <access>`.

## Sync protocol
`POST /api/sync/push`
```json
{"device_id":"…","operations":[{"op_id":"uuid","entity":"attendance|mark|exam|lesson_plan|submission|message",
 "school_id":"…","record_id":"uuid","base_version":3,"data":{…},"created_at":"…"}]}
```
Each result: `accepted` (with server record & version) · `conflict` (logged for admin review, server value kept) · `rejected` (permission/validation; never retried automatically) · `error` (transient, retried with backoff) · repeated op_id → original result with `duplicate:true`.

`GET /api/sync/pull?school_id=…&since=<server_time>` → only authorized data changed since the cursor, plus full id lists (`visible_student_ids`, `visible_exam_ids`) so devices delete data they may no longer keep.

## Endpoints
```
POST   /api/auth/login
POST   /api/auth/activate
POST   /api/auth/refresh
GET    /api/auth/me
POST   /api/auth/change-password
GET    /api/platform/schools
POST   /api/platform/schools
PATCH  /api/platform/schools/{school_id}
POST   /api/platform/schools/{school_id}/principal
GET    /api/platform/users
POST   /api/platform/users/{user_id}/status
GET    /api/platform/health
GET    /api/platform/audit
GET    /api/platform/backup
POST   /api/platform/restore
GET    /api/schools/{school_id}
PATCH  /api/schools/{school_id}
PUT    /api/schools/{school_id}/settings/{key}
POST   /api/schools/{school_id}/logo
GET    /api/schools/{school_id}/logo
GET    /api/schools/{school_id}/dashboard
GET    /api/schools/{school_id}/users
POST   /api/schools/{school_id}/users
POST   /api/schools/{school_id}/users/{user_id}/reset
PATCH  /api/schools/{school_id}/users/{user_id}
GET    /api/schools/{school_id}/permissions
PUT    /api/schools/{school_id}/permissions
GET    /api/schools/{school_id}/structure
POST   /api/schools/{school_id}/years
POST   /api/schools/{school_id}/terms
POST   /api/schools/{school_id}/classes
POST   /api/schools/{school_id}/subjects
POST   /api/schools/{school_id}/grading-configs
GET    /api/schools/{school_id}/assignments
POST   /api/schools/{school_id}/assignments
DELETE /api/schools/{school_id}/assignments/{assignment_id}
GET    /api/schools/{school_id}/students
POST   /api/schools/{school_id}/students
GET    /api/schools/{school_id}/students/{student_id}
PATCH  /api/schools/{school_id}/students/{student_id}
POST   /api/schools/{school_id}/students/{student_id}/move
POST   /api/schools/{school_id}/students/import
PATCH  /api/schools/{school_id}/teachers/{user_id}
GET    /api/schools/{school_id}/devices
POST   /api/schools/{school_id}/devices/{device_pk}/revoke
GET    /api/schools/{school_id}/conflicts
POST   /api/schools/{school_id}/conflicts/{conflict_id}/resolve
GET    /api/schools/{school_id}/audit
POST   /api/schools/{school_id}/attendance
GET    /api/schools/{school_id}/attendance
GET    /api/schools/{school_id}/attendance/summary
POST   /api/schools/{school_id}/teacher-attendance
GET    /api/schools/{school_id}/teacher-attendance
POST   /api/schools/{school_id}/exams
GET    /api/schools/{school_id}/exams
GET    /api/schools/{school_id}/exams/{exam_id}/marks
POST   /api/schools/{school_id}/exams/{exam_id}/marks
POST   /api/schools/{school_id}/exams/{exam_id}/reopen
GET    /api/schools/{school_id}/marks/{mark_id}/history
POST   /api/schools/{school_id}/results/compute
GET    /api/schools/{school_id}/results
POST   /api/schools/{school_id}/results/approve
GET    /api/schools/{school_id}/plans
POST   /api/schools/{school_id}/plans
POST   /api/schools/{school_id}/timetable
GET    /api/schools/{school_id}/timetable
DELETE /api/schools/{school_id}/timetable/{entry_id}
POST   /api/schools/{school_id}/submissions
GET    /api/schools/{school_id}/submissions
GET    /api/schools/{school_id}/submissions/{submission_id}
POST   /api/schools/{school_id}/submissions/{submission_id}/review
GET    /api/schools/{school_id}/announcements
POST   /api/schools/{school_id}/announcements
POST   /api/schools/{school_id}/announcements/{ann_id}/read
GET    /api/schools/{school_id}/messages
POST   /api/schools/{school_id}/messages
POST   /api/schools/{school_id}/messages/{msg_id}/read
GET    /api/schools/{school_id}/notifications
POST   /api/schools/{school_id}/notifications/read-all
GET    /api/schools/{school_id}/library
POST   /api/schools/{school_id}/library
POST   /api/schools/{school_id}/library/{item_id}/verify
GET    /api/schools/{school_id}/library/files/{file_id}
POST   /api/schools/{school_id}/finance/{kind}
GET    /api/schools/{school_id}/finance
GET    /api/schools/{school_id}/reports/{report}
POST   /api/sync/push
GET    /api/sync/pull
GET    /api/health
GET    /
```
