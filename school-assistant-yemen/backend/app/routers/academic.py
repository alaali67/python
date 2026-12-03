"""Attendance, examinations, marks, results, plans, timetable and the submission workflow."""
from datetime import date, timedelta
from typing import List, Optional

from fastapi import APIRouter, Depends
from pydantic import BaseModel
from sqlalchemy import func, select

from .. import models as m
from ..deps import SchoolCtx, audit, err, parse_date, school_ctx
from ..services import (EXAM_TYPES, review_submission, submit, to_dict, upsert_attendance, upsert_mark,
                        upsert_plan, Conflict)

router = APIRouter(prefix="/api/schools/{school_id}", tags=["academic"])


def _conflict_409(e: Conflict):
    err(409, f"تعارض: تم تعديل السجل بعد آخر تحميل (الإصدار الحالي {e.server_obj.version})")


# ----------------------------------------------------------------- attendance
class AttendanceRow(BaseModel):
    student_id: str
    status: str
    note: Optional[str] = None
    version: Optional[int] = None


class AttendanceIn(BaseModel):
    class_id: str
    subject_id: str
    day: str
    rows: List[AttendanceRow]


@router.post("/attendance")
def record_attendance(body: AttendanceIn, ctx: SchoolCtx = Depends(school_ctx)):
    out = []
    try:
        for r in body.rows:
            out.append(to_dict(upsert_attendance(ctx, {"class_id": body.class_id, "subject_id": body.subject_id,
                                                       "day": body.day, "student_id": r.student_id,
                                                       "status": r.status, "note": r.note},
                                                 base_version=r.version)))
    except Conflict as e:
        ctx.db.rollback()
        _conflict_409(e)
    audit(ctx.db, ctx.user.id, "attendance.record", ctx.school.id, "class", body.class_id, {"day": body.day, "n": len(out)})
    ctx.db.commit()
    return out


