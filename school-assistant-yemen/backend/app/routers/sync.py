"""Offline-first synchronization.

push: idempotent (op_id), validated, versioned. Each operation runs in its own savepoint so one
      bad operation never blocks the rest of the queue.
pull: incremental (``since`` cursor) and limited to what the user is authorized to see.
"""
from datetime import datetime, timedelta
from typing import Any, List, Optional

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.orm import Session

from .. import models as m
from ..db import get_db
from ..deps import Principal, SchoolCtx, current_principal, err, school_ctx
from ..services import Conflict, create_exam, submit, to_dict, upsert_attendance, upsert_mark, upsert_plan
from .comms import send_message

router = APIRouter(prefix="/api/sync", tags=["sync"])


class Operation(BaseModel):
    op_id: str = Field(min_length=8, max_length=64)
    entity: str
    action: str = "upsert"
    school_id: str
    record_id: Optional[str] = None
    base_version: Optional[int] = None
    data: dict = {}
    created_at: Optional[str] = None


class PushIn(BaseModel):
    device_id: Optional[str] = None
    operations: List[Operation] = Field(default_factory=list, max_length=500)


HANDLERS = {
    "attendance": lambda ctx, op: upsert_attendance(ctx, op.data, op.base_version, op.record_id),
    "mark": lambda ctx, op: upsert_mark(ctx, op.data, op.base_version, op.record_id),
    "lesson_plan": lambda ctx, op: upsert_plan(ctx, op.data, op.base_version, op.record_id),
    "submission": lambda ctx, op: submit(ctx, op.data, op.record_id),
    "message": lambda ctx, op: send_message(ctx, op.data, op.record_id),
    "exam": lambda ctx, op: create_exam(ctx, op.data, op.record_id),
}


@router.post("/push")
def push(body: PushIn, p: Principal = Depends(current_principal), db: Session = Depends(get_db)):
    results, stats = [], {"accepted": 0, "rejected": 0, "conflicts": 0, "duplicates": 0}
    ctx_cache: dict = {}
    for op in body.operations:
        prev = db.get(m.ProcessedOperation, op.op_id)
        if prev:
            if prev.user_id != p.user.id:
                results.append({"op_id": op.op_id, "status": "rejected", "error": "معرف عملية غير صالح"})
                stats["rejected"] += 1
                continue
            stats["duplicates"] += 1
            results.append({**prev.result, "op_id": op.op_id, "duplicate": True})
            continue
        res: dict = {"op_id": op.op_id}
        sp = db.begin_nested()
        try:
            if op.entity not in HANDLERS or op.action != "upsert":
                raise HTTPException(422, "نوع عملية غير مدعوم")
            if op.school_id not in ctx_cache:
                ctx_cache[op.school_id] = school_ctx(op.school_id, p, db)
            ctx: SchoolCtx = ctx_cache[op.school_id]
            obj = HANDLERS[op.entity](ctx, op)
            sp.commit()
            res.update(status="accepted", record_id=obj.id, server_version=getattr(obj, "version", None),
                       record=to_dict(obj))
            stats["accepted"] += 1
        except Conflict as c:
            sp.rollback()
            srv = c.server_obj
            db.add(m.ConflictLog(school_id=op.school_id, entity=op.entity, record_id=srv.id, op_id=op.op_id,
                                 user_id=p.user.id, client_base_version=op.base_version, server_version=srv.version,
                                 client_data=op.data, server_data=to_dict(srv)))
            res.update(status="conflict", record_id=srv.id, server_version=srv.version, record=to_dict(srv),
                       error="تعارض: عُدّل السجل في الخادم بعد آخر تحميل. أحيل للإدارة للمراجعة")
            stats["conflicts"] += 1
        except HTTPException as e:
            sp.rollback()
            res.update(status="rejected", error=str(e.detail), http_status=e.status_code)
            stats["rejected"] += 1
        except Exception as e:  # never let one operation lose the whole batch
            sp.rollback()
            res.update(status="error", error=f"خطأ في الخادم: {type(e).__name__}")
            results.append(res)
            continue  # transient: not recorded, client will retry
        db.add(m.ProcessedOperation(op_id=op.op_id, user_id=p.user.id, school_id=op.school_id, device_id=body.device_id,
                                    entity=op.entity, record_id=res.get("record_id"), status=res["status"],
                                    result=res, client_created_at=op.created_at))
        results.append(res)
    db.add(m.SyncLog(user_id=p.user.id, device_id=body.device_id or p.device_id, direction="push",
                     accepted=stats["accepted"], rejected=stats["rejected"], conflicts=stats["conflicts"],
                     duplicates=stats["duplicates"]))
    db.commit()
    return {"results": results, "stats": stats, "server_time": m.now().isoformat()}


def _since(v: Optional[str]) -> Optional[datetime]:
    if not v:
        return None
    try:
        return datetime.fromisoformat(v.replace("Z", ""))
    except ValueError:
        err(422, "قيمة since غير صالحة")


