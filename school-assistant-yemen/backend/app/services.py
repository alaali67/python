"""Domain rules shared by the REST endpoints and the offline-sync engine."""
from datetime import date, datetime
from typing import Any, Optional

from sqlalchemy import select

from . import models as m
from .deps import SchoolCtx, audit, err, notify, parse_date, users_with_perm

ATTENDANCE_STATUSES = {"present", "absent", "late", "permitted", "excused", "unexcused"}
MARK_STATUSES = {"entered", "missing", "absent", "excused"}
PLAN_TYPES = {"annual", "semester", "monthly", "weekly", "daily", "lesson"}
EXAM_TYPES = {"monthly", "participation", "homework", "semester", "final", "other"}


def to_dict(obj) -> dict:
    out = {}
    for c in obj.__table__.columns:
        if c.name in ("password_hash", "activation_code_hash", "stored_path"):
            continue
        v = getattr(obj, c.name)
        if isinstance(v, (date, datetime)):
            v = v.isoformat()
        out[c.name] = v
    return out


class Conflict(Exception):
    def __init__(self, server_obj):
        self.server_obj = server_obj


def _check_version(obj, base_version: Optional[int], force: bool):
    if force or obj is None:
        return
    if base_version is None or base_version != obj.version:
        raise Conflict(obj)


# ------------------------------------------------------------------ attendance
def upsert_attendance(ctx: SchoolCtx, data: dict, base_version: Optional[int] = None,
                      record_id: Optional[str] = None, force: bool = False) -> m.Attendance:
    db = ctx.db
    cls = ctx.owned(m.ClassSection, data.get("class_id"), "الصف")
    subj = ctx.owned(m.Subject, data.get("subject_id"), "المادة")
    if not cls or not subj:
        err(422, "الصف والمادة مطلوبان")
    if not (ctx.has("attendance.manage") or (ctx.has("attendance.record") and
                                             (cls.id, subj.id) in ctx.assignments)):
        err(403, "لا تملك صلاحية رصد حضور هذا الصف")
    student = ctx.owned(m.Student, data.get("student_id"), "الطالب")
    enrolled = db.scalar(select(m.StudentEnrollment.id).where(
        m.StudentEnrollment.student_id == student.id, m.StudentEnrollment.class_id == cls.id,
        m.StudentEnrollment.status == "active"))
    if not enrolled:
        err(422, "الطالب غير مسجل في هذا الصف")
    status = data.get("status")
    if status not in ATTENDANCE_STATUSES:
        err(422, "حالة حضور غير صالحة")
    day = parse_date(data.get("day"))
    if not day:
        err(422, "التاريخ مطلوب")
    obj = db.scalar(select(m.Attendance).where(m.Attendance.student_id == student.id, m.Attendance.day == day,
                                               m.Attendance.subject_id == subj.id))
    if obj is None and record_id:
        obj = db.get(m.Attendance, record_id)
        if obj is not None and obj.school_id != ctx.school.id:
            err(404, "السجل غير موجود")
    if obj is not None:
        if obj.status == status and (obj.note or "") == (data.get("note") or ""):
            return obj  # identical data -> idempotent no-op
        _check_version(obj, base_version, force)
        obj.status, obj.note, obj.recorded_by = status, data.get("note"), ctx.user.id
        obj.version += 1
    else:
        obj = m.Attendance(id=record_id or m.uid(), school_id=ctx.school.id, class_id=cls.id, subject_id=subj.id,
                           student_id=student.id, day=day, status=status, note=data.get("note"),
                           recorded_by=ctx.user.id)
        db.add(obj)
    db.flush()
    return obj


