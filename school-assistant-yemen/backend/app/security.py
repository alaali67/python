import hashlib
import secrets
import time
from collections import defaultdict, deque
from datetime import datetime, timedelta, timezone
from typing import Optional

import jwt
from passlib.context import CryptContext

from .config import settings

pwd = CryptContext(schemes=["bcrypt"], deprecated="auto")

ROLES = {
    "principal": ("مدير المدرسة", "School Principal"),
    "deputy": ("وكيل المدرسة", "Deputy Principal"),
    "student_affairs": ("مسؤول شؤون الطلاب", "Student Affairs Officer"),
    "teacher": ("المعلم", "Teacher"),
    "exam_officer": ("مسؤول الاختبارات", "Examination Officer"),
    "accountant": ("المحاسب", "Accountant"),
}

PERMISSIONS = {
    "school.manage": "إدارة بيانات المدرسة والإعدادات",
    "users.manage": "إدارة حسابات المدرسة",
    "structure.manage": "إدارة الأعوام والصفوف والمواد والتكليفات",
    "students.view": "عرض جميع طلاب المدرسة",
    "students.manage": "تسجيل وتعديل ونقل وترفيع الطلاب",
    "teachers.manage": "إدارة بيانات المعلمين",
    "attendance.view_all": "عرض حضور المدرسة",
    "attendance.manage": "تعديل حضور أي صف",
    "attendance.record": "رصد حضور الصفوف المسندة",
    "teacher_attendance.manage": "رصد حضور المعلمين",
    "exams.manage": "إنشاء الاختبارات",
    "marks.enter": "رصد درجات المواد المسندة",
    "marks.view_all": "عرض جميع الدرجات",
    "marks.review": "مراجعة واعتماد الدرجات",
    "results.manage": "احتساب النتائج",
    "results.approve": "اعتماد ونشر النتائج",
    "plans.own": "إعداد الخطط والتحضير",
    "plans.review": "مراجعة خطط المعلمين",
    "submissions.review": "مراجعة إرساليات المعلمين",
    "announcements.send": "إرسال التعاميم",
    "messages.send": "إرسال الرسائل",
    "timetable.manage": "إدارة الجداول",
    "library.manage": "إدارة المكتبة",
    "finance.view": "عرض السجلات المالية",
    "finance.manage": "إدارة السجلات المالية",
    "reports.view": "عرض التقارير",
    "audit.view": "عرض سجل التدقيق",
    "conflicts.resolve": "حل تعارضات المزامنة",
}

_ALL_ADMIN = [p for p in PERMISSIONS if p not in ("attendance.record", "marks.enter", "plans.own")]
DEFAULT_ROLE_PERMISSIONS = {
    "principal": _ALL_ADMIN + ["messages.send"],
    "deputy": ["students.view", "attendance.view_all", "attendance.manage", "teacher_attendance.manage",
               "reports.view", "announcements.send", "messages.send", "timetable.manage", "plans.review",
               "submissions.review"],
    "student_affairs": ["students.view", "students.manage", "reports.view", "messages.send"],
    "teacher": ["attendance.record", "marks.enter", "plans.own", "messages.send"],
    "exam_officer": ["students.view", "exams.manage", "marks.view_all", "marks.review", "results.manage",
                     "reports.view", "messages.send"],
    "accountant": ["finance.view", "finance.manage", "messages.send"],
}


def hash_password(p: str) -> str:
    return pwd.hash(p)


def verify_password(p: str, h: Optional[str]) -> bool:
    if not h:
        return False
    try:
        return pwd.verify(p, h)
    except Exception:
        return False


def password_problems(p: str) -> Optional[str]:
    if len(p) < 8:
        return "كلمة المرور يجب ألا تقل عن 8 أحرف"
    if p.isdigit() or p.isalpha():
        return "كلمة المرور يجب أن تحتوي على أحرف وأرقام"
    return None


def new_activation_code() -> str:
    # 8 chars, unambiguous alphabet, easy to read aloud / type on a phone
    alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
    return "".join(secrets.choice(alphabet) for _ in range(8))


def hash_code(code: str) -> str:
    return hashlib.sha256(("act:" + code.strip().upper()).encode()).hexdigest()


def _utcnow():
    return datetime.now(timezone.utc)


def make_token(user_id: str, token_version: int, kind: str, device_id: Optional[str]) -> str:
    exp = _utcnow() + (timedelta(minutes=settings.access_token_minutes) if kind == "access"
                       else timedelta(days=settings.refresh_token_days))
    payload = {"sub": user_id, "tv": token_version, "typ": kind, "dev": device_id,
               "exp": exp, "iat": _utcnow(), "jti": secrets.token_hex(8)}
    return jwt.encode(payload, settings.secret_key, algorithm="HS256")


def decode_token(token: str) -> dict:
    return jwt.decode(token, settings.secret_key, algorithms=["HS256"])


class RateLimiter:
    def __init__(self, limit: int, window: int = 300):
        self.limit, self.window = limit, window
        self.hits: dict = defaultdict(deque)

    def check(self, key: str) -> bool:
        q, t = self.hits[key], time.time()
        while q and q[0] < t - self.window:
            q.popleft()
        if len(q) >= self.limit:
            return False
        q.append(t)
        return True

    def reset(self):
        self.hits.clear()


login_limiter = RateLimiter(settings.login_rate_limit)