@router.get("/pull")
def pull(school_id: str, since: Optional[str] = None, p: Principal = Depends(current_principal),
         db: Session = Depends(get_db)):
    ctx = school_ctx(school_id, p, db)
    cursor = m.now()
    s = _since(since)
    # small overlap protects against clock skew / concurrent commits; client upserts are idempotent
    s_eff = s - timedelta(seconds=5) if s else None
    sid = ctx.school.id

    def changed(model, q):
        if s_eff is not None:
            q = q.where(model.updated_at >= s_eff)
        return [to_dict(x) for x in db.scalars(q)]

    teacher_only = not (ctx.has("students.view") or ctx.has("attendance.view_all"))
    class_ids = ctx.class_ids if teacher_only else set(db.scalars(select(m.ClassSection.id).where(m.ClassSection.school_id == sid)))
    pairs = ctx.assignments
    visible = ctx.visible_student_ids()
    student_q = select(m.Student).where(m.Student.school_id == sid)
    if visible is not None:
        student_q = student_q.where(m.Student.id.in_(visible or {"-"}))
    all_ids = [x for x in db.scalars(select(m.Student.id).where(m.Student.school_id == sid))] if visible is None else list(visible)

    exam_q = select(m.Exam).where(m.Exam.school_id == sid, m.Exam.class_id.in_(class_ids or {"-"}))
    exams_all = db.scalars(exam_q).all()
    if teacher_only:
        exams_all = [e for e in exams_all if (e.class_id, e.subject_id) in pairs]
    exam_ids = [e.id for e in exams_all]

    att_q = select(m.Attendance).where(m.Attendance.school_id == sid, m.Attendance.class_id.in_(class_ids or {"-"}))
    if teacher_only:
        att_q = att_q.where(m.Attendance.subject_id.in_({sb for _, sb in pairs} or {"-"}))
    if s is None:
        att_q = att_q.where(m.Attendance.day >= (cursor - timedelta(days=120)).date())

    subj_ids = {sb for _, sb in pairs}
    reads = set(db.scalars(select(m.AnnouncementRead.announcement_id).where(m.AnnouncementRead.user_id == p.user.id)))
    anns = [a for a in db.scalars(select(m.Announcement).where(m.Announcement.school_id == sid))
            if (not a.audience or p.user.id in a.audience or ctx.has("announcements.send"))
            and (s_eff is None or a.updated_at >= s_eff)]
    my_subs = db.scalars(select(m.Submission).where(m.Submission.school_id == sid, m.Submission.teacher_user_id == p.user.id)).all()
    staff = [{"id": u.id, "full_name": u.full_name, "role": mem.role_code} for u, mem in db.execute(
        select(m.User, m.UserSchoolMembership).join(m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.User.id)
        .where(m.UserSchoolMembership.school_id == sid, m.UserSchoolMembership.status == "active"))
        if mem.role_code != "teacher" or not ctx.is_teacher]

    out: dict[str, Any] = {
        "server_time": cursor.isoformat(),
        "full": s is None,
        "school": {**to_dict(ctx.school), "my_role": ctx.role, "my_permissions": sorted(ctx.perms)},
        "years": [to_dict(x) for x in db.scalars(select(m.AcademicYear).where(m.AcademicYear.school_id == sid))],
        "terms": [to_dict(x) for x in db.scalars(select(m.AcademicTerm).where(m.AcademicTerm.school_id == sid))],
        "grades": [to_dict(x) for x in db.scalars(select(m.GradeLevel).where(m.GradeLevel.school_id == sid))],
        "classes": [to_dict(x) for x in db.scalars(select(m.ClassSection).where(m.ClassSection.id.in_(class_ids or {"-"})))],
        "subjects": [to_dict(x) for x in db.scalars(select(m.Subject).where(m.Subject.school_id == sid))
                     if not teacher_only or x.id in subj_ids],
        "assignments": [to_dict(x) for x in db.scalars(select(m.TeacherAssignment).where(
            m.TeacherAssignment.school_id == sid, m.TeacherAssignment.teacher_user_id == p.user.id,
            m.TeacherAssignment.active.is_(True)))],
        # full id lists let the device delete anything it is no longer authorized to keep
        "visible_student_ids": all_ids,
        "visible_exam_ids": exam_ids,
        "students": changed(m.Student, student_q),
        "enrollments": changed(m.StudentEnrollment, select(m.StudentEnrollment).where(
            m.StudentEnrollment.school_id == sid, m.StudentEnrollment.class_id.in_(class_ids or {"-"}))),
        "exams": [to_dict(e) for e in exams_all if s_eff is None or e.updated_at >= s_eff],
        "marks": changed(m.StudentMark, select(m.StudentMark).where(m.StudentMark.exam_id.in_(exam_ids or ["-"]))),
        "attendance": changed(m.Attendance, att_q),
        "plans": changed(m.LessonPlan, select(m.LessonPlan).where(m.LessonPlan.school_id == sid,
                                                                  m.LessonPlan.teacher_user_id == p.user.id)),
        "submissions": [to_dict(x) for x in my_subs if s_eff is None or x.updated_at >= s_eff],
        "reviews": [to_dict(r) for r in db.scalars(select(m.SubmissionReview).where(
            m.SubmissionReview.submission_id.in_([x.id for x in my_subs] or ["-"])))
            if s_eff is None or r.created_at >= s_eff],
        "announcements": [{**to_dict(a), "read": a.id in reads} for a in anns],
        "messages": changed(m.Message, select(m.Message).where(m.Message.school_id == sid, (
            m.Message.sender_id == p.user.id) | (m.Message.recipient_id == p.user.id))),
        "notifications": changed(m.Notification, select(m.Notification).where(
            m.Notification.user_id == p.user.id, m.Notification.school_id == sid)),
        "timetable": [to_dict(x) for x in db.scalars(select(m.TimetableEntry).where(
            m.TimetableEntry.school_id == sid, (m.TimetableEntry.teacher_user_id == p.user.id) |
            (m.TimetableEntry.class_id.in_(class_ids or {"-"}))))],
        "library": [{**to_dict(it), "files": [to_dict(f) for f in db.scalars(select(m.LibraryFile).where(
            m.LibraryFile.item_id == it.id))]} for it in db.scalars(select(m.LibraryItem).where(
            (m.LibraryItem.school_id == sid) | (m.LibraryItem.school_id.is_(None))))],
        "staff": staff,
    }
    db.add(m.SyncLog(user_id=p.user.id, device_id=p.device_id, direction="pull"))
    db.commit()
    return out