# ------------------------------------------------------------------ marks
def upsert_mark(ctx: SchoolCtx, data: dict, base_version: Optional[int] = None,
                record_id: Optional[str] = None, force: bool = False, reason: Optional[str] = None) -> m.StudentMark:
    db = ctx.db
    exam = ctx.owned(m.Exam, data.get("exam_id"), "الاختبار")
    if not exam:
        err(422, "الاختبار مطلوب")
    if not (ctx.has("marks.review") or (ctx.has("marks.enter") and (exam.class_id, exam.subject_id) in ctx.assignments)):
        err(403, "لا تملك صلاحية رصد درجات هذه المادة")
    student = ctx.owned(m.Student, data.get("student_id"), "الطالب")
    status = data.get("mark_status") or "entered"
    if status not in MARK_STATUSES:
        err(422, "حالة الدرجة غير صالحة")
    raw = data.get("mark")
    if status == "entered":
        if raw in (None, ""):
            err(422, "أدخل الدرجة أو اختر حالة (غائب/لم ترصد)")
        try:
            mark = float(raw)
        except (TypeError, ValueError):
            err(422, "الدرجة يجب أن تكون رقمًا")
        if mark < 0 or mark > exam.max_mark:
            err(422, f"الدرجة يجب أن تكون بين 0 و {exam.max_mark:g}")
    else:
        mark = None  # missing / absent never becomes zero
    obj = db.scalar(select(m.StudentMark).where(m.StudentMark.exam_id == exam.id, m.StudentMark.student_id == student.id))
    if obj is not None:
        if obj.locked or exam.status == "approved":
            err(409, "الدرجة معتمدة ولا يمكن تعديلها إلا بإعادة فتحها من الإدارة")
        if obj.mark == mark and obj.mark_status == status:
            return obj
        _check_version(obj, base_version, force)
        db.add(m.MarkHistory(school_id=ctx.school.id, mark_id=obj.id, old_mark=obj.mark, new_mark=mark,
                             old_status=obj.mark_status, new_status=status, changed_by=ctx.user.id, reason=reason))
        obj.mark, obj.mark_status, obj.entered_by = mark, status, ctx.user.id
        obj.version += 1
    else:
        if exam.status == "approved":
            err(409, "الاختبار معتمد ولا يقبل درجات جديدة")
        obj = m.StudentMark(id=record_id or m.uid(), school_id=ctx.school.id, exam_id=exam.id,
                            student_id=student.id, mark=mark, mark_status=status, entered_by=ctx.user.id)
        db.add(obj)
    db.flush()
    return obj


# ------------------------------------------------------------------ exams (offline creation by teachers)
def create_exam(ctx: SchoolCtx, data: dict, record_id: Optional[str] = None) -> m.Exam:
    db = ctx.db
    if record_id:
        existing = db.get(m.Exam, record_id)
        if existing:
            if existing.school_id != ctx.school.id:
                err(404, "الاختبار غير موجود")
            return existing  # creation is idempotent; edits go through the administration
    cls = ctx.owned(m.ClassSection, data.get("class_id"), "الصف")
    subj = ctx.owned(m.Subject, data.get("subject_id"), "المادة")
    if not cls or not subj:
        err(422, "الصف والمادة مطلوبان")
    if not (ctx.has("exams.manage") or (ctx.has("marks.enter") and (cls.id, subj.id) in ctx.assignments)):
        err(403, "لا تملك صلاحية إنشاء اختبار لهذه المادة")
    if data.get("exam_type") not in EXAM_TYPES:
        err(422, "نوع الاختبار غير صالح")
    try:
        max_mark = float(data.get("max_mark"))
    except (TypeError, ValueError):
        err(422, "الدرجة العظمى غير صالحة")
    if not 0 < max_mark <= 1000:
        err(422, "الدرجة العظمى غير صالحة")
    if not (data.get("name") or "").strip():
        err(422, "اسم الاختبار مطلوب")
    e = m.Exam(id=record_id or m.uid(), school_id=ctx.school.id, year_id=cls.year_id, class_id=cls.id,
               subject_id=subj.id, term_id=None, name=data["name"].strip()[:200], exam_type=data["exam_type"],
               max_mark=max_mark, exam_date=parse_date(data.get("exam_date")), created_by=ctx.user.id)
    db.add(e)
    db.flush()
    audit(db, ctx.user.id, "exam.create", ctx.school.id, "exam", e.id)
    return e


# ------------------------------------------------------------------ plans
def upsert_plan(ctx: SchoolCtx, data: dict, base_version: Optional[int] = None,
                record_id: Optional[str] = None, force: bool = False) -> m.LessonPlan:
    db = ctx.db
    ctx.need("plans.own")
    if data.get("plan_type") not in PLAN_TYPES:
        err(422, "نوع الخطة غير صالح")
    if not (data.get("title") or "").strip():
        err(422, "عنوان الخطة مطلوب")
    if data.get("subject_id"):
        ctx.owned(m.Subject, data["subject_id"], "المادة")
    if data.get("class_id"):
        ctx.owned(m.ClassSection, data["class_id"], "الصف")
    obj = db.get(m.LessonPlan, record_id) if record_id else None
    if obj is not None:
        if obj.school_id != ctx.school.id or obj.teacher_user_id != ctx.user.id:
            err(403, "لا يمكنك تعديل خطة معلم آخر")
        if obj.status == "approved":
            err(409, "الخطة معتمدة من الإدارة ولا يمكن تعديلها")
        _check_version(obj, base_version, force)
        obj.version += 1
    else:
        obj = m.LessonPlan(id=record_id or m.uid(), school_id=ctx.school.id, teacher_user_id=ctx.user.id,
                           plan_type=data["plan_type"], title="")
        db.add(obj)
    obj.plan_type = data["plan_type"]
    obj.title = data["title"].strip()
    obj.subject_id = data.get("subject_id") or None
    obj.class_id = data.get("class_id") or None
    obj.plan_date = parse_date(data.get("plan_date"))
    obj.content = data.get("content") or {}
    if not obj.status:
        obj.status = "draft"
    db.flush()
    return obj


