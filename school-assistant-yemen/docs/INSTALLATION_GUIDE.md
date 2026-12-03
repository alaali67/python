# Installation guide

## 1. Demo on one computer (fictional data)
Requirements: Python 3.11+.
```bash
cd backend
pip install -r requirements.txt
uvicorn app.main:app --host 0.0.0.0 --port 8000
```
- Desktop administration: http://localhost:8000/admin/
- API docs: http://localhost:8000/api/docs
- Phone on the same Wi-Fi: in the app, «عنوان الخادم» = `http://<computer-IP>:8000`

Or with Docker: `cd deployment && docker compose -f docker-compose.demo.yml up --build`

### Demonstration accounts (development only — password for all: `Demo@2026`)
| Username | Role |
|---|---|
| superadmin | مدير النظام العام |
| principal_a / principal_b | مدير المدرسة (أ) / (ب) |
| math_teacher, science_teacher | معلمو المدرسة (أ) |
| arabic_teacher | معلم المدرسة (ب) |
| exam_officer | مسؤول الاختبارات (أ) |
| accountant | المحاسب (أ) |

Try the full workflow: log in on the phone as `math_teacher` → enable airplane mode → enter grades → «إرسال للإدارة» → disable airplane mode → the principal opens «إرساليات المعلمين» on the computer → approve or return → the teacher sees the new status after the next sync.

## 2. Production
See DEPLOYMENT_GUIDE.md. Demo data is never loaded when `APP_ENV=production`; remove demo rows from a converted database with `python -m app.cli purge-demo`.
