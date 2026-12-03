"""Super-administrator endpoints: schools, principal accounts, health, audit, backup/restore."""
import base64
import json
from datetime import date, datetime, timedelta
from typing import Optional

from fastapi import APIRouter, Depends, File, Request, UploadFile
from fastapi.responses import Response
from pydantic import BaseModel
from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session

from .. import models as m
from ..config import settings
from ..db import Base, get_db
from ..deps import Principal, audit, err, require_super
from ..security import hash_code, new_activation_code
from ..services import to_dict

router = APIRouter(prefix="/api/platform", tags=["platform"])


class SchoolIn(BaseModel):
    code: str
    name: str
    name_en: Optional[str] = None
    governorate: Optional[str] = "حضرموت"
    district: Optional[str] = None
    address: Optional[str] = None
    phone: Optional[str] = None
    finance_enabled: bool = True
    pilot_confirmed: bool = False


class SchoolPatch(BaseModel):
    name: Optional[str] = None
    name_en: Optional[str] = None
    governorate: Optional[str] = None
    district: Optional[str] = None
    address: Optional[str] = None
    phone: Optional[str] = None
    status: Optional[str] = None
    finance_enabled: Optional[bool] = None
    pilot_confirmed: Optional[bool] = None


class PrincipalIn(BaseModel):
    username: str
    full_name: str
    email: Optional[str] = None
    phone: Optional[str] = None


def create_pending_user(db: Session, username: str, full_name: str, email=None, phone=None):
    username = username.strip()
    if not username or db.scalar(select(m.User).where(m.User.username == username)):
        err(409, "اسم المستخدم مستخدم مسبقًا")
    code = new_activation_code()
    u = m.User(username=username, full_name=full_name.strip(), email=email, phone=phone, status="pending",
               activation_code_hash=hash_code(code),
               activation_expires=m.now() + timedelta(hours=settings.activation_code_hours))
    db.add(u)
    db.flush()
    return u, code


def seed_school_defaults(db: Session, school: m.School):
    """Configurable defaults: grades 1-12, three stages, current year, two terms, an UNAPPROVED grading template."""
    stages = [("المرحلة الأساسية الدنيا", 1, range(1, 7)), ("المرحلة الأساسية العليا", 2, range(7, 10)),
              ("المرحلة الثانوية", 3, range(10, 13))]
    names = ["الأول", "الثاني", "الثالث", "الرابع", "الخامس", "السادس", "السابع", "الثامن", "التاسع",
             "العاشر", "الحادي عشر", "الثاني عشر"]
    for sname, order, levels in stages:
        st = m.Stage(school_id=school.id, name=sname, order=order)
        db.add(st)
        db.flush()
        for lv in levels:
            db.add(m.GradeLevel(school_id=school.id, stage_id=st.id, name=f"الصف {names[lv-1]}", level=lv))
    y = date.today().year
    year = m.AcademicYear(school_id=school.id, name=f"{y}-{y+1}", is_current=True)
    db.add(year)
    db.flush()
    db.add(m.AcademicTerm(school_id=school.id, year_id=year.id, name="الفصل الدراسي الأول", order=1))
    db.add(m.AcademicTerm(school_id=school.id, year_id=year.id, name="الفصل الدراسي الثاني", order=2))
    db.add(m.GradingConfiguration(school_id=school.id, name="قالب مبدئي (غير معتمد رسميًا)",
                                  weights={"monthly": 20, "participation": 10, "homework": 10,
                                           "semester": 20, "final": 40},
                                  pass_percent=50, officially_approved=False))
    db.flush()


