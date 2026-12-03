"""Correspondence, notifications, educational library, accounting and reports."""
import csv
import hashlib
import io
import os
from typing import List, Optional

from fastapi import APIRouter, Depends, File, Form, UploadFile
from fastapi.responses import FileResponse, Response
from pydantic import BaseModel
from sqlalchemy import func, select

from .. import models as m
from ..config import settings
from ..deps import SchoolCtx, audit, err, notify, parse_date, school_ctx
from ..services import to_dict

router = APIRouter(prefix="/api/schools/{school_id}", tags=["communication"])


# ----------------------------------------------------------------- announcements
class AnnouncementIn(BaseModel):
    title: str
    body: str
    kind: str = "announcement"
    audience: List[str] = []  # empty = whole school


def _visible_announcements(ctx: SchoolCtx):
    rows = ctx.db.scalars(select(m.Announcement).where(m.Announcement.school_id == ctx.school.id)
                          .order_by(m.Announcement.created_at.desc())).all()
    if ctx.has("announcements.send"):
        return rows
    return [a for a in rows if not a.audience or ctx.user.id in a.audience]


@router.get("/announcements")
def list_announcements(ctx: SchoolCtx = Depends(school_ctx)):
    reads = set(ctx.db.scalars(select(m.AnnouncementRead.announcement_id).where(m.AnnouncementRead.user_id == ctx.user.id)))
    out = []
    for a in _visible_announcements(ctx):
        d = to_dict(a)
        d["read"] = a.id in reads
        if ctx.has("announcements.send"):
            d["read_count"] = ctx.db.scalar(select(func.count()).select_from(m.AnnouncementRead).where(
                m.AnnouncementRead.announcement_id == a.id))
        out.append(d)
    return out


