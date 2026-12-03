# مساعد الإدارة المدرسية والمعلم المتميز
**School Administration Assistant & Distinguished Teacher** — صاحب المشروع: يوسف أحمد صغير محمد الحوري (حضرموت، اليمن)

نظام متعدد المدارس يعمل دون إنترنت: تطبيق Android أصلي (Flutter، ليس WebView) + خادم مركزي (FastAPI + PostgreSQL) + لوحة إدارة للكمبيوتر.

| المجلد | المحتوى |
|---|---|
| `mobile_app/` | تطبيق Flutter (عربي/إنجليزي، فاتح/داكن/تلقائي، تخزين SQLite محلي وطابور مزامنة) |
| `backend/` | الخادم: المصادقة، الصلاحيات، عزل المدارس، المزامنة، الإرساليات، التقارير، النسخ الاحتياطي |
| `admin_dashboard/` | واجهة الإدارة للكمبيوتر (تُخدم من الخادم على `/admin/`) |
| `database/` | مخطط PostgreSQL المولد من الترحيلات |
| `deployment/` | Docker Compose مع HTTPS، النسخ والاستعادة |
| `.github/workflows/` | بناء الـ APK واختبار الخادم تلقائيًا |
| `docs/` | التوثيق الكامل |

ابدأ من: `docs/INSTALLATION_GUIDE.md` ثم `docs/APK_BUILD_GUIDE.md`. حالة التنفيذ الصريحة في `docs/IMPLEMENTATION_STATUS.md`.

**تجربة سريعة (بيانات وهمية):**
```bash
cd backend && pip install -r requirements.txt && uvicorn app.main:app --port 8000
# افتح http://localhost:8000/admin/  — المستخدم principal_a  كلمة المرور Demo@2026
```