# ------------------------------------------------------------------ submissions
def submit(ctx: SchoolCtx, data: dict, record_id: Optional[str] = None) -> m.Submission:
    """Create or resubmit a teacher submission. Server persistence != administrative approval."""
    db = ctx.db
    kind = data.get("kind")
    if kind not in ("grades", "attendance", "lesson_plan", "report"):
        err(422, "نوع الإرسالية غير صالح")
    ref_id = data.get("ref_id")
    if kind == "grades":
        exam = ctx.owned(m.Exam, ref_id, "الاختبار")
        if not ctx.can_class_subject(exam.class_id, exam.subject_id):
            err(403, "لا تملك صلاحية إرسال درجات هذا الاختبار")
    elif kind == "lesson_plan":
        plan = ctx.owned(m.LessonPlan, ref_id, "الخطة")
        if plan.teacher_user_id != ctx.user.id:
            err(403, "لا يمكنك إرسال خطة معلم آخر")
    obj = db.get(m.Submission, record_id) if record_id else None
    if obj is not None:
        if obj.school_id != ctx.school.id or obj.teacher_user_id != ctx.user.id:
            err(403, "لا يمكنك تعديل إرسالية معلم آخر")
        if obj.status in ("submitted", "resubmitted", "under_review"):
            return obj  # already with the administration - idempotent
        if obj.status != "returned":
            err(409, "لا يمكن إعادة إرسال إرسالية معتمدة أو مؤرشفة")
        obj.status, obj.note, obj.submitted_at = "resubmitted", data.get("note"), m.now()
        obj.version += 1
        action = "submission.resubmit"
    else:
        obj = m.Submission(id=record_id or m.uid(), school_id=ctx.school.id, teacher_user_id=ctx.user.id,
                           kind=kind, ref_id=ref_id, title=(data.get("title") or kind)[:300],
                           note=data.get("note"), status="submitted")
        db.add(obj)
        action = "submission.create"
    if kind == "lesson_plan":
        plan = db.get(m.LessonPlan, ref_id)
        plan.status = "submitted"
        plan.version += 1
    db.flush()
    audit(db, ctx.user.id, action, ctx.school.id, "submission", obj.id, {"kind": kind, "ref_id": ref_id})
    for uid in users_with_perm(db, ctx.school.id, "submissions.review"):
        notify(db, uid, "إرسالية جديدة من معلم", f"{ctx.user.full_name}: {obj.title}", ctx.school.id,
               "submission", obj.id)
    return obj


def review_submission(ctx: SchoolCtx, sub: m.Submission, action: str, comment: Optional[str]):
    db = ctx.db
    ctx.need("submissions.review")
    transitions = {
        "start_review": ({"submitted", "resubmitted"}, "under_review"),
        "approve": ({"submitted", "resubmitted", "under_review"}, "approved"),
        "return": ({"submitted", "resubmitted", "under_review"}, "returned"),
        "archive": ({"approved", "returned"}, "archived"),
    }
    if action not in transitions:
        err(422, "إجراء غير صالح")
    allowed, new = transitions[action]
    if sub.status not in allowed:
        err(409, f"لا يمكن تنفيذ هذا الإجراء على إرسالية بحالة {sub.status}")
    if action == "return" and not (comment or "").strip():
        err(422, "يرجى كتابة سبب الإعادة للمعلم")
    sub.status = new
    sub.version += 1
    db.add(m.SubmissionReview(school_id=ctx.school.id, submission_id=sub.id, reviewer_id=ctx.user.id,
                              action=action, comment=comment))
    if sub.kind == "grades" and action == "approve":
        exam = db.get(m.Exam, sub.ref_id)
        if exam:
            exam.status = "approved"
            exam.version += 1
            for mk in db.scalars(select(m.StudentMark).where(m.StudentMark.exam_id == exam.id)).all():
                mk.locked = True
                mk.version += 1
    if sub.kind == "lesson_plan" and sub.ref_id:
        plan = db.get(m.LessonPlan, sub.ref_id)
        if plan:
            plan.status = {"approved": "approved", "returned": "returned"}.get(new, plan.status)
            if comment:
                plan.admin_feedback = comment
            plan.version += 1
    audit(db, ctx.user.id, f"submission.{action}", ctx.school.id, "submission", sub.id, {"comment": comment})
    label = {"approved": "تم اعتماد إرساليتك", "returned": "أعيدت إرساليتك للتعديل",
             "under_review": "إرساليتك قيد المراجعة", "archived": "تمت أرشفة إرساليتك"}[new]
    notify(db, sub.teacher_user_id, label, f"{sub.title}" + (f" — {comment}" if comment else ""),
           ctx.school.id, "review", sub.id)
    db.flush()
    return sub


def payload_of(data: Any) -> dict:
    return data if isinstance(data, dict) else {}