@router.post("/announcements")
def create_announcement(body: AnnouncementIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("announcements.send")
    if body.kind not in ("announcement", "letter", "instruction"):
        err(422, "نوع غير صالح")
    members = set(ctx.db.scalars(select(m.UserSchoolMembership.user_id).where(
        m.UserSchoolMembership.school_id == ctx.school.id)))
    if any(u not in members for u in body.audience):
        err(422, "بعض المستلمين ليسوا من هذه المدرسة")
    a = m.Announcement(school_id=ctx.school.id, created_by=ctx.user.id, **body.model_dump())
    ctx.db.add(a)
    ctx.db.flush()
    for uid in (body.audience or members):
        if uid != ctx.user.id:
            notify(ctx.db, uid, "تعميم جديد" if body.kind == "announcement" else "خطاب/تعليمات جديدة", body.title,
                   ctx.school.id, "announcement", a.id)
    audit(ctx.db, ctx.user.id, "announcement.create", ctx.school.id, "announcement", a.id)
    ctx.db.commit()
    return to_dict(a)


@router.post("/announcements/{ann_id}/read")
def mark_announcement_read(ann_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    a = ctx.owned(m.Announcement, ann_id, "التعميم")
    if a.audience and ctx.user.id not in a.audience and not ctx.has("announcements.send"):
        err(403, "غير مصرح")
    if not ctx.db.scalar(select(m.AnnouncementRead).where(m.AnnouncementRead.announcement_id == a.id,
                                                          m.AnnouncementRead.user_id == ctx.user.id)):
        ctx.db.add(m.AnnouncementRead(announcement_id=a.id, user_id=ctx.user.id))
        ctx.db.commit()
    return {"ok": True}


# ----------------------------------------------------------------- messages (private)
class MessageIn(BaseModel):
    id: Optional[str] = None
    recipient_id: str
    subject: str
    body: str


def send_message(ctx: SchoolCtx, data: dict, record_id: Optional[str] = None) -> m.Message:
    ctx.need("messages.send")
    if record_id:
        existing = ctx.db.get(m.Message, record_id)
        if existing:
            if existing.sender_id != ctx.user.id:
                err(403, "غير مصرح")
            return existing
    mem = ctx.db.scalar(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == data.get("recipient_id"),
                                                             m.UserSchoolMembership.school_id == ctx.school.id))
    if not mem:
        err(422, "المستلم ليس من هذه المدرسة")
    if ctx.is_teacher and mem.role_code == "teacher":
        err(403, "المراسلات الرسمية تكون مع إدارة المدرسة")
    msg = m.Message(id=record_id or m.uid(), school_id=ctx.school.id, sender_id=ctx.user.id,
                    recipient_id=data["recipient_id"], subject=(data.get("subject") or "")[:300], body=data.get("body") or "")
    ctx.db.add(msg)
    notify(ctx.db, msg.recipient_id, "رسالة جديدة", f"{ctx.user.full_name}: {msg.subject}", ctx.school.id, "message", msg.id)
    ctx.db.flush()
    return msg


@router.get("/messages")
def list_messages(ctx: SchoolCtx = Depends(school_ctx)):
    """Only the sender and the recipient can ever read a private message."""
    q = select(m.Message).where(m.Message.school_id == ctx.school.id,
                                (m.Message.sender_id == ctx.user.id) | (m.Message.recipient_id == ctx.user.id))
    names = {u.id: u.full_name for u in ctx.db.scalars(select(m.User).join(
        m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.User.id).where(m.UserSchoolMembership.school_id == ctx.school.id))}
    return [{**to_dict(x), "sender_name": names.get(x.sender_id), "recipient_name": names.get(x.recipient_id)}
            for x in ctx.db.scalars(q.order_by(m.Message.created_at.desc()))]


@router.post("/messages")
def post_message(body: MessageIn, ctx: SchoolCtx = Depends(school_ctx)):
    msg = send_message(ctx, body.model_dump(), body.id)
    ctx.db.commit()
    return to_dict(msg)


@router.post("/messages/{msg_id}/read")
def read_message(msg_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    msg = ctx.owned(m.Message, msg_id, "الرسالة")
    if msg.recipient_id != ctx.user.id:
        err(403, "غير مصرح")
    if not msg.read_at:
        msg.read_at = m.now()
        ctx.db.commit()
    return {"ok": True}


@router.get("/notifications")
def list_notifications(ctx: SchoolCtx = Depends(school_ctx)):
    return [to_dict(n) for n in ctx.db.scalars(select(m.Notification).where(
        m.Notification.user_id == ctx.user.id, m.Notification.school_id == ctx.school.id)
        .order_by(m.Notification.created_at.desc()).limit(200))]


@router.post("/notifications/read-all")
def read_all(ctx: SchoolCtx = Depends(school_ctx)):
    for n in ctx.db.scalars(select(m.Notification).where(m.Notification.user_id == ctx.user.id,
                                                         m.Notification.read_at.is_(None))):
        n.read_at = m.now()
    ctx.db.commit()
    return {"ok": True}


# ----------------------------------------------------------------- library
@router.get("/library")
def list_library(grade_level: Optional[int] = None, subject: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.LibraryItem).where((m.LibraryItem.school_id == ctx.school.id) | (m.LibraryItem.school_id.is_(None)))
    if grade_level:
        q = q.where(m.LibraryItem.grade_level == grade_level)
    if subject:
        q = q.where(m.LibraryItem.subject_name.contains(subject))
    out = []
    for it in ctx.db.scalars(q.order_by(m.LibraryItem.grade_level, m.LibraryItem.title)):
        d = to_dict(it)
        d["files"] = [to_dict(f) for f in ctx.db.scalars(select(m.LibraryFile).where(m.LibraryFile.item_id == it.id))]
        out.append(d)
    return out


ALLOWED_TYPES = {"application/pdf": ".pdf", "application/epub+zip": ".epub", "image/png": ".png", "image/jpeg": ".jpg"}


@router.post("/library")
async def upload_library(title: str = Form(...), item_type: str = Form("textbook"), grade_level: Optional[int] = Form(None),
                         subject_name: Optional[str] = Form(None), term: Optional[str] = Form(None),
                         part: Optional[str] = Form(None), edition: Optional[str] = Form(None),
                         publication_year: Optional[str] = Form(None), source: str = Form(...),
                         file: UploadFile = File(...), ctx: SchoolCtx = Depends(school_ctx)):
    """Only upload materials you are authorized to distribute. Items start as 'unverified'."""
    ctx.need("library.manage")
    ext = ALLOWED_TYPES.get(file.content_type or "")
    if not ext:
        err(422, "نوع الملف غير مسموح (PDF/EPUB/صور فقط)")
    if grade_level is not None and not 1 <= grade_level <= 12:
        err(422, "الصف يجب أن يكون من 1 إلى 12")
    item = m.LibraryItem(school_id=ctx.school.id, title=title, item_type=item_type, grade_level=grade_level,
                         subject_name=subject_name, term=term, part=part, edition=edition,
                         publication_year=publication_year, source=source, created_by=ctx.user.id)
    ctx.db.add(item)
    ctx.db.flush()
    os.makedirs(os.path.join(settings.storage_dir, "library"), exist_ok=True)
    path = os.path.join(settings.storage_dir, "library", f"{item.id}{ext}")
    h, size = hashlib.sha256(), 0
    with open(path, "wb") as f:
        while chunk := await file.read(1024 * 1024):
            size += len(chunk)
            if size > settings.max_upload_mb * 1024 * 1024:
                f.close()
                os.remove(path)
                err(413, "الملف أكبر من الحد المسموح")
            h.update(chunk)
            f.write(chunk)
    lf = m.LibraryFile(item_id=item.id, filename=os.path.basename(file.filename or "file" + ext)[:300],
                       stored_path=path, size=size, sha256=h.hexdigest(), content_type=file.content_type)
    ctx.db.add(lf)
    audit(ctx.db, ctx.user.id, "library.upload", ctx.school.id, "library", item.id, {"size": size})
    ctx.db.commit()
    return {**to_dict(item), "files": [to_dict(lf)]}


@router.post("/library/{item_id}/verify")
def verify_library(item_id: str, verified: bool = True, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("library.manage")
    it = ctx.owned(m.LibraryItem, item_id, "الكتاب")
    it.verification_status = "verified" if verified else "unverified"
    audit(ctx.db, ctx.user.id, "library.verify", ctx.school.id, "library", it.id, {"verified": verified})
    ctx.db.commit()
    return to_dict(it)


@router.get("/library/files/{file_id}")
def download_library_file(file_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    """Supports HTTP Range so interrupted downloads on weak connections can resume."""
    lf = ctx.db.get(m.LibraryFile, file_id) or err(404, "الملف غير موجود")
    it = ctx.db.get(m.LibraryItem, lf.item_id)
    if it.school_id not in (None, ctx.school.id):
        err(404, "الملف غير موجود")
    return FileResponse(lf.stored_path, media_type=lf.content_type, filename=lf.filename,
                        headers={"X-Content-SHA256": lf.sha256})


# ----------------------------------------------------------------- finance
class MoneyIn(BaseModel):
    category: str
    amount: float
    day: str
    receipt_no: Optional[str] = None
    description: Optional[str] = None


@router.post("/finance/{kind}")
def add_money(kind: str, body: MoneyIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("finance.manage")
    model = {"revenues": m.Revenue, "expenses": m.Expense}.get(kind) or err(404, "غير موجود")
    if body.amount <= 0:
        err(422, "المبلغ يجب أن يكون أكبر من صفر")
    row = model(school_id=ctx.school.id, created_by=ctx.user.id, category=body.category, amount=body.amount,
                day=parse_date(body.day), receipt_no=body.receipt_no, description=body.description)
    ctx.db.add(row)
    audit(ctx.db, ctx.user.id, f"finance.{kind}.create", ctx.school.id, kind, row.id, {"amount": body.amount})
    ctx.db.commit()
    return to_dict(row)


@router.get("/finance")
def finance_report(date_from: Optional[str] = None, date_to: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("finance.view")
    out = {}
    for kind, model in (("revenues", m.Revenue), ("expenses", m.Expense)):
        q = select(model).where(model.school_id == ctx.school.id)
        if date_from:
            q = q.where(model.day >= parse_date(date_from))
        if date_to:
            q = q.where(model.day <= parse_date(date_to))
        rows = ctx.db.scalars(q.order_by(model.day)).all()
        out[kind] = [to_dict(r) for r in rows]
        out[f"{kind}_total"] = round(sum(r.amount for r in rows), 2)
    out["balance"] = round(out["revenues_total"] - out["expenses_total"], 2)
    return out


# ----------------------------------------------------------------- reports
def _csv(rows: List[dict], cols: List[tuple], name: str) -> Response:
    buf = io.StringIO()
    w = csv.writer(buf)
    w.writerow([c[1] for c in cols])
    for r in rows:
        w.writerow([r.get(c[0], "") if r.get(c[0]) is not None else "" for c in cols])
    # UTF-8 BOM so Excel opens Arabic correctly
    return Response("﻿" + buf.getvalue(), media_type="text/csv; charset=utf-8",
                    headers={"Content-Disposition": f'attachment; filename="{name}.csv"'})


@router.get("/reports/{report}")
def report(report: str, class_id: Optional[str] = None, exam_id: Optional[str] = None, fmt: str = "json",
           ctx: SchoolCtx = Depends(school_ctx)):
    db, sid = ctx.db, ctx.school.id
    ctx.need("reports.view", "finance.view")
    if report == "students":
        ctx.need("reports.view")
        q = select(m.Student, m.StudentEnrollment.class_id).outerjoin(m.StudentEnrollment, (
            m.StudentEnrollment.student_id == m.Student.id) & (m.StudentEnrollment.status == "active")).where(
            m.Student.school_id == sid, m.Student.status == "active")
        if class_id:
            q = q.where(m.StudentEnrollment.class_id == class_id)
        classes = {c.id: c.name for c in db.scalars(select(m.ClassSection).where(m.ClassSection.school_id == sid))}
        rows = [{"student_no": s.student_no, "full_name": s.full_name, "gender": s.gender or "",
                 "class": classes.get(cid, "")} for s, cid in db.execute(q.order_by(m.Student.full_name))]
        cols = [("student_no", "الرقم المدرسي"), ("full_name", "اسم الطالب"), ("gender", "الجنس"), ("class", "الصف")]
        title = "كشف أسماء الطلاب"
    elif report == "teachers":
        ctx.need("reports.view")
        rows = []
        for u, t in db.execute(select(m.User, m.Teacher).join(m.Teacher, m.Teacher.user_id == m.User.id).where(m.Teacher.school_id == sid)):
            load = db.scalar(select(func.count()).select_from(m.TimetableEntry).where(m.TimetableEntry.teacher_user_id == u.id))
            n_assign = db.scalar(select(func.count()).select_from(m.TeacherAssignment).where(
                m.TeacherAssignment.teacher_user_id == u.id, m.TeacherAssignment.active.is_(True)))
            rows.append({"employee_no": t.employee_no or "", "full_name": u.full_name, "specialization": t.specialization or "",
                         "assignments": n_assign, "weekly_periods": load})
        cols = [("employee_no", "الرقم الوظيفي"), ("full_name", "الاسم"), ("specialization", "التخصص"),
                ("assignments", "عدد التكليفات"), ("weekly_periods", "الحصص الأسبوعية")]
        title = "كشف المعلمين والأنصبة"
    elif report == "grades":
        from .academic import exam_marks
        if not exam_id:
            err(422, "حدد الاختبار")
        data = exam_marks(exam_id, ctx)
        labels = {"entered": "", "missing": "لم ترصد", "absent": "غائب", "excused": "معذور"}
        rows = [{"student_no": r["student_no"], "name": r["name"],
                 "mark": r["mark"] if r["mark"] is not None else labels.get(r["mark_status"], "")} for r in data["rows"]]
        cols = [("student_no", "الرقم المدرسي"), ("name", "اسم الطالب"), ("mark", f"الدرجة من {data['exam']['max_mark']:g}")]
        title = f"كشف درجات: {data['exam']['name']}"
    elif report == "submissions":
        ctx.need("submissions.review")
        rows = [{"teacher": n, "title": s.title, "kind": s.kind, "status": s.status,
                 "submitted_at": s.submitted_at.strftime("%Y-%m-%d %H:%M")} for s, n in db.execute(
            select(m.Submission, m.User.full_name).join(m.User, m.User.id == m.Submission.teacher_user_id)
            .where(m.Submission.school_id == sid).order_by(m.Submission.submitted_at.desc()))]
        cols = [("teacher", "المعلم"), ("title", "العنوان"), ("kind", "النوع"), ("status", "الحالة"), ("submitted_at", "تاريخ الإرسال")]
        title = "تقرير متابعة الإرساليات"
    elif report == "sync":
        ctx.need("users.manage")
        rows = [{"user": n, "device": s.device_id or "", "direction": s.direction, "accepted": s.accepted,
                 "rejected": s.rejected, "conflicts": s.conflicts, "at": s.created_at.strftime("%Y-%m-%d %H:%M")}
                for s, n in db.execute(select(m.SyncLog, m.User.full_name).join(m.User, m.User.id == m.SyncLog.user_id).join(
                    m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.SyncLog.user_id).where(
                    m.UserSchoolMembership.school_id == sid).order_by(m.SyncLog.created_at.desc()).limit(500))]
        cols = [("user", "المستخدم"), ("device", "الجهاز"), ("direction", "الاتجاه"), ("accepted", "مقبول"),
                ("rejected", "مرفوض"), ("conflicts", "تعارض"), ("at", "الوقت")]
        title = "تقرير المزامنة"
    else:
        err(404, "تقرير غير معروف")
    if fmt == "csv":
        return _csv(rows, cols, report)
    header = db.scalar(select(m.SchoolSetting).where(m.SchoolSetting.school_id == sid, m.SchoolSetting.key == "report_header"))
    return {"title": title, "school": ctx.school.name, "header": header.value if header else {},
            "columns": [{"key": k, "label": l} for k, l in cols], "rows": rows}
