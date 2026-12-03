# Backend deployment

Minimum: a small Linux VPS (1 vCPU / 2 GB RAM is enough for ~150 users), a domain name pointing to it, Docker.
```bash
cd deployment
cp .env.example .env      # set DOMAIN, passwords, SECRET_KEY, BACKUP_KEY (commands are in the file)
docker compose up -d --build
docker compose exec api python -m app.cli create-superadmin admin "اسم مدير النظام"   # prints one-time activation code
```
Open `https://<DOMAIN>/admin/` → «تفعيل حساب» with the code. Then: المدارس → مدرسة جديدة → حساب مدير → give the code to the principal; the principal creates teachers (each gets a one-time code for the Android app).

Migrations run automatically at container start (`alembic upgrade head`).

## Backups
- Cron: `0 2 * * * /path/deployment/backup.sh` (encrypted pg_dump, 30-day retention).
- Restore: `deployment/restore.sh backups/<file>` (restores into a new DB then swaps). Test a restore on a staging server every month.
- Also available from the dashboard (super admin → النسخ الاحتياطي), encrypted with `BACKUP_KEY`. Store `BACKUP_KEY` outside the server.

## Connecting the app
The APK does not connect schools by itself: the server above must be reachable. Set `API_URL` when building, or type the address on the login screen.

## Before going live (checklist)
- [ ] `APP_ENV=production`, `DEMO_MODE=false`, strong secrets, HTTPS works
- [ ] Owner-approved grading template entered and flagged as official
- [ ] Pilot school confirmed (`pilot_confirmed`)
- [ ] Backup + restore tested on staging
- [ ] Release-signed APK