@router.get("/schools")
def list_schools(p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    out = []
    for s in db.scalars(select(m.School).order_by(m.School.created_at)).all():
        d = to_dict(s)
        d["users"] = db.scalar(select(func.count()).select_from(m.UserSchoolMembership)
                               .where(m.UserSchoolMembership.school_id == s.id))
        d["students"] = db.scalar(select(func.count()).select_from(m.Student).where(m.Student.school_id == s.id))
        out.append(d)
    return out


@router.post("/schools")
def create_school(body: SchoolIn, request: Request, p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    if db.scalar(select(m.School).where(m.School.code == body.code.strip())):
        err(409, "رمز المدرسة مستخدم مسبقًا")
    s = m.School(**body.model_dump())
    s.code = s.code.strip()
    db.add(s)
    db.flush()
    seed_school_defaults(db, s)
    audit(db, p.user.id, "school.create", s.id, "school", s.id, {"name": s.name}, request.client.host if request.client else None)
    db.commit()
    return to_dict(s)


@router.patch("/schools/{school_id}")
def update_school(school_id: str, body: SchoolPatch, p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    s = db.get(m.School, school_id) or err(404, "المدرسة غير موجودة")
    changes = body.model_dump(exclude_none=True)
    if "status" in changes and changes["status"] not in ("active", "suspended"):
        err(422, "حالة غير صالحة")
    for k, v in changes.items():
        setattr(s, k, v)
    audit(db, p.user.id, "school.update", s.id, "school", s.id, changes)
    db.commit()
    return to_dict(s)


@router.post("/schools/{school_id}/principal")
def create_principal(school_id: str, body: PrincipalIn, p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    s = db.get(m.School, school_id) or err(404, "المدرسة غير موجودة")
    u, code = create_pending_user(db, body.username, body.full_name, body.email, body.phone)
    db.add(m.UserSchoolMembership(user_id=u.id, school_id=s.id, role_code="principal"))
    audit(db, p.user.id, "user.create_principal", s.id, "user", u.id)
    db.commit()
    return {"user": to_dict(u), "activation_code": code,
            "note": "سلّم رمز التفعيل لمدير المدرسة بشكل آمن. لا يمكن عرضه مرة أخرى."}


@router.get("/users")
def list_users(p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    out = []
    for u in db.scalars(select(m.User).order_by(m.User.created_at)).all():
        d = to_dict(u)
        d["memberships"] = [{"school_id": x.school_id, "role": x.role_code, "status": x.status} for x in
                            db.scalars(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == u.id))]
        out.append(d)
    return out


@router.post("/users/{user_id}/status")
def set_user_status(user_id: str, status: str, p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    u = db.get(m.User, user_id) or err(404, "المستخدم غير موجود")
    if status not in ("active", "suspended"):
        err(422, "حالة غير صالحة")
    if u.id == p.user.id:
        err(422, "لا يمكنك إيقاف حسابك")
    u.status = status
    u.token_version += 1
    audit(db, p.user.id, f"user.{status}", None, "user", u.id)
    db.commit()
    return to_dict(u)


@router.get("/health")
def platform_health(p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    since = m.now() - timedelta(days=1)
    return {
        "schools": db.scalar(select(func.count()).select_from(m.School)),
        "users": db.scalar(select(func.count()).select_from(m.User)),
        "active_devices": db.scalar(select(func.count()).select_from(m.Device).where(m.Device.revoked.is_(False))),
        "sync_24h": db.scalar(select(func.count()).select_from(m.SyncLog).where(m.SyncLog.created_at >= since)),
        "open_conflicts": db.scalar(select(func.count()).select_from(m.ConflictLog).where(m.ConflictLog.status == "open")),
        "recent_sync": [to_dict(x) for x in db.scalars(select(m.SyncLog).order_by(m.SyncLog.created_at.desc()).limit(20))],
    }


@router.get("/audit")
def platform_audit(limit: int = 200, p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    """Audit metadata only - no student record contents are exposed here."""
    rows = db.scalars(select(m.AuditLog).order_by(m.AuditLog.created_at.desc()).limit(min(limit, 1000))).all()
    return [to_dict(r) for r in rows]


# ----------------------------------------------------------------- backup / restore
def _serialize(db: Session) -> dict:
    data = {}
    for t in Base.metadata.sorted_tables:
        rows = []
        for r in db.execute(t.select()).mappings():
            rows.append({k: (v.isoformat() if isinstance(v, (date, datetime)) else v) for k, v in r.items()})
        data[t.name] = rows
    return {"format": "school-assistant-backup", "version": 1, "created_at": m.now().isoformat(), "tables": data}


def _fernet():
    if not settings.backup_key:
        err(500, "BACKUP_KEY غير مضبوط على الخادم؛ لا يمكن إنشاء نسخة مشفرة")
    from cryptography.fernet import Fernet
    return Fernet(settings.backup_key.encode())


@router.get("/backup")
def backup(p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    raw = json.dumps(_serialize(db), ensure_ascii=False).encode()
    blob = _fernet().encrypt(raw)
    audit(db, p.user.id, "backup.create", details={"bytes": len(blob)})
    db.commit()
    name = f"school-backup-{m.now().strftime('%Y%m%d-%H%M%S')}.enc"
    return Response(blob, media_type="application/octet-stream",
                    headers={"Content-Disposition": f'attachment; filename="{name}"'})


@router.post("/restore")
def restore(file: UploadFile = File(...), p: Principal = Depends(require_super), db: Session = Depends(get_db)):
    try:
        data = json.loads(_fernet().decrypt(file.file.read()))
    except Exception:
        err(400, "ملف النسخة غير صالح أو مفتاح التشفير مختلف")
    if data.get("format") != "school-assistant-backup":
        err(400, "صيغة النسخة غير معروفة")
    tables = data["tables"]
    actor = p.user.id
    for t in reversed(Base.metadata.sorted_tables):
        db.execute(delete(t))
    for t in Base.metadata.sorted_tables:
        rows = tables.get(t.name, [])
        if not rows:
            continue
        fixed = []
        for r in rows:
            row = {}
            for c in t.columns:
                v = r.get(c.name)
                if v is not None and c.type.python_type in (datetime,):
                    v = datetime.fromisoformat(v)
                elif v is not None and c.type.python_type is date:
                    v = date.fromisoformat(v)
                row[c.name] = v
            fixed.append(row)
        db.execute(t.insert(), fixed)
    audit(db, actor if db.get(m.User, actor) else None, "backup.restore", details={"created_at": data.get("created_at")})
    db.commit()
    return {"restored_tables": len(tables), "created_at": data.get("created_at")}
