"""School workspace: profile, settings, users, structure, students, teachers, assignments, devices, audit."""
import csv
import io
from datetime import timedelta
from typing import List, Optional

from fastapi import APIRouter, Depends, File, Request, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel
from sqlalchemy import func, or_, select

from .. import models as m
from ..config import settings
from ..deps import SchoolCtx, audit, err, parse_date, role_permissions, school_ctx
from ..security import PERMISSIONS, ROLES, hash_code, new_activation_code
from ..services import to_dict
from .platform import create_pending_user

router = APIRouter(prefix="/api/schools/{school_id}", tags=["school"])


# ----------------------------------------------------------------- profile & settings
@router.get("")
def school_profile(ctx: SchoolCtx = Depends(school_ctx)):
    d = to_dict(ctx.school)
    d["my_role"] = ctx.role
    d["my_permissions"] = sorted(ctx.perms)
    d["settings"] = {s.key: s.value for s in ctx.db.scalars(select(m.SchoolSetting).where(
        m.SchoolSetting.school_id == ctx.school.id))}
    return d


class ProfileIn(BaseModel):
    name: Optional[str] = None
    name_en: Optional[str] = None
    district: Optional[str] = None
    address: Optional[str] = None
    phone: Optional[str] = None


@router.patch("")
def update_profile(body: ProfileIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("school.manage")
    for k, v in body.model_dump(exclude_none=True).items():
        setattr(ctx.school, k, v)
    audit(ctx.db, ctx.user.id, "school.profile_update", ctx.school.id, "school", ctx.school.id)
    ctx.db.commit()
    return to_dict(ctx.school)


@router.put("/settings/{key}")
def put_setting(key: str, value: dict, ctx: SchoolCtx = Depends(school_ctx)):
    """e.g. report_header {title, subtitle, signatures:[...]}, date_display {calendar: 'hijri'|'gregorian'}"""
    ctx.need("school.manage")
    s = ctx.db.scalar(select(m.SchoolSetting).where(m.SchoolSetting.school_id == ctx.school.id, m.SchoolSetting.key == key))
    if not s:
        s = m.SchoolSetting(school_id=ctx.school.id, key=key)
        ctx.db.add(s)
    s.value = value
    ctx.db.commit()
    return {"key": key, "value": value}


@router.post("/logo")
async def upload_logo(file: UploadFile = File(...), ctx: SchoolCtx = Depends(school_ctx)):
    import os
    ctx.need("school.manage")
    if file.content_type not in ("image/png", "image/jpeg"):
        err(422, "الشعار يجب أن يكون PNG أو JPEG")
    data = await file.read()
    if len(data) > 2 * 1024 * 1024:
        err(422, "حجم الشعار كبير (الحد 2MB)")
    os.makedirs(os.path.join(settings.storage_dir, "logos"), exist_ok=True)
    path = os.path.join(settings.storage_dir, "logos", f"{ctx.school.id}.{'png' if 'png' in file.content_type else 'jpg'}")
    with open(path, "wb") as f:
        f.write(data)
    ctx.school.logo_path = path
    ctx.db.commit()
    return {"ok": True}


@router.get("/logo")
def get_logo(ctx: SchoolCtx = Depends(school_ctx)):
    if not ctx.school.logo_path:
        err(404, "لا يوجد شعار")
    return FileResponse(ctx.school.logo_path)


# ----------------------------------------------------------------- dashboard
@router.get("/dashboard")
def dashboard(ctx: SchoolCtx = Depends(school_ctx)):
    db, sid = ctx.db, ctx.school.id
    from datetime import date
    today = date.today()
    cnt = lambda q: db.scalar(q) or 0  # noqa: E731
    out = {"role": ctx.role, "is_demo": ctx.school.is_demo}
    if ctx.is_teacher:
        out.update({
            "my_classes": len(ctx.class_ids), "my_assignments": len(ctx.assignments),
            "my_students": len(ctx.visible_student_ids() or []),
            "my_pending_submissions": cnt(select(func.count()).select_from(m.Submission).where(
                m.Submission.school_id == sid, m.Submission.teacher_user_id == ctx.user.id,
                m.Submission.status.in_(["submitted", "resubmitted", "under_review"]))),
            "my_returned": cnt(select(func.count()).select_from(m.Submission).where(
                m.Submission.school_id == sid, m.Submission.teacher_user_id == ctx.user.id,
                m.Submission.status == "returned")),
        })
        return out
    out.update({
        "students": cnt(select(func.count()).select_from(m.Student).where(m.Student.school_id == sid, m.Student.status == "active")),
        "teachers": cnt(select(func.count()).select_from(m.UserSchoolMembership).where(
            m.UserSchoolMembership.school_id == sid, m.UserSchoolMembership.role_code == "teacher")),
        "classes": cnt(select(func.count()).select_from(m.ClassSection).where(m.ClassSection.school_id == sid)),
        "pending_submissions": cnt(select(func.count()).select_from(m.Submission).where(
            m.Submission.school_id == sid, m.Submission.status.in_(["submitted", "resubmitted", "under_review"]))),
        "open_conflicts": cnt(select(func.count()).select_from(m.ConflictLog).where(
            m.ConflictLog.school_id == sid, m.ConflictLog.status == "open")),
        "open_exams": cnt(select(func.count()).select_from(m.Exam).where(m.Exam.school_id == sid, m.Exam.status == "open")),
        "attendance_today": {r[0]: r[1] for r in db.execute(select(m.Attendance.status, func.count()).where(
            m.Attendance.school_id == sid, m.Attendance.day == today).group_by(m.Attendance.status))},
        "recent_activity": [to_dict(a) for a in db.scalars(select(m.AuditLog).where(m.AuditLog.school_id == sid)
                                                           .order_by(m.AuditLog.created_at.desc()).limit(10))],
        "last_sync": [to_dict(s) for s in db.scalars(
            select(m.SyncLog).join(m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.SyncLog.user_id)
            .where(m.UserSchoolMembership.school_id == sid).order_by(m.SyncLog.created_at.desc()).limit(10))],
    })
    return out


# ----------------------------------------------------------------- users & permissions
class StaffIn(BaseModel):
    username: str
    full_name: str
    role: str
    email: Optional[str] = None
    phone: Optional[str] = None
    employee_no: Optional[str] = None
    qualification: Optional[str] = None
    specialization: Optional[str] = None


@router.get("/users")
def list_users(ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage", "submissions.review", "timetable.manage", "messages.send")
    rows = ctx.db.execute(select(m.User, m.UserSchoolMembership).join(
        m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.User.id).where(
        m.UserSchoolMembership.school_id == ctx.school.id)).all()
    full = ctx.has("users.manage")
    out = []
    for u, mem in rows:
        d = {"id": u.id, "full_name": u.full_name, "role": mem.role_code}
        if full:
            d.update({"username": u.username, "status": u.status, "membership_status": mem.status,
                      "email": u.email, "phone": u.phone,
                      "last_login_at": u.last_login_at.isoformat() if u.last_login_at else None})
            t = ctx.db.scalar(select(m.Teacher).where(m.Teacher.school_id == ctx.school.id, m.Teacher.user_id == u.id))
            if t:
                d["teacher"] = to_dict(t)
        out.append(d)
    return out


@router.post("/users")
def create_staff(body: StaffIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage")
    if body.role not in ROLES:
        err(422, "دور غير صالح")
    if body.role == "principal" and ctx.role != "principal":
        err(403, "فقط مدير المدرسة يمكنه إنشاء مدير آخر")
    u, code = create_pending_user(ctx.db, body.username, body.full_name, body.email, body.phone)
    ctx.db.add(m.UserSchoolMembership(user_id=u.id, school_id=ctx.school.id, role_code=body.role))
    if body.role == "teacher":
        ctx.db.add(m.Teacher(school_id=ctx.school.id, user_id=u.id, employee_no=body.employee_no,
                             qualification=body.qualification, specialization=body.specialization))
    audit(ctx.db, ctx.user.id, "user.create", ctx.school.id, "user", u.id, {"role": body.role})
    ctx.db.commit()
    return {"user": to_dict(u), "activation_code": code,
            "note": "سلّم رمز التفعيل للموظف. لا تُعرض كلمات المرور للإدارة أبدًا."}


def _member(ctx: SchoolCtx, user_id: str):
    mem = ctx.db.scalar(select(m.UserSchoolMembership).where(m.UserSchoolMembership.user_id == user_id,
                                                             m.UserSchoolMembership.school_id == ctx.school.id))
    if not mem:
        err(404, "المستخدم ليس من هذه المدرسة")
    return mem


@router.post("/users/{user_id}/reset")
def reset_credentials(user_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    """Issues a new one-time activation code. Existing passwords are never revealed."""
    ctx.need("users.manage")
    _member(ctx, user_id)
    u = ctx.db.get(m.User, user_id)
    if u.is_super:
        err(403, "لا يمكن إعادة تعيين حساب مدير النظام من هنا")
    code = new_activation_code()
    u.activation_code_hash = hash_code(code)
    u.activation_expires = m.now() + timedelta(hours=settings.activation_code_hours)
    u.password_hash = None
    u.status = "pending"
    u.token_version += 1
    audit(ctx.db, ctx.user.id, "user.reset_credentials", ctx.school.id, "user", u.id)
    ctx.db.commit()
    return {"activation_code": code}


class MemberPatch(BaseModel):
    role: Optional[str] = None
    status: Optional[str] = None  # active|suspended (membership of this school)


@router.patch("/users/{user_id}")
def patch_member(user_id: str, body: MemberPatch, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage")
    mem = _member(ctx, user_id)
    if user_id == ctx.user.id:
        err(422, "لا يمكنك تعديل دورك أو إيقاف نفسك")
    if body.role:
        if body.role not in ROLES:
            err(422, "دور غير صالح")
        mem.role_code = body.role
    if body.status:
        if body.status not in ("active", "suspended"):
            err(422, "حالة غير صالحة")
        mem.status = body.status
    u = ctx.db.get(m.User, user_id)
    u.token_version += 1  # force fresh permissions
    audit(ctx.db, ctx.user.id, "user.membership_update", ctx.school.id, "user", user_id, body.model_dump(exclude_none=True))
    ctx.db.commit()
    return {"ok": True}


@router.get("/permissions")
def permission_matrix(ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage")
    return {"roles": {k: {"ar": v[0], "en": v[1]} for k, v in ROLES.items()}, "permissions": PERMISSIONS,
            "matrix": {r: sorted(role_permissions(ctx.db, ctx.school.id, r)) for r in ROLES}}


class PermToggle(BaseModel):
    role: str
    permission: str
    allowed: bool


@router.put("/permissions")
def set_permission(body: PermToggle, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage")
    if body.role not in ROLES or body.permission not in PERMISSIONS:
        err(422, "دور أو صلاحية غير معروفة")
    if body.role == "principal" and body.permission == "users.manage" and not body.allowed:
        err(422, "لا يمكن سحب إدارة المستخدمين من المدير")
    rp = ctx.db.scalar(select(m.RolePermission).where(m.RolePermission.school_id == ctx.school.id,
                       m.RolePermission.role_code == body.role, m.RolePermission.permission_code == body.permission))
    if not rp:
        rp = m.RolePermission(school_id=ctx.school.id, role_code=body.role, permission_code=body.permission)
        ctx.db.add(rp)
    rp.allowed = body.allowed
    audit(ctx.db, ctx.user.id, "permission.update", ctx.school.id, "role", body.role, body.model_dump())
    ctx.db.commit()
    return {"ok": True}


# ----------------------------------------------------------------- academic structure
@router.get("/structure")
def structure(ctx: SchoolCtx = Depends(school_ctx)):
    db, sid = ctx.db, ctx.school.id
    q = lambda mdl: [to_dict(x) for x in db.scalars(select(mdl).where(mdl.school_id == sid))]  # noqa: E731
    classes = q(m.ClassSection)
    subjects = q(m.Subject)
    if ctx.is_teacher:
        classes = [c for c in classes if c["id"] in ctx.class_ids]
        my_subj = {s for _, s in ctx.assignments}
        subjects = [s for s in subjects if s["id"] in my_subj]
    return {"years": q(m.AcademicYear), "terms": q(m.AcademicTerm), "stages": q(m.Stage),
            "grades": q(m.GradeLevel), "classes": classes, "subjects": subjects,
            "grading_configs": q(m.GradingConfiguration)}


class YearIn(BaseModel):
    name: str
    start_date: Optional[str] = None
    end_date: Optional[str] = None
    is_current: bool = False


@router.post("/years")
def create_year(body: YearIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    if body.is_current:
        for y in ctx.db.scalars(select(m.AcademicYear).where(m.AcademicYear.school_id == ctx.school.id)):
            y.is_current = False
    y = m.AcademicYear(school_id=ctx.school.id, name=body.name, start_date=parse_date(body.start_date),
                       end_date=parse_date(body.end_date), is_current=body.is_current)
    ctx.db.add(y)
    ctx.db.commit()
    return to_dict(y)


class TermIn(BaseModel):
    year_id: str
    name: str
    order: int = 1


@router.post("/terms")
def create_term(body: TermIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    ctx.owned(m.AcademicYear, body.year_id, "العام")
    t = m.AcademicTerm(school_id=ctx.school.id, **body.model_dump())
    ctx.db.add(t)
    ctx.db.commit()
    return to_dict(t)


class ClassIn(BaseModel):
    grade_id: str
    year_id: str
    section: str = "أ"
    name: Optional[str] = None
    room: Optional[str] = None


@router.post("/classes")
def create_class(body: ClassIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    g = ctx.owned(m.GradeLevel, body.grade_id, "الصف")
    ctx.owned(m.AcademicYear, body.year_id, "العام")
    c = m.ClassSection(school_id=ctx.school.id, grade_id=g.id, year_id=body.year_id, section=body.section,
                       name=body.name or f"{g.name} - {body.section}", room=body.room)
    ctx.db.add(c)
    ctx.db.commit()
    return to_dict(c)


class SubjectIn(BaseModel):
    name: str
    code: Optional[str] = None


@router.post("/subjects")
def create_subject(body: SubjectIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    if ctx.db.scalar(select(m.Subject).where(m.Subject.school_id == ctx.school.id, m.Subject.name == body.name.strip())):
        err(409, "المادة موجودة مسبقًا")
    s = m.Subject(school_id=ctx.school.id, name=body.name.strip(), code=body.code)
    ctx.db.add(s)
    ctx.db.commit()
    return to_dict(s)


class GradingIn(BaseModel):
    name: str
    weights: dict
    pass_percent: float = 50
    absent_counts_as_zero: bool = False
    officially_approved: bool = False


@router.post("/grading-configs")
def create_grading(body: GradingIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("results.approve")
    if not body.weights or any((not isinstance(v, (int, float))) or v < 0 for v in body.weights.values()):
        err(422, "الأوزان غير صالحة")
    if not 0 < body.pass_percent <= 100:
        err(422, "نسبة النجاح غير صالحة")
    for g in ctx.db.scalars(select(m.GradingConfiguration).where(m.GradingConfiguration.school_id == ctx.school.id)):
        g.is_active = False
    g = m.GradingConfiguration(school_id=ctx.school.id, **body.model_dump(), is_active=True)
    ctx.db.add(g)
    audit(ctx.db, ctx.user.id, "grading.create", ctx.school.id, "grading", g.id, body.model_dump())
    ctx.db.commit()
    return to_dict(g)


# ----------------------------------------------------------------- assignments
class AssignmentIn(BaseModel):
    teacher_user_id: str
    class_id: str
    subject_id: str


@router.get("/assignments")
def list_assignments(ctx: SchoolCtx = Depends(school_ctx)):
    q = select(m.TeacherAssignment).where(m.TeacherAssignment.school_id == ctx.school.id)
    if not ctx.has("structure.manage"):
        q = q.where(m.TeacherAssignment.teacher_user_id == ctx.user.id)
    return [to_dict(a) for a in ctx.db.scalars(q)]


@router.post("/assignments")
def create_assignment(body: AssignmentIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    mem = _member(ctx, body.teacher_user_id)
    if mem.role_code != "teacher":
        err(422, "المستخدم ليس معلمًا")
    ctx.owned(m.ClassSection, body.class_id, "الصف")
    ctx.owned(m.Subject, body.subject_id, "المادة")
    a = ctx.db.scalar(select(m.TeacherAssignment).where(
        m.TeacherAssignment.teacher_user_id == body.teacher_user_id, m.TeacherAssignment.class_id == body.class_id,
        m.TeacherAssignment.subject_id == body.subject_id))
    if a:
        a.active = True
        a.version += 1
    else:
        a = m.TeacherAssignment(school_id=ctx.school.id, **body.model_dump())
        ctx.db.add(a)
    audit(ctx.db, ctx.user.id, "assignment.create", ctx.school.id, "assignment", a.id, body.model_dump())
    ctx.db.commit()
    return to_dict(a)


@router.delete("/assignments/{assignment_id}")
def revoke_assignment(assignment_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("structure.manage")
    a = ctx.owned(m.TeacherAssignment, assignment_id, "التكليف")
    a.active = False
    a.version += 1
    audit(ctx.db, ctx.user.id, "assignment.revoke", ctx.school.id, "assignment", a.id)
    ctx.db.commit()
    return {"ok": True}


# ----------------------------------------------------------------- students
class StudentIn(BaseModel):
    student_no: str
    full_name: str
    gender: Optional[str] = None
    birth_date: Optional[str] = None
    enrollment_date: Optional[str] = None
    class_id: Optional[str] = None
    guardian_name: Optional[str] = None
    guardian_phone: Optional[str] = None
    guardian_relation: Optional[str] = None
    notes: Optional[str] = None


def _current_enrollment(ctx: SchoolCtx, student_id: str):
    return ctx.db.scalar(select(m.StudentEnrollment).where(m.StudentEnrollment.student_id == student_id,
                                                           m.StudentEnrollment.status == "active"))


def _student_out(ctx: SchoolCtx, s: m.Student, detail=False) -> dict:
    d = to_dict(s)
    e = _current_enrollment(ctx, s.id)
    d["class_id"] = e.class_id if e else None
    if detail:
        d["enrollments"] = [to_dict(x) for x in ctx.db.scalars(select(m.StudentEnrollment).where(
            m.StudentEnrollment.student_id == s.id).order_by(m.StudentEnrollment.created_at))]
        d["guardians"] = [to_dict(g) for g in ctx.db.scalars(select(m.Guardian).join(
            m.StudentGuardian, m.StudentGuardian.guardian_id == m.Guardian.id).where(m.StudentGuardian.student_id == s.id))]
    return d


@router.get("/students")
def list_students(q: Optional[str] = None, class_id: Optional[str] = None, status: Optional[str] = "active",
                  page: int = 1, size: int = 100, ctx: SchoolCtx = Depends(school_ctx)):
    visible = ctx.visible_student_ids()
    stmt = select(m.Student).where(m.Student.school_id == ctx.school.id)
    if visible is not None:
        stmt = stmt.where(m.Student.id.in_(visible or {"-"}))
    if status:
        stmt = stmt.where(m.Student.status == status)
    if q:
        stmt = stmt.where(or_(m.Student.full_name.contains(q), m.Student.student_no.contains(q)))
    if class_id:
        stmt = stmt.where(m.Student.id.in_(select(m.StudentEnrollment.student_id).where(
            m.StudentEnrollment.class_id == class_id, m.StudentEnrollment.status == "active")))
    size = max(1, min(size, 500))
    rows = ctx.db.scalars(stmt.order_by(m.Student.full_name).offset((page - 1) * size).limit(size)).all()
    return [_student_out(ctx, s) for s in rows]


@router.get("/students/{student_id}")
def get_student(student_id: str, ctx: SchoolCtx = Depends(school_ctx)):
    s = ctx.owned(m.Student, student_id, "الطالب")
    visible = ctx.visible_student_ids()
    if visible is not None and s.id not in visible:
        err(403, "لا تملك صلاحية عرض هذا الطالب")
    return _student_out(ctx, s, detail=True)


def _add_student(ctx: SchoolCtx, body: StudentIn) -> m.Student:
    db = ctx.db
    if not body.full_name.strip() or not body.student_no.strip():
        err(422, "الاسم والرقم المدرسي مطلوبان")
    if db.scalar(select(m.Student).where(m.Student.school_id == ctx.school.id, m.Student.student_no == body.student_no.strip())):
        err(409, f"الرقم المدرسي {body.student_no} مستخدم مسبقًا")
    s = m.Student(school_id=ctx.school.id, student_no=body.student_no.strip(), full_name=body.full_name.strip(),
                  gender=body.gender, birth_date=parse_date(body.birth_date),
                  enrollment_date=parse_date(body.enrollment_date), notes=body.notes)
    db.add(s)
    db.flush()
    if body.class_id:
        c = ctx.owned(m.ClassSection, body.class_id, "الصف")
        db.add(m.StudentEnrollment(school_id=ctx.school.id, student_id=s.id, class_id=c.id, year_id=c.year_id,
                                   start_date=s.enrollment_date))
    if body.guardian_name:
        g = m.Guardian(school_id=ctx.school.id, full_name=body.guardian_name, phone=body.guardian_phone,
                       relation=body.guardian_relation)
        db.add(g)
        db.flush()
        db.add(m.StudentGuardian(school_id=ctx.school.id, student_id=s.id, guardian_id=g.id))
    return s


@router.post("/students")
def create_student(body: StudentIn, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("students.manage")
    s = _add_student(ctx, body)
    audit(ctx.db, ctx.user.id, "student.create", ctx.school.id, "student", s.id)
    ctx.db.commit()
    return _student_out(ctx, s)


class StudentPatch(BaseModel):
    full_name: Optional[str] = None
    gender: Optional[str] = None
    birth_date: Optional[str] = None
    notes: Optional[str] = None
    version: Optional[int] = None


@router.patch("/students/{student_id}")
def update_student(student_id: str, body: StudentPatch, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("students.manage")
    s = ctx.owned(m.Student, student_id, "الطالب")
    if body.version is not None and body.version != s.version:
        err(409, "تم تعديل بيانات الطالب من مستخدم آخر. حدّث الصفحة ثم أعد المحاولة")
    data = body.model_dump(exclude_none=True)
    data.pop("version", None)
    if "birth_date" in data:
        data["birth_date"] = parse_date(data["birth_date"])
    for k, v in data.items():
        setattr(s, k, v)
    s.version += 1
    audit(ctx.db, ctx.user.id, "student.update", ctx.school.id, "student", s.id, list(data))
    ctx.db.commit()
    return _student_out(ctx, s)


class MoveIn(BaseModel):
    action: str  # transfer_class | promote | transfer_out | graduate | archive | reactivate
    class_id: Optional[str] = None
    note: Optional[str] = None


@router.post("/students/{student_id}/move")
def move_student(student_id: str, body: MoveIn, ctx: SchoolCtx = Depends(school_ctx)):
    """Every movement closes the current enrollment and keeps it as history."""
    ctx.need("students.manage")
    s = ctx.owned(m.Student, student_id, "الطالب")
    cur = _current_enrollment(ctx, s.id)
    from datetime import date
    if body.action in ("transfer_class", "promote"):
        c = ctx.owned(m.ClassSection, body.class_id, "الصف") if body.class_id else err(422, "اختر الصف الجديد")
        if cur:
            cur.status = "promoted" if body.action == "promote" else "closed"
            cur.end_date = date.today()
            cur.version += 1
        ctx.db.add(m.StudentEnrollment(school_id=ctx.school.id, student_id=s.id, class_id=c.id, year_id=c.year_id,
                                       start_date=date.today()))
        s.status = "active"
    elif body.action in ("transfer_out", "graduate", "archive"):
        if cur:
            cur.status = {"transfer_out": "transferred", "graduate": "graduated", "archive": "closed"}[body.action]
            cur.end_date = date.today()
        s.status = {"transfer_out": "transferred", "graduate": "graduated", "archive": "archived"}[body.action]
    elif body.action == "reactivate":
        s.status = "active"
    else:
        err(422, "إجراء غير صالح")
    s.version += 1
    audit(ctx.db, ctx.user.id, f"student.{body.action}", ctx.school.id, "student", s.id, {"note": body.note})
    ctx.db.commit()
    return _student_out(ctx, s, detail=True)


IMPORT_COLUMNS = ["student_no", "full_name", "gender", "birth_date", "class_name", "guardian_name", "guardian_phone"]
AR_HEADERS = {"الرقم المدرسي": "student_no", "الاسم": "full_name", "اسم الطالب": "full_name", "الجنس": "gender",
              "تاريخ الميلاد": "birth_date", "الصف": "class_name", "الشعبة": "class_name", "ولي الأمر": "guardian_name",
              "هاتف ولي الأمر": "guardian_phone"}


def _read_table(filename: str, raw: bytes) -> List[dict]:
    if filename.lower().endswith(".xlsx"):
        from openpyxl import load_workbook
        wb = load_workbook(io.BytesIO(raw), read_only=True, data_only=True)
        rows = list(wb.active.iter_rows(values_only=True))
    else:
        text = raw.decode("utf-8-sig", errors="replace")
        rows = list(csv.reader(io.StringIO(text)))
    if not rows:
        return []
    header = [AR_HEADERS.get(str(h).strip(), str(h).strip()) if h is not None else "" for h in rows[0]]
    return [{header[i]: ("" if v is None else str(v).strip()) for i, v in enumerate(r) if i < len(header)}
            for r in rows[1:] if any(v not in (None, "") for v in r)]


@router.post("/students/import")
async def import_students(file: UploadFile = File(...), dry_run: bool = True, ctx: SchoolCtx = Depends(school_ctx)):
    """Excel/CSV import with validation and duplicate detection. Use dry_run=true to preview."""
    ctx.need("students.manage")
    rows = _read_table(file.filename or "", await file.read())
    classes = {c.name: c for c in ctx.db.scalars(select(m.ClassSection).where(m.ClassSection.school_id == ctx.school.id))}
    existing = set(ctx.db.scalars(select(m.Student.student_no).where(m.Student.school_id == ctx.school.id)))
    seen, report, ok_rows = set(), [], []
    for i, r in enumerate(rows, start=2):
        problems = []
        no, name = r.get("student_no", ""), r.get("full_name", "")
        if not no:
            problems.append("الرقم المدرسي فارغ")
        if not name:
            problems.append("الاسم فارغ")
        if no in existing:
            problems.append("مكرر: موجود في النظام")
        if no in seen:
            problems.append("مكرر داخل الملف")
        cname = r.get("class_name")
        if cname and cname not in classes:
            problems.append(f"الصف '{cname}' غير موجود")
        seen.add(no)
        report.append({"row": i, "student_no": no, "full_name": name, "problems": problems})
        if not problems:
            ok_rows.append(r)
    created = 0
    if not dry_run:
        for r in ok_rows:
            c = classes.get(r.get("class_name") or "")
            _add_student(ctx, StudentIn(student_no=r["student_no"], full_name=r["full_name"], gender=r.get("gender") or None,
                                        birth_date=r.get("birth_date") or None, class_id=c.id if c else None,
                                        guardian_name=r.get("guardian_name") or None,
                                        guardian_phone=r.get("guardian_phone") or None))
            created += 1
        audit(ctx.db, ctx.user.id, "student.import", ctx.school.id, details={"created": created})
        ctx.db.commit()
    return {"total": len(rows), "valid": len(ok_rows), "created": created, "dry_run": dry_run, "rows": report,
            "expected_columns": IMPORT_COLUMNS}


# ----------------------------------------------------------------- teachers
class TeacherPatch(BaseModel):
    employee_no: Optional[str] = None
    qualification: Optional[str] = None
    specialization: Optional[str] = None
    hire_date: Optional[str] = None
    weekly_load: Optional[int] = None


@router.patch("/teachers/{user_id}")
def update_teacher(user_id: str, body: TeacherPatch, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("teachers.manage")
    t = ctx.db.scalar(select(m.Teacher).where(m.Teacher.school_id == ctx.school.id, m.Teacher.user_id == user_id))
    if not t:
        err(404, "المعلم غير موجود")
    data = body.model_dump(exclude_none=True)
    if "hire_date" in data:
        data["hire_date"] = parse_date(data["hire_date"])
    for k, v in data.items():
        setattr(t, k, v)
    t.version += 1
    ctx.db.commit()
    return to_dict(t)


# ----------------------------------------------------------------- devices, conflicts, audit
@router.get("/devices")
def list_devices(ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("users.manage")
    rows = ctx.db.execute(select(m.Device, m.User.full_name).join(m.User, m.User.id == m.Device.user_id).join(
        m.UserSchoolMembership, m.UserSchoolMembership.user_id == m.Device.user_id).where(
        m.UserSchoolMembership.school_id == ctx.school.id)).all()
    return [{**to_dict(d), "user_name": n} for d, n in rows]


@router.post("/devices/{device_pk}/revoke")
def revoke_device(device_pk: str, wipe: bool = True, ctx: SchoolCtx = Depends(school_ctx)):
    """Lost device: revokes tokens immediately; the local wipe executes only when the device reconnects."""
    ctx.need("users.manage")
    d = ctx.db.get(m.Device, device_pk) or err(404, "الجهاز غير موجود")
    _member(ctx, d.user_id)
    d.revoked, d.wipe_requested = True, wipe
    audit(ctx.db, ctx.user.id, "device.revoke", ctx.school.id, "device", d.id, {"wipe": wipe})
    ctx.db.commit()
    return {"ok": True, "note": "لن يتلقى الجهاز أمر المسح إلا عند اتصاله بالإنترنت"}


@router.get("/conflicts")
def list_conflicts(status: str = "open", ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("conflicts.resolve")
    return [to_dict(c) for c in ctx.db.scalars(select(m.ConflictLog).where(
        m.ConflictLog.school_id == ctx.school.id, m.ConflictLog.status == status).order_by(m.ConflictLog.created_at.desc()))]


class ResolveIn(BaseModel):
    resolution: str  # kept_server | applied_client


@router.post("/conflicts/{conflict_id}/resolve")
def resolve_conflict(conflict_id: str, body: ResolveIn, ctx: SchoolCtx = Depends(school_ctx)):
    from ..services import upsert_attendance, upsert_mark, upsert_plan
    ctx.need("conflicts.resolve")
    c = ctx.owned(m.ConflictLog, conflict_id, "التعارض")
    if c.status != "open":
        err(409, "تمت معالجة هذا التعارض مسبقًا")
    if body.resolution == "applied_client":
        fn = {"attendance": upsert_attendance, "mark": upsert_mark, "lesson_plan": upsert_plan}.get(c.entity)
        if not fn:
            err(422, "لا يمكن تطبيق نسخة الجهاز لهذا النوع")
        if c.entity == "lesson_plan":
            err(422, "خطط المعلم تُعاد إليه للتعديل بدلًا من الكتابة فوقها")
        fn(ctx, c.client_data, record_id=c.record_id, force=True)
    elif body.resolution != "kept_server":
        err(422, "قرار غير صالح")
    c.status, c.resolved_by = body.resolution, ctx.user.id
    audit(ctx.db, ctx.user.id, "conflict.resolve", ctx.school.id, "conflict", c.id, {"resolution": body.resolution})
    ctx.db.commit()
    return to_dict(c)


@router.get("/audit")
def school_audit(limit: int = 200, ctx: SchoolCtx = Depends(school_ctx)):
    ctx.need("audit.view")
    return [to_dict(a) for a in ctx.db.scalars(select(m.AuditLog).where(m.AuditLog.school_id == ctx.school.id)
                                                .order_by(m.AuditLog.created_at.desc()).limit(min(limit, 1000)))]