@router.get("/attendance")
def get_attendance(class_id: str, day: Optional[str] = None, date_from: Optional[str] = None,
                   date_to: Optional[str] = None, subject_id: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.owned(m.ClassSection, class_id, "الصف")
    if not (ctx.has("attendance.view_all") or class_id in ctx.class_ids):
        err(403, "لا تملك صلاحية عرض حضور هذا الصف")
    q = select(m.Attendance).where(m.Attendance.school_id == ctx.school.id, m.Attendance.class_id == class_id)
    if ctx.is_teacher and not ctx.has("attendance.view_all"):
        q = q.where(m.Attendance.subject_id.in_([s for c, s in ctx.assignments if c == class_id]))
    if subject_id:
        q = q.where(m.Attendance.subject_id == subject_id)
    if day:
        q = q.where(m.Attendance.day == parse_date(day))
    if date_from:
        q = q.where(m.Attendance.day >= parse_date(date_from))
    if date_to:
        q = q.where(m.Attendance.day <= parse_date(date_to))
    return [to_dict(a) for a in ctx.db.scalars(q.order_by(m.Attendance.day))]


@router.get("/attendance/summary")
def attendance_summary(period: str = "monthly", ref: Optional[str] = None, class_id: Optional[str] = None,
                       ctx: SchoolCtx = Depends(school_ctx)):
    """period: daily|weekly|monthly|semester|annual (semester=~5 months, annual=12 months back from ref)."""
    ctx.need("attendance.view_all", "reports.view")
    end = parse_date(ref) or date.today()
    span = {"daily": 0, "weekly": 6, "monthly": 30, "semester": 150, "annual": 365}.get(period)
    if span is None:
        err(422, "فترة غير صالحة")
    start = end - timedelta(days=span)
    q = select(m.Attendance.student_id, m.Attendance.status, func.count()).where(
        m.Attendance.school_id == ctx.school.id, m.Attendance.day >= start, m.Attendance.day <= end)
    if class_id:
        q = q.where(m.Attendance.class_id == class_id)
    per = {}
    for sid, st, n in ctx.db.execute(q.group_by(m.Attendance.student_id, m.Attendance.status)):
        per.setdefault(sid, {})[st] = n
    names = {s.id: s.full_name for s in ctx.db.scalars(select(m.Student).where(m.Student.id.in_(list(per) or ["-"])))}
    return {"from": start.isoformat(), "to": end.isoformat(),
            "students": [{"student_id": k, "name": names.get(k), **v} for k, v in per.items()]}


class TeacherAttIn(BaseModel):
    teacher_user_id: str
    day: str
    status: str
    note: Optional[str] = None


@router.post("/teacher-attendance")
def teacher_attendance(body: TeacherAttIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("teacher_attendance.manage")
    if body.status not in ("present", "absent", "late", "permitted", "excused", "unexcused"):
        err(422, "حالة غير صالحة")
    mem = ctx.db.scalar(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == body.teacher_user_id,
                                                             m.UserSchoolMembership.school_id == ctx.school.id))
    if not mem:
        err(404, "المعلم ليس من هذه المدرسة")
    d = parse_date(body.day)
    row = ctx.db.scalar(select(m.TeacherAttendance).where(m.TeacherAttendance.school_id == ctx.school.id,
                        m.TeacherAttendance.teacher_user_id == body.teacher_user_id, m.TeacherAttendance.day == d))
    if not row:
        row = m.TeacherAttendance(school_id=ctx.school.id, teacher_user_id=body.teacher_user_id, day=d,
                                  status=body.status, recorded_by=ctx.user.id)
        ctx.db.add(row)
    else:
        row.status, row.version = body.status, row.version + 1
    row.note = body.note
    ctx.db.commit()
    return to_dict(row)


@router.get("/teacher-attendance")
def list_teacher_attendance(date_from: Optional[str] = None, date_to: Optional[str] = None,
                            ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.TeacherAttendance).where(m.TeacherAttendance.school_id == ctx.school.id)
    if not ctx.has("teacher_attendance.manage"):
        q = q.where(m.TeacherAttendance.teacher_user_id == ctx.user.id)  # own record only
    if date_from:
        q = q.where(m.TeacherAttendance.day >= parse_date(date_from))
    if date_to:
        q = q.where(m.TeacherAttendance.day <= parse_date(date_to))
    return [to_dict(r) for r in ctx.db.scalars(q)]


# ----------------------------------------------------------------- exams & marks
class ExamIn(BaseModel):
    class_id: str
    subject_id: str
    name: str
    exam_type: str
    max_mark: float
    exam_date: Optional[str] = None
    term_id: Optional[str] = None


@router.post("/exams")
def create_exam(body: ExamIn, ctx: SchoolCtx = Depends(school_ctx)):
    c = ctx.owned(m.ClassSection, body.class_id, "الصف")
    ctx.owned(m.Subject, body.subject_id, "المادة")
    if body.term_id:
        ctx.owned(m.AcademicTerm, body.term_id, "الفصل")
    if not (ctx.has("exams.manage") or (ctx.has("marks.enter") and (c.id, body.subject_id) in ctx.assignments)):
        err(403, "لا تملك صلاحية إنشاء اختبار لهذه المادة")
    if body.exam_type not in EXAM_TYPES:
        err(422, "نوع الاختبار غير صالح")
    if not 0 < body.max_mark <= 1000:
        err(422, "الدرجة العظمى غير صالحة")
    e = m.Exam(school_id=ctx.school.id, year_id=c.year_id, class_id=c.id, subject_id=body.subject_id,
               term_id=body.term_id, name=body.name, exam_type=body.exam_type, max_mark=body.max_mark,
               exam_date=parse_date(body.exam_date), created_by=ctx.user.id)
    ctx.db.add(e)
    audit(ctx.db, ctx.user.id, "exam.create", ctx.school.id, "exam", e.id)
    ctx.db.commit()
    return to_dict(e)


@router.get("/exams")
def list_exams(class_id: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.Exam).where(m.Exam.school_id == ctx.school.id)
    if class_id:
        q = q.where(m.Exam.class_id == class_id)
    rows = ctx.db.scalars(q.order_by(m.Exam.created_at.desc())).all()
    if not (ctx.has("exams.manage") or ctx.has("marks.view_all")):
        rows = [e for e in rows if (e.class_id, e.subject_id) in ctx.assignments]
    return [to_dict(e) for e in rows]


@router.get("/exams/{exam_id}/marks")
def exam_marks(exam_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    e = ctx.owned(m.Exam, exam_id, "الاختبار")
    if not (ctx.has("marks.view_all") or (e.class_id, e.subject_id) in ctx.assignments):
        err(403, "لا تملك صلاحية عرض هذه الدرجات")
    students = ctx.db.execute(select(m.Student).join(m.StudentEnrollment, m.StudentEnrollment.student_id == m.Student.id)
                              .where(m.StudentEnrollment.class_id == e.class_id, m.StudentEnrollment.status == "active")
                              .order_by(m.Student.full_name)).scalars().all()
    marks = {x.student_id: x for x in ctx.db.scalars(select(m.StudentMark).where(m.StudentMark.exam_id == e.id))}
    rows = []
    for s in students:
        mk = marks.get(s.id)
        rows.append({"student_id": s.id, "student_no": s.student_no, "name": s.full_name,
                     "mark": mk.mark if mk else None, "mark_status": mk.mark_status if mk else "missing",
                     "version": mk.version if mk else None, "locked": mk.locked if mk else False,
                     "id": mk.id if mk else None})
    missing = sum(1 for r in rows if r["mark"] is None and r["mark_status"] in ("missing",))
    return {"exam": to_dict(e), "rows": rows, "incomplete": missing > 0, "missing_count": missing}


class MarkRow(BaseModel):
    student_id: str
    mark: Optional[float] = None
    mark_status: str = "entered"
    version: Optional[int] = None


class MarksIn(BaseModel):
    rows: List[MarkRow]
    reason: Optional[str] = None


@router.post("/exams/{exam_id}/marks")
def save_marks(exam_id: str, body: MarksIn, ctx: SchoolCtx = Depends(school_ctx)):
    out = []
    try:
        for r in body.rows:
            out.append(to_dict(upsert_mark(ctx, {"exam_id": exam_id, **r.model_dump()}, base_version=r.version,
                                           reason=body.reason)))
    except Conflict as e:
        ctx.db.rollback()
        _conflict_409(e)
    audit(ctx.db, ctx.user.id, "marks.save", ctx.school.id, "exam", exam_id, {"n": len(out)})
    ctx.db.commit()
    return out


@router.post("/exams/{exam_id}/reopen")
def reopen_exam(exam_id: str, reason: str, ctx: SchoolCtx = Depends(school_ctx)):
    """Approved marks are never silently overwritten: an authorized, audited reopen is required."""
    ctx.need("results.approve")
    e = ctx.owned(m.Exam, exam_id, "الاختبار")
    if not reason.strip():
        err(422, "سبب إعادة الفتح مطلوب")
    e.status, e.version = "open", e.version + 1
    for mk in ctx.db.scalars(select(m.StudentMark).where(m.StudentMark.exam_id == e.id)):
        mk.locked, mk.version = False, mk.version + 1
    audit(ctx.db, ctx.user.id, "exam.reopen", ctx.school.id, "exam", e.id, {"reason": reason})
    ctx.db.commit()
    return to_dict(e)


@router.get("/marks/{mark_id}/history")
def mark_history(mark_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    mk = ctx.owned(m.StudentMark, mark_id, "الدرجة")
    e = ctx.db.get(m.Exam, mk.exam_id)
    if not (ctx.has("marks.view_all") or (e.class_id, e.subject_id) in ctx.assignments):
        err(403, "غير مصرح")
    return [to_dict(h) for h in ctx.db.scalars(select(m.MarkHistory).where(m.MarkHistory.mark_id == mk.id)
                                                .order_by(m.MarkHistory.changed_at))]


# ----------------------------------------------------------------- results
def _active_config(ctx: SchoolCtx) -> m.GradingConfiguration:
    g = ctx.db.scalar(select(m.GradingConfiguration).where(m.GradingConfiguration.school_id == ctx.school.id,
                                                           m.GradingConfiguration.is_active.is_(True)))
    if not g:
        err(422, "لا يوجد إعداد درجات فعّال للمدرسة")
    return g


def compute_student(ctx: SchoolCtx, cfg: m.GradingConfiguration, class_id: str, student_id: str, subject_ids):
    details, total, max_total, incomplete, failed = {}, 0.0, 0.0, False, False
    weights = {k: float(v) for k, v in (cfg.weights or {}).items() if float(v) > 0}
    wsum = sum(weights.values())
    for sub_id in subject_ids:
        exams = ctx.db.scalars(select(m.Exam).where(m.Exam.class_id == class_id, m.Exam.subject_id == sub_id)).all()
        score, sub_incomplete, missing_types = 0.0, False, []
        for etype, w in weights.items():
            ex = [e for e in exams if e.exam_type == etype]
            if not ex:
                missing_types.append(etype)
                sub_incomplete = True
                continue
            ratios = []
            for e in ex:
                mk = ctx.db.scalar(select(m.StudentMark).where(m.StudentMark.exam_id == e.id, m.StudentMark.student_id == student_id))
                if mk is None or (mk.mark is None and mk.mark_status == "missing"):
                    sub_incomplete = True
                    continue
                if mk.mark is None:  # absent / excused
                    if mk.mark_status == "absent" and cfg.absent_counts_as_zero:
                        ratios.append(0.0)
                    else:
                        sub_incomplete = True
                    continue
                ratios.append(mk.mark / e.max_mark)
            if ratios:
                score += sum(ratios) / len(ratios) * w
        pct = (score / wsum * 100) if wsum else None
        details[sub_id] = {"score": round(score, 2), "max": wsum, "percent": round(pct, 2) if pct is not None else None,
                           "incomplete": sub_incomplete, "missing_types": missing_types}
        incomplete |= sub_incomplete
        if pct is not None and pct < cfg.pass_percent:
            failed = True
        total += score
        max_total += wsum
    pct = round(total / max_total * 100, 2) if max_total else None
    result = "incomplete" if incomplete else ("fail" if failed else "pass")
    return details, round(total, 2), max_total, pct, result


@router.post("/results/compute")
def compute_results(class_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("results.manage", "results.approve")
    c = ctx.owned(m.ClassSection, class_id, "الصف")
    cfg = _active_config(ctx)
    subject_ids = sorted({a.subject_id for a in ctx.db.scalars(select(m.TeacherAssignment).where(
        m.TeacherAssignment.class_id == c.id, m.TeacherAssignment.active.is_(True)))} |
                         {e.subject_id for e in ctx.db.scalars(select(m.Exam).where(m.Exam.class_id == c.id))})
    students = ctx.db.scalars(select(m.StudentEnrollment.student_id).where(
        m.StudentEnrollment.class_id == c.id, m.StudentEnrollment.status == "active")).all()
    out, skipped = [], 0
    for sid in students:
        fr = ctx.db.scalar(select(m.FinalResult).where(m.FinalResult.year_id == c.year_id, m.FinalResult.student_id == sid))
        if fr and fr.status in ("approved", "published"):
            skipped += 1  # approved results are never silently overwritten
            out.append(to_dict(fr))
            continue
        details, total, max_total, pct, result = compute_student(ctx, cfg, c.id, sid, subject_ids)
        if not fr:
            fr = m.FinalResult(school_id=ctx.school.id, year_id=c.year_id, class_id=c.id, student_id=sid,
                               config_id=cfg.id, result=result)
            ctx.db.add(fr)
        else:
            fr.version += 1
        fr.details, fr.total, fr.max_total, fr.percentage, fr.result, fr.config_id = details, total, max_total, pct, result, cfg.id
        ctx.db.flush()
        out.append(to_dict(fr))
    audit(ctx.db, ctx.user.id, "results.compute", ctx.school.id, "class", c.id, {"skipped_approved": skipped})
    ctx.db.commit()
    return {"config": to_dict(cfg), "official_template": cfg.officially_approved, "skipped_approved": skipped,
            "results": out}


@router.get("/results")
def list_results(class_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("results.manage", "results.approve", "reports.view")
    c = ctx.owned(m.ClassSection, class_id, "الصف")
    rows = ctx.db.execute(select(m.FinalResult, m.Student).join(m.Student, m.Student.id == m.FinalResult.student_id)
                          .where(m.FinalResult.class_id == c.id).order_by(m.FinalResult.percentage.desc())).all()
    subjects = {s.id: s.name for s in ctx.db.scalars(select(m.Subject).where(m.Subject.school_id == ctx.school.id))}
    return {"subjects": subjects,
            "rows": [{**to_dict(r), "student_name": s.full_name, "student_no": s.student_no} for r, s in rows]}


@router.post("/results/approve")
def approve_results(class_id: str, publish: bool = False, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("results.approve")
    c = ctx.owned(m.ClassSection, class_id, "الصف")
    cfg = _active_config(ctx)
    if not cfg.officially_approved:
        err(422, "لا يمكن اعتماد النتائج بقالب درجات غير معتمد رسميًا. اعتمد قالب المدرسة أولًا")
    rows = ctx.db.scalars(select(m.FinalResult).where(m.FinalResult.class_id == c.id)).all()
    if any(r.result == "incomplete" for r in rows):
        err(422, "توجد نتائج غير مكتملة (درجات ناقصة). أكمل الدرجات قبل الاعتماد")
    for r in rows:
        r.status, r.approved_by, r.version = ("published" if publish else "approved"), ctx.user.id, r.version + 1
    audit(ctx.db, ctx.user.id, "results.approve", ctx.school.id, "class", c.id, {"publish": publish, "n": len(rows)})
    ctx.db.commit()
    return {"approved": len(rows)}


# ----------------------------------------------------------------- plans
class PlanIn(BaseModel):
    id: Optional[str] = None
    plan_type: str
    title: str
    subject_id: Optional[str] = None
    class_id: Optional[str] = None
    plan_date: Optional[str] = None
    content: dict = {}
    version: Optional[int] = None


@router.get("/plans")
def list_plans(teacher_user_id: Optional[str] = None, status: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.LessonPlan).where(m.LessonPlan.school_id == ctx.school.id)
    if ctx.has("plans.review"):
        # reviewers see submitted work of all teachers, never other teachers' private drafts
        q = q.where((m.LessonPlan.status != "draft") | (m.LessonPlan.teacher_user_id == ctx.user.id))
        if teacher_user_id:
            q = q.where(m.LessonPlan.teacher_user_id == teacher_user_id)
    else:
        q = q.where(m.LessonPlan.teacher_user_id == ctx.user.id)  # a teacher only ever sees own plans
    if status:
        q = q.where(m.LessonPlan.status == status)
    return [to_dict(p) for p in ctx.db.scalars(q.order_by(m.LessonPlan.updated_at.desc()))]


@router.post("/plans")
def save_plan(body: PlanIn, ctx: SchoolCtx = Depends(school_ctx)):
    try:
        p = upsert_plan(ctx, body.model_dump(), base_version=body.version, record_id=body.id)
    except Conflict as e:
        ctx.db.rollback()
        _conflict_409(e)
    ctx.db.commit()
    return to_dict(p)


# ----------------------------------------------------------------- timetable
class SlotIn(BaseModel):
    class_id: str
    subject_id: str
    teacher_user_id: str
    weekday: int
    period: int
    room: Optional[str] = None


def _slot_conflicts(ctx: SchoolCtx, body: SlotIn, exclude_id: Optional[str] = None):
    q = select(m.TimetableEntry).where(m.TimetableEntry.school_id == ctx.school.id,
                                       m.TimetableEntry.weekday == body.weekday, m.TimetableEntry.period == body.period)
    problems = []
    for e in ctx.db.scalars(q):
        if e.id == exclude_id:
            continue
        if e.class_id == body.class_id:
            problems.append("الصف لديه حصة أخرى في هذا الوقت")
        if e.teacher_user_id == body.teacher_user_id:
            problems.append("المعلم لديه حصة أخرى في هذا الوقت")
        if body.room and e.room == body.room:
            problems.append("القاعة مشغولة في هذا الوقت")
    return problems


@router.post("/timetable")
def add_slot(body: SlotIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("timetable.manage")
    ctx.owned(m.ClassSection, body.class_id, "الصف")
    ctx.owned(m.Subject, body.subject_id, "المادة")
    if not (0 <= body.weekday <= 6 and 1 <= body.period <= 12):
        err(422, "اليوم أو الحصة غير صالحة")
    problems = _slot_conflicts(ctx, body)
    if problems:
        err(409, "؛ ".join(problems))
    e = m.TimetableEntry(school_id=ctx.school.id, **body.model_dump())
    ctx.db.add(e)
    ctx.db.commit()
    return to_dict(e)


@router.delete("/timetable/{entry_id}")
def delete_slot(entry_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("timetable.manage")
    e = ctx.owned(m.TimetableEntry, entry_id, "الحصة")
    ctx.db.delete(e)
    ctx.db.commit()
    return {"ok": True}


@router.get("/timetable")
def get_timetable(class_id: Optional[str] = None, teacher_user_id: Optional[str] = None,
                  ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.TimetableEntry).where(m.TimetableEntry.school_id == ctx.school.id)
    if ctx.is_teacher and not ctx.has("timetable.manage"):
        q = q.where((m.TimetableEntry.teacher_user_id == ctx.user.id) | (m.TimetableEntry.class_id.in_(ctx.class_ids or {"-"})))
    if class_id:
        q = q.where(m.TimetableEntry.class_id == class_id)
    if teacher_user_id:
        q = q.where(m.TimetableEntry.teacher_user_id == teacher_user_id)
    return [to_dict(e) for e in ctx.db.scalars(q.order_by(m.TimetableEntry.weekday, m.TimetableEntry.period))]


# ----------------------------------------------------------------- submissions
class SubmissionIn(BaseModel):
    id: Optional[str] = None
    kind: str
    ref_id: Optional[str] = None
    title: str
    note: Optional[str] = None


@router.post("/submissions")
def create_submission(body: SubmissionIn, ctx: SchoolCtx = Depends(school_ctx)):
    s = submit(ctx, body.model_dump(), record_id=body.id)
    ctx.db.commit()
    return to_dict(s)


@router.get("/submissions")
def list_submissions(status: Optional[str] = None, ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.Submission, m.User.full_name).join(m.User, m.User.id == m.Submission.teacher_user_id).where(
        m.Submission.school_id == ctx.school.id)
    if not ctx.has("submissions.review"):
        q = q.where(m.Submission.teacher_user_id == ctx.user.id)
    if status:
        q = q.where(m.Submission.status == status)
    return [{**to_dict(s), "teacher_name": n} for s, n in ctx.db.execute(q.order_by(m.Submission.updated_at.desc()))]


@router.get("/submissions/{submission_id}")
def get_submission(submission_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    s = ctx.owned(m.Submission, submission_id, "الإرسالية")
    if not ctx.has("submissions.review") and s.teacher_user_id != ctx.user.id:
        err(403, "لا يمكنك الاطلاع على إرسالية معلم آخر")
    out = to_dict(s)
    out["reviews"] = [to_dict(r) for r in ctx.db.scalars(select(m.SubmissionReview).where(
        m.SubmissionReview.submission_id == s.id).order_by(m.SubmissionReview.created_at))]
    if s.kind == "grades" and s.ref_id:
        out["content"] = exam_marks(s.ref_id, ctx)
    elif s.kind == "lesson_plan" and s.ref_id:
        p = ctx.db.get(m.LessonPlan, s.ref_id)
        out["content"] = to_dict(p) if p else None
    return out


class ReviewIn(BaseModel):
    action: str
    comment: Optional[str] = None


@router.post("/submissions/{submission_id}/review")
def review(submission_id: str, body: ReviewIn, ctx: SchoolCtx = Depends(school_ctx)):
    s = ctx.owned(m.Submission, submission_id, "الإرسالية")
    review_submission(ctx, s, body.action, body.comment)
    ctx.db.commit()
    return to_dict(s)
