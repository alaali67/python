"""Authentication and record-level authorization helpers.

All authorization happens here on the server. Hiding a button in the UI is never relied upon.
"""
from dataclasses import dataclass, field
from datetime import date
from typing import Optional, Set, Tuple

from fastapi import Depends, Header, HTTPException, Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from . import models as m
from .db import get_db
from .security import decode_token


def err(status: int, msg: str):
    raise HTTPException(status_code=status, detail=msg)


@dataclass
class Principal:
    user: m.User
    device_id: Optional[str]


def current_principal(request: Request, authorization: str = Header(default=""),
                      db: Session = Depends(get_db)) -> Principal:
    if not authorization.lower().startswith("bearer "):
        err(401, "يلزم تسجيل الدخول")
    try:
        data = decode_token(authorization[7:])
    except Exception:
        err(401, "انتهت الجلسة أو الرمز غير صالح")
    if data.get("typ") != "access":
        err(401, "رمز غير صالح")
    user = db.get(m.User, data.get("sub"))
    if not user or user.token_version != data.get("tv"):
        err(401, "انتهت الجلسة، يرجى تسجيل الدخول مجددًا")
    if user.status != "active":
        err(403, "الحساب موقوف أو غير مفعل")
    dev = data.get("dev")
    if dev:
        d = db.scalar(select(m.Device).where(m.Device.user_id == user.id, m.Device.device_id == dev))
        if d and d.revoked:
            err(401, "تم إلغاء صلاحية هذا الجهاز " + ("[DEVICE_WIPE]" if d.wipe_requested else "[DEVICE_REVOKED]"))
        if d:
            d.last_seen = m.now()
            db.commit()
    request.state.user_id = user.id
    return Principal(user=user, device_id=dev)


def require_super(p: Principal = Depends(current_principal)) -> Principal:
    if not p.user.is_super:
        err(403, "هذه العملية لمدير النظام فقط")
    return p


@dataclass
class SchoolCtx:
    db: Session
    user: m.User
    school: m.School
    role: str
    perms: Set[str] = field(default_factory=set)
    device_id: Optional[str] = None
    _assign: Optional[Set[Tuple[str, str]]] = None

    def has(self, perm: str) -> bool:
        return perm in self.perms

    def need(self, *perms: str):
        if not any(p in self.perms for p in perms):
            err(403, "ليست لديك صلاحية لهذه العملية")

    @property
    def is_teacher(self) -> bool:
        return self.role == "teacher"

    # ---- teacher scope -------------------------------------------------
    @property
    def assignments(self) -> Set[Tuple[str, str]]:
        if self._assign is None:
            rows = self.db.execute(select(m.TeacherAssignment.class_id, m.TeacherAssignment.subject_id).where(
                m.TeacherAssignment.school_id == self.school.id,
                m.TeacherAssignment.teacher_user_id == self.user.id,
                m.TeacherAssignment.active.is_(True))).all()
            self._assign = {(r[0], r[1]) for r in rows}
        return self._assign

    @property
    def class_ids(self) -> Set[str]:
        return {c for c, _ in self.assignments}

    def can_class_subject(self, class_id: str, subject_id: str) -> bool:
        if self.has("attendance.manage") or self.has("marks.view_all") or self.has("exams.manage"):
            return True
        return (class_id, subject_id) in self.assignments

    def visible_student_ids(self) -> Optional[Set[str]]:
        """None = all students of the school; otherwise the set the user may see."""
        if self.has("students.view") or self.has("students.manage"):
            return None
        if not self.class_ids:
            return set()
        rows = self.db.scalars(select(m.StudentEnrollment.student_id).where(
            m.StudentEnrollment.school_id == self.school.id,
            m.StudentEnrollment.class_id.in_(self.class_ids),
            m.StudentEnrollment.status == "active")).all()
        return set(rows)

    def owned(self, model, rid: Optional[str], label: str = "السجل"):
        """Fetch a record and assert it belongs to this school (prevents cross-school references)."""
        if rid is None:
            return None
        obj = self.db.get(model, rid)
        if not obj or getattr(obj, "school_id", None) != self.school.id:
            err(404, f"{label} غير موجود في هذه المدرسة")
        return obj


def role_permissions(db: Session, school_id: str, role: str) -> Set[str]:
    rows = db.scalars(select(m.RolePermission).where(m.RolePermission.role_code == role,
                      (m.RolePermission.school_id.is_(None)) | (m.RolePermission.school_id == school_id))).all()
    perms: dict = {}
    for r in sorted(rows, key=lambda r: r.school_id is not None):  # school override applied last
        perms[r.permission_code] = r.allowed
    return {k for k, v in perms.items() if v}


def school_ctx(school_id: str, p: Principal = Depends(current_principal),
               db: Session = Depends(get_db)) -> SchoolCtx:
    school = db.get(m.School, school_id)
    if not school:
        err(404, "المدرسة غير موجودة")
    mem = db.scalar(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == p.user.id,
                                                         m.UserSchoolMembership.school_id == school_id))
    if not mem or mem.status != "active":
        # Super admins are NOT automatically granted access to student records (privacy by design).
        err(403, "لا تملك صلاحية الوصول إلى بيانات هذه المدرسة")
    if school.status != "active":
        err(403, "المدرسة موقوفة حاليًا")
    perms = role_permissions(db, school_id, mem.role_code)
    if not school.finance_enabled:
        perms -= {"finance.view", "finance.manage"}
    return SchoolCtx(db=db, user=p.user, school=school, role=mem.role_code, perms=perms, device_id=p.device_id)


def audit(db: Session, user_id: Optional[str], action: str, school_id: Optional[str] = None,
          entity: Optional[str] = None, record_id: Optional[str] = None, details: Optional[dict] = None,
          ip: Optional[str] = None):
    db.add(m.AuditLog(user_id=user_id, action=action, school_id=school_id, entity=entity,
                      record_id=record_id, details=details or {}, ip=ip))


def notify(db: Session, user_id: str, title: str, body: str = "", school_id: Optional[str] = None,
           kind: str = "info", ref_id: Optional[str] = None):
    db.add(m.Notification(user_id=user_id, title=title, body=body, school_id=school_id, kind=kind, ref_id=ref_id))


def users_with_perm(db: Session, school_id: str, perm: str):
    mems = db.scalars(select(m.UserSchoolMembership).where(m.UserSchoolMembership.school_id == school_id,
                                                           m.UserSchoolMembership.status == "active")).all()
    return [x.user_id for x in mems if perm in role_permissions(db, school_id, x.role_code)]


def parse_date(v) -> Optional[date]:
    if v in (None, ""):
        return None
    if isinstance(v, date):
        return v
    try:
        return date.fromisoformat(str(v)[:10])
    except ValueError:
        err(422, f"تاريخ غير صالح: {v}")
