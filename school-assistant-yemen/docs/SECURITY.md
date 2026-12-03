# Security & student privacy

Implemented:
- bcrypt password hashing; passwords never returned or shown to administrators (reset = new one-time activation code, 72 h, single use, stored as SHA-256).
- JWT access/refresh tokens with `token_version` (instant revocation on password reset, suspension, role change).
- Server-side RBAC + per-school permission matrix + teacher assignment scope + school isolation; composite foreign keys block cross-school rows in the DB.
- Super admin has no automatic access to student records; platform audit shows metadata only.
- Rate limiting on login/activation (10 attempts / 5 min / IP+user). Pydantic validation; SQLAlchemy parameterized queries (no SQL injection).
- Upload whitelist (PDF/EPUB/images), size limit, sha256, files served only to authorized schools.
- Audit log for logins, account changes, submissions, reviews, marks, results, conflicts, backups.
- Encrypted backups (Fernet / AES-256 `openssl` scripts); restore tested automatically.
- Production refuses to start without `SECRET_KEY`, never loads demo data, refuses to run if demo accounts exist.
- Mobile: tokens & PIN hash in Android Keystore-backed encrypted storage; `allowBackup=false`; optional PIN lock after 5 min in background; signing out wipes local data; another user signing in on the same phone triggers a wipe.
- Security headers, HSTS in production, HTTPS via Caddy (automatic certificates).

## Lost or stolen device procedure
1. Administration → الأجهزة → «جهاز مفقود: إلغاء ومسح». Server tokens for that device stop working immediately.
2. **Limitation:** an offline phone cannot receive the wipe until it reconnects. On its next connection the app receives `[DEVICE_WIPE]` and deletes all local data. Offline use also expires automatically after `OFFLINE_GRACE_DAYS` (default 21) without online re-authentication.
3. Reset the user's credentials (new activation code).

## Known gaps (see IMPLEMENTATION_STATUS)
- The local SQLite file is in Android's app-private sandbox but is **not encrypted at rest** yet (recommended: switch to `sqflite_sqlcipher` with a Keystore key).
- `usesCleartextTraffic` is enabled so demos can use `http://` on a LAN; production must use `https://` (the app warns on http).
- Rate limiting is in-memory (per process); use the reverse proxy for distributed limits.
