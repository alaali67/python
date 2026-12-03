# Offline-first synchronization

**On the device** every save is written to SQLite inside a transaction together with a queue entry in `pending_ops` (op_id, record_id, entity, school_id, user_id, device_id, created_at, base_version, data, status, retry_count, last_error, next_attempt_at). The UI shows «محفوظ على الجهاز / بانتظار المزامنة». Closing the app, rebooting, airplane mode or a crash cannot lose it; items left in `sending` are re-queued on start (the server deduplicates by op_id).

Edits to the same record before sending are coalesced into one operation (keeps the original base version).

**Sync cycle** (app start, resume, every 2 min while open, 3 s after a local save, manual button):
1. `/api/health` must answer (real server availability, not just Wi-Fi).
2. Refresh token if needed.
3. Push in batches of 100, idempotent.
4. Pull incremental changes per school (`since` cursor − 5 s overlap); local records with unsent changes are never overwritten by the pull.
5. Prune data the user is no longer authorized to keep (revoked assignment).
6. Show result in the sync center.

**Conflicts:** optimistic concurrency with `version`. A stale edit → `conflict`: server keeps its value, ConflictLog row for the administration (accept server / apply device version), the teacher sees «يحتاج إلى مراجعة» and the local data is preserved. Approved marks/plans/results are locked and changes are rejected.

**Revoked permissions while offline:** the server re-checks every operation; unauthorized ones are `rejected` and stay on the device (visible in the sync center) until the user reviews/removes them.

**Android limits:** sync runs while the app is open/resumed. True background sync (WorkManager) is not enabled in this version; Android battery optimizations and force-stop may stop background work anyway.
