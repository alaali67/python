from datetime import timedelta
from typing import Optional

from fastapi import APIRouter, Depends, Request
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import models as m
from ..config import settings
from ..db import get_db
from ..deps import Principal, audit, current_principal, err, role_permissions
from ..security import (decode_token, hash_code, hash_password, login_limiter, make_token,
                        password_problems, verify_password)

router = APIRouter(prefix="/api/auth", tags=["auth"])


class LoginIn(BaseModel):
    username: str
    password: str
    device_id: Optional[str] = None
    device_name: Optional[str] = None


class ActivateIn(BaseModel):
    username: str
    activation_code: str
    new_password: str
    device_id: Optional[str] = None
    device_name: Optional[str] = None


class RefreshIn(BaseModel):
    refresh_token: str


class ChangePasswordIn(BaseModel):
    old_password: str
    new_password: str


def _register_device(db: Session, user: m.User, device_id: Optional[str], name: Optional[str]):
    if not device_id:
        return
    d = db.scalar(select(m.Device).where(m.Device.user_id == user.id, m.Device.device_id == device_id))
    if d is None:
        d = m.Device(user_id=user.id, device_id=device_id, name=name)
        db.add(d)
    if d.revoked:
        err(403, "هذا الجهاز ملغى من الإدارة. تواصل مع إدارة المدرسة")
    d.last_seen = m.now()
    if name:
        d.name = name


def session_payload(db: Session, user: m.User, device_id: Optional[str]) -> dict:
    mems = db.scalars(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == user.id,
                                                           m.UserSchoolMembership.status == "active")).all()
    schools = []
    for mem in mems:
        s = db.get(m.School, mem.school_id)
        if s and s.status == "active":
            schools.append({"id": s.id, "name": s.name, "name_en": s.name_en, "role": mem.role_code,
                            "is_demo": s.is_demo,
                            "permissions": sorted(role_permissions(db, s.id, mem.role_code))})
    return {
        "access_token": make_token(user.id, user.token_version, "access", device_id),
        "refresh_token": make_token(user.id, user.token_version, "refresh", device_id),
        "token_type": "bearer",
        "offline_grace_days": settings.offline_grace_days,
        "server_time": m.now().isoformat(),
        "user": {"id": user.id, "username": user.username, "full_name": user.full_name,
                 "is_super": user.is_super, "email": user.email},
        "schools": schools,
    }


@router.post("/login")
def login(body: LoginIn, request: Request, db: Session = Depends(get_db)):
    ip = request.client.host if request.client else "?"
    if not login_limiter.check(f"{ip}:{body.username.lower()}"):
        err(429, "محاولات كثيرة، حاول بعد بضع دقائق")
    user = db.scalar(select(m.User).where(m.User.username == body.username.strip()))
    if not user or not verify_password(body.password, user.password_hash):
        audit(db, user.id if user else None, "auth.login_failed", details={"username": body.username}, ip=ip)
        db.commit()
        err(401, "اسم المستخدم أو كلمة المرور غير صحيحة")
    if user.status == "pending":
        err(403, "الحساب غير مفعل بعد. استخدم رمز التفعيل")
    if user.status != "active":
        err(403, "الحساب موقوف. تواصل مع الإدارة")
    _register_device(db, user, body.device_id, body.device_name)
    user.last_login_at = m.now()
    audit(db, user.id, "auth.login", details={"device": body.device_id}, ip=ip)
    out = session_payload(db, user, body.device_id)
    db.commit()
    return out


@router.post("/activate")
def activate(body: ActivateIn, request: Request, db: Session = Depends(get_db)):
    ip = request.client.host if request.client else "?"
    if not login_limiter.check(f"act:{ip}:{body.username.lower()}"):
        err(429, "محاولات كثيرة، حاول لاحقًا")
    user = db.scalar(select(m.User).where(m.User.username == body.username.strip()))
    if (not user or not user.activation_code_hash or user.activation_code_hash != hash_code(body.activation_code)
            or (user.activation_expires and user.activation_expires < m.now())):
        err(400, "رمز التفعيل غير صحيح أو منتهي الصلاحية")
    if user.status == "suspended":
        err(403, "الحساب موقوف")
    prob = password_problems(body.new_password)
    if prob:
        err(422, prob)
    user.password_hash = hash_password(body.new_password)
    user.activation_code_hash = None
    user.activation_expires = None
    user.status = "active"
    user.token_version += 1
    _register_device(db, user, body.device_id, body.device_name)
    audit(db, user.id, "auth.activate", ip=ip)
    out = session_payload(db, user, body.device_id)
    db.commit()
    return out


@router.post("/refresh")
def refresh(body: RefreshIn, db: Session = Depends(get_db)):
    try:
        data = decode_token(body.refresh_token)
    except Exception:
        err(401, "انتهت الجلسة، سجل الدخول مجددًا")
    if data.get("typ") != "refresh":
        err(401, "رمز غير صالح")
    user = db.get(m.User, data.get("sub"))
    if not user or user.token_version != data.get("tv") or user.status != "active":
        err(401, "انتهت الجلسة، سجل الدخول مجددًا")
    dev = data.get("dev")
    if dev:
        d = db.scalar(select(m.Device).where(m.Device.user_id == user.id, m.Device.device_id == dev))
        if d and d.revoked:
            err(401, "تم إلغاء صلاحية هذا الجهاز " + ("[DEVICE_WIPE]" if d.wipe_requested else "[DEVICE_REVOKED]"))
        if d:
            d.last_seen = m.now()
    out = session_payload(db, user, dev)
    db.commit()
    return out


@router.get("/me")
def me(p: Principal = Depends(current_principal), db: Session = Depends(get_db)):
    out = session_payload(db, p.user, p.device_id)
    out.pop("access_token"), out.pop("refresh_token")
    d = db.scalar(select(m.Device).where(m.Device.user_id == p.user.id, m.Device.device_id == p.device_id)) \
        if p.device_id else None
    out["wipe_requested"] = bool(d and d.wipe_requested)
    return out


@router.post("/change-password")
def change_password(body: ChangePasswordIn, p: Principal = Depends(current_principal), db: Session = Depends(get_db)):
    if not verify_password(body.old_password, p.user.password_hash):
        err(400, "كلمة المرور الحالية غير صحيحة")
    prob = password_problems(body.new_password)
    if prob:
        err(422, prob)
    user = db.get(m.User, p.user.id)
    user.password_hash = hash_password(body.new_password)
    user.token_version += 1
    audit(db, user.id, "auth.change_password")
    out = session_payload(db, user, p.device_id)
    db.commit()
    return out
