"""Multi-tenant relational schema.

Every school-owned table carries ``school_id``. Parent tables expose a composite
unique key ``(id, school_id)`` and child tables reference it with composite foreign
keys, so the database itself refuses a row that points at another school's record.
UUID strings are used as primary keys so devices can create records offline.
"""
import uuid
from datetime import datetime, date, timezone
from typing import Optional

from sqlalchemy import (
    String, Integer, Float, Boolean, DateTime, Date, Text, ForeignKey, UniqueConstraint,
    ForeignKeyConstraint, Index, JSON,
)
from sqlalchemy.orm import Mapped, mapped_column

from .db import Base


def uid() -> str:
    return str(uuid.uuid4())


def now() -> datetime:
    return datetime.now(timezone.utc).replace(tzinfo=None)


def school_fk(col: str, table: str):
    return ForeignKeyConstraint([col, "school_id"], [f"{table}.id", f"{table}.school_id"])


class TimestampMixin:
    created_at: Mapped[datetime] = mapped_column(DateTime, default=now)
    updated_at: Mapped[datetime] = mapped_column(DateTime, default=now, onupdate=now, index=True)


class VersionMixin(TimestampMixin):
    version: Mapped[int] = mapped_column(Integer, default=1)


# ---------------------------------------------------------------- platform
class School(TimestampMixin, Base):
    __tablename__ = "schools"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    code: Mapped[str] = mapped_column(String(40), unique=True)
    name: Mapped[str] = mapped_column(String(200))
    name_en: Mapped[Optional[str]] = mapped_column(String(200))
    governorate: Mapped[Optional[str]] = mapped_column(String(100))
    district: Mapped[Optional[str]] = mapped_column(String(100))
    address: Mapped[Optional[str]] = mapped_column(String(300))
    phone: Mapped[Optional[str]] = mapped_column(String(50))
    logo_path: Mapped[Optional[str]] = mapped_column(String(300))
    status: Mapped[str] = mapped_column(String(20), default="active")  # active | suspended
    is_demo: Mapped[bool] = mapped_column(Boolean, default=False)
    pilot_confirmed: Mapped[bool] = mapped_column(Boolean, default=False)
    finance_enabled: Mapped[bool] = mapped_column(Boolean, default=True)


class SchoolSetting(TimestampMixin, Base):
    __tablename__ = "school_settings"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    key: Mapped[str] = mapped_column(String(80))
    value: Mapped[dict] = mapped_column(JSON, default=dict)
    __table_args__ = (UniqueConstraint("school_id", "key"),)


class User(TimestampMixin, Base):
    __tablename__ = "users"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    username: Mapped[str] = mapped_column(String(80), unique=True, index=True)
    full_name: Mapped[str] = mapped_column(String(200))
    email: Mapped[Optional[str]] = mapped_column(String(200))
    phone: Mapped[Optional[str]] = mapped_column(String(50))
    password_hash: Mapped[Optional[str]] = mapped_column(String(200))
    is_super: Mapped[bool] = mapped_column(Boolean, default=False)
    status: Mapped[str] = mapped_column(String(20), default="pending")  # pending | active | suspended
    activation_code_hash: Mapped[Optional[str]] = mapped_column(String(200))
    activation_expires: Mapped[Optional[datetime]] = mapped_column(DateTime)
    token_version: Mapped[int] = mapped_column(Integer, default=1)  # bump to revoke all tokens
    is_demo: Mapped[bool] = mapped_column(Boolean, default=False)
    last_login_at: Mapped[Optional[datetime]] = mapped_column(DateTime)


class Role(Base):
    __tablename__ = "roles"
    code: Mapped[str] = mapped_column(String(40), primary_key=True)
    name_ar: Mapped[str] = mapped_column(String(100))
    name_en: Mapped[str] = mapped_column(String(100))


class Permission(Base):
    __tablename__ = "permissions"
    code: Mapped[str] = mapped_column(String(60), primary_key=True)
    description: Mapped[str] = mapped_column(String(200))


class RolePermission(Base):
    """Default (school_id NULL) or school-specific override of a role's permission."""
    __tablename__ = "role_permissions"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[Optional[str]] = mapped_column(ForeignKey("schools.id"), index=True)
    role_code: Mapped[str] = mapped_column(ForeignKey("roles.code"))
    permission_code: Mapped[str] = mapped_column(ForeignKey("permissions.code"))
    allowed: Mapped[bool] = mapped_column(Boolean, default=True)
    __table_args__ = (UniqueConstraint("school_id", "role_code", "permission_code"),)


class UserSchoolMembership(TimestampMixin, Base):
    __tablename__ = "user_school_memberships"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    role_code: Mapped[str] = mapped_column(ForeignKey("roles.code"))
    status: Mapped[str] = mapped_column(String(20), default="active")
    __table_args__ = (UniqueConstraint("user_id", "school_id"),)


class Device(TimestampMixin, Base):
    __tablename__ = "devices"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    device_id: Mapped[str] = mapped_column(String(100))
    name: Mapped[Optional[str]] = mapped_column(String(200))
    last_seen: Mapped[Optional[datetime]] = mapped_column(DateTime)
    revoked: Mapped[bool] = mapped_column(Boolean, default=False)
    wipe_requested: Mapped[bool] = mapped_column(Boolean, default=False)
    __table_args__ = (UniqueConstraint("user_id", "device_id"),)


# ---------------------------------------------------------------- academic structure
class AcademicYear(TimestampMixin, Base):
    __tablename__ = "academic_years"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    name: Mapped[str] = mapped_column(String(50))
    start_date: Mapped[Optional[date]] = mapped_column(Date)
    end_date: Mapped[Optional[date]] = mapped_column(Date)
    is_current: Mapped[bool] = mapped_column(Boolean, default=False)
    __table_args__ = (UniqueConstraint("id", "school_id"), UniqueConstraint("school_id", "name"))


class AcademicTerm(TimestampMixin, Base):
    __tablename__ = "academic_terms"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    year_id: Mapped[str] = mapped_column(String(36))
    name: Mapped[str] = mapped_column(String(50))
    order: Mapped[int] = mapped_column(Integer, default=1)
    __table_args__ = (UniqueConstraint("id", "school_id"), school_fk("year_id", "academic_years"))


class Stage(TimestampMixin, Base):
    __tablename__ = "stages"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    name: Mapped[str] = mapped_column(String(100))
    order: Mapped[int] = mapped_column(Integer, default=1)
    __table_args__ = (UniqueConstraint("id", "school_id"),)


class GradeLevel(TimestampMixin, Base):
    __tablename__ = "grades"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    stage_id: Mapped[Optional[str]] = mapped_column(String(36))
    name: Mapped[str] = mapped_column(String(100))
    level: Mapped[int] = mapped_column(Integer)  # 1..12
    __table_args__ = (UniqueConstraint("id", "school_id"), school_fk("stage_id", "stages"),
                      UniqueConstraint("school_id", "level"))


class ClassSection(VersionMixin, Base):
    __tablename__ = "classes"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    grade_id: Mapped[str] = mapped_column(String(36))
    year_id: Mapped[str] = mapped_column(String(36))
    name: Mapped[str] = mapped_column(String(100))  # e.g. "السادس - أ"
    section: Mapped[str] = mapped_column(String(20), default="أ")
    room: Mapped[Optional[str]] = mapped_column(String(50))
    __table_args__ = (UniqueConstraint("id", "school_id"), school_fk("grade_id", "grades"),
                      school_fk("year_id", "academic_years"))


class Subject(VersionMixin, Base):
    __tablename__ = "subjects"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    name: Mapped[str] = mapped_column(String(100))
    code: Mapped[Optional[str]] = mapped_column(String(30))
    __table_args__ = (UniqueConstraint("id", "school_id"), UniqueConstraint("school_id", "name"))


class Teacher(VersionMixin, Base):
    __tablename__ = "teachers"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    employee_no: Mapped[Optional[str]] = mapped_column(String(50))
    qualification: Mapped[Optional[str]] = mapped_column(String(200))
    specialization: Mapped[Optional[str]] = mapped_column(String(200))
    hire_date: Mapped[Optional[date]] = mapped_column(Date)
    weekly_load: Mapped[Optional[int]] = mapped_column(Integer)
    __table_args__ = (UniqueConstraint("school_id", "user_id"),)


class TeacherAssignment(VersionMixin, Base):
    __tablename__ = "teacher_assignments"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    teacher_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    class_id: Mapped[str] = mapped_column(String(36))
    subject_id: Mapped[str] = mapped_column(String(36))
    active: Mapped[bool] = mapped_column(Boolean, default=True)
    __table_args__ = (school_fk("class_id", "classes"), school_fk("subject_id", "subjects"),
                      UniqueConstraint("teacher_user_id", "class_id", "subject_id"))


# ---------------------------------------------------------------- students
class Student(VersionMixin, Base):
    __tablename__ = "students"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    student_no: Mapped[str] = mapped_column(String(50))
    full_name: Mapped[str] = mapped_column(String(200), index=True)
    gender: Mapped[Optional[str]] = mapped_column(String(10))
    birth_date: Mapped[Optional[date]] = mapped_column(Date)
    enrollment_date: Mapped[Optional[date]] = mapped_column(Date)
    status: Mapped[str] = mapped_column(String(20), default="active")  # active|transferred|graduated|archived
    notes: Mapped[Optional[str]] = mapped_column(Text)
    __table_args__ = (UniqueConstraint("id", "school_id"), UniqueConstraint("school_id", "student_no"))


class Guardian(TimestampMixin, Base):
    __tablename__ = "guardians"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    full_name: Mapped[str] = mapped_column(String(200))
    phone: Mapped[Optional[str]] = mapped_column(String(50))
    relation: Mapped[Optional[str]] = mapped_column(String(50))
    __table_args__ = (UniqueConstraint("id", "school_id"),)


class StudentGuardian(Base):
    __tablename__ = "student_guardians"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    student_id: Mapped[str] = mapped_column(String(36))
    guardian_id: Mapped[str] = mapped_column(String(36))
    __table_args__ = (school_fk("student_id", "students"), school_fk("guardian_id", "guardians"),
                      UniqueConstraint("student_id", "guardian_id"))


class StudentEnrollment(VersionMixin, Base):
    """History-preserving enrollment: a new row per year/class; old rows are closed, never deleted."""
    __tablename__ = "student_enrollments"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    student_id: Mapped[str] = mapped_column(String(36), index=True)
    class_id: Mapped[str] = mapped_column(String(36), index=True)
    year_id: Mapped[str] = mapped_column(String(36))
    status: Mapped[str] = mapped_column(String(20), default="active")  # active|promoted|transferred|graduated|closed
    start_date: Mapped[Optional[date]] = mapped_column(Date)
    end_date: Mapped[Optional[date]] = mapped_column(Date)
    __table_args__ = (school_fk("student_id", "students"), school_fk("class_id", "classes"),
                      school_fk("year_id", "academic_years"))


# ---------------------------------------------------------------- attendance
class Attendance(VersionMixin, Base):
    __tablename__ = "attendance"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    class_id: Mapped[str] = mapped_column(String(36), index=True)
    subject_id: Mapped[str] = mapped_column(String(36))
    student_id: Mapped[str] = mapped_column(String(36), index=True)
    day: Mapped[date] = mapped_column(Date, index=True)
    status: Mapped[str] = mapped_column(String(20))  # present|absent|late|permitted|excused|unexcused
    note: Mapped[Optional[str]] = mapped_column(String(300))
    recorded_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    __table_args__ = (school_fk("class_id", "classes"), school_fk("student_id", "students"),
                      school_fk("subject_id", "subjects"),
                      UniqueConstraint("student_id", "day", "subject_id"))


class TeacherAttendance(VersionMixin, Base):
    __tablename__ = "teacher_attendance"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    teacher_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    day: Mapped[date] = mapped_column(Date)
    status: Mapped[str] = mapped_column(String(20))
    note: Mapped[Optional[str]] = mapped_column(String(300))
    recorded_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    __table_args__ = (UniqueConstraint("school_id", "teacher_user_id", "day"),)


# ---------------------------------------------------------------- exams, marks, results
class GradingConfiguration(VersionMixin, Base):
    """Configurable grading rules. No official Yemeni rule is assumed; owner must approve a template."""
    __tablename__ = "grading_configurations"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    name: Mapped[str] = mapped_column(String(100))
    weights: Mapped[dict] = mapped_column(JSON, default=dict)  # exam_type -> weight points
    pass_percent: Mapped[float] = mapped_column(Float, default=50.0)
    absent_counts_as_zero: Mapped[bool] = mapped_column(Boolean, default=False)
    officially_approved: Mapped[bool] = mapped_column(Boolean, default=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True)


class Exam(VersionMixin, Base):
    __tablename__ = "exams"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    year_id: Mapped[str] = mapped_column(String(36))
    term_id: Mapped[Optional[str]] = mapped_column(String(36))
    class_id: Mapped[str] = mapped_column(String(36), index=True)
    subject_id: Mapped[str] = mapped_column(String(36))
    name: Mapped[str] = mapped_column(String(200))
    exam_type: Mapped[str] = mapped_column(String(30))  # monthly|participation|homework|semester|final
    exam_date: Mapped[Optional[date]] = mapped_column(Date)
    max_mark: Mapped[float] = mapped_column(Float)
    status: Mapped[str] = mapped_column(String(20), default="open")  # open|approved|closed
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    __table_args__ = (UniqueConstraint("id", "school_id"), school_fk("class_id", "classes"),
                      school_fk("subject_id", "subjects"), school_fk("year_id", "academic_years"),
                      school_fk("term_id", "academic_terms"))


class StudentMark(VersionMixin, Base):
    __tablename__ = "student_marks"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    exam_id: Mapped[str] = mapped_column(String(36), index=True)
    student_id: Mapped[str] = mapped_column(String(36), index=True)
    mark: Mapped[Optional[float]] = mapped_column(Float)  # NULL = no mark (missing/absent), never coerced to 0
    mark_status: Mapped[str] = mapped_column(String(20), default="entered")  # entered|missing|absent|excused
    entered_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    locked: Mapped[bool] = mapped_column(Boolean, default=False)  # true once approved
    __table_args__ = (school_fk("exam_id", "exams"), school_fk("student_id", "students"),
                      UniqueConstraint("exam_id", "student_id"))


class MarkHistory(Base):
    __tablename__ = "mark_history"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    mark_id: Mapped[str] = mapped_column(ForeignKey("student_marks.id"), index=True)
    old_mark: Mapped[Optional[float]] = mapped_column(Float)
    new_mark: Mapped[Optional[float]] = mapped_column(Float)
    old_status: Mapped[Optional[str]] = mapped_column(String(20))
    new_status: Mapped[Optional[str]] = mapped_column(String(20))
    changed_by: Mapped[str] = mapped_column(ForeignKey("users.id"))
    changed_at: Mapped[datetime] = mapped_column(DateTime, default=now)
    reason: Mapped[Optional[str]] = mapped_column(String(300))


class FinalResult(VersionMixin, Base):
    __tablename__ = "final_results"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    year_id: Mapped[str] = mapped_column(String(36))
    class_id: Mapped[str] = mapped_column(String(36))
    student_id: Mapped[str] = mapped_column(String(36))
    config_id: Mapped[str] = mapped_column(ForeignKey("grading_configurations.id"))
    details: Mapped[dict] = mapped_column(JSON, default=dict)  # per-subject breakdown
    total: Mapped[Optional[float]] = mapped_column(Float)
    max_total: Mapped[Optional[float]] = mapped_column(Float)
    percentage: Mapped[Optional[float]] = mapped_column(Float)
    result: Mapped[str] = mapped_column(String(20))  # pass|fail|incomplete
    status: Mapped[str] = mapped_column(String(20), default="draft")  # draft|approved|published
    approved_by: Mapped[Optional[str]] = mapped_column(ForeignKey("users.id"))
    __table_args__ = (school_fk("student_id", "students"), school_fk("class_id", "classes"),
                      school_fk("year_id", "academic_years"), UniqueConstraint("year_id", "student_id"))


# ---------------------------------------------------------------- planning & timetable
class LessonPlan(VersionMixin, Base):
    """All plan kinds share one table: annual, semester, monthly, weekly, daily, lesson."""
    __tablename__ = "lesson_plans"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    teacher_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    plan_type: Mapped[str] = mapped_column(String(20))
    subject_id: Mapped[Optional[str]] = mapped_column(String(36))
    class_id: Mapped[Optional[str]] = mapped_column(String(36))
    title: Mapped[str] = mapped_column(String(300))
    plan_date: Mapped[Optional[date]] = mapped_column(Date)
    content: Mapped[dict] = mapped_column(JSON, default=dict)
    status: Mapped[str] = mapped_column(String(20), default="draft")
    admin_feedback: Mapped[Optional[str]] = mapped_column(Text)
    __table_args__ = (school_fk("subject_id", "subjects"), school_fk("class_id", "classes"))


class TimetableEntry(VersionMixin, Base):
    __tablename__ = "timetables"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    class_id: Mapped[str] = mapped_column(String(36))
    subject_id: Mapped[str] = mapped_column(String(36))
    teacher_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    weekday: Mapped[int] = mapped_column(Integer)  # 0=Saturday .. 6=Friday
    period: Mapped[int] = mapped_column(Integer)
    room: Mapped[Optional[str]] = mapped_column(String(50))
    __table_args__ = (school_fk("class_id", "classes"), school_fk("subject_id", "subjects"),
                      UniqueConstraint("class_id", "weekday", "period"),
                      UniqueConstraint("teacher_user_id", "weekday", "period"))


# ---------------------------------------------------------------- submissions & communication
class Submission(VersionMixin, Base):
    __tablename__ = "submissions"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    teacher_user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    kind: Mapped[str] = mapped_column(String(30))  # grades|attendance|lesson_plan|report
    ref_id: Mapped[Optional[str]] = mapped_column(String(36))
    title: Mapped[str] = mapped_column(String(300))
    note: Mapped[Optional[str]] = mapped_column(Text)
    status: Mapped[str] = mapped_column(String(20), default="submitted")
    # submitted|under_review|returned|resubmitted|approved|archived
    submitted_at: Mapped[datetime] = mapped_column(DateTime, default=now)


class SubmissionReview(Base):
    __tablename__ = "submission_reviews"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    submission_id: Mapped[str] = mapped_column(ForeignKey("submissions.id"), index=True)
    reviewer_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    action: Mapped[str] = mapped_column(String(20))
    comment: Mapped[Optional[str]] = mapped_column(Text)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=now)


class Announcement(TimestampMixin, Base):
    __tablename__ = "announcements"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    kind: Mapped[str] = mapped_column(String(20), default="announcement")  # announcement|letter|instruction
    title: Mapped[str] = mapped_column(String(300))
    body: Mapped[str] = mapped_column(Text)
    audience: Mapped[list] = mapped_column(JSON, default=list)  # [] = whole school, else user ids
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))


class AnnouncementRead(Base):
    __tablename__ = "announcement_reads"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    announcement_id: Mapped[str] = mapped_column(ForeignKey("announcements.id"))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    read_at: Mapped[datetime] = mapped_column(DateTime, default=now)
    __table_args__ = (UniqueConstraint("announcement_id", "user_id"),)


class Message(TimestampMixin, Base):
    __tablename__ = "messages"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    sender_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    recipient_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    subject: Mapped[str] = mapped_column(String(300))
    body: Mapped[str] = mapped_column(Text)
    read_at: Mapped[Optional[datetime]] = mapped_column(DateTime)


class Notification(TimestampMixin, Base):
    __tablename__ = "notifications"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[Optional[str]] = mapped_column(ForeignKey("schools.id"), index=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    title: Mapped[str] = mapped_column(String(300))
    body: Mapped[Optional[str]] = mapped_column(Text)
    kind: Mapped[str] = mapped_column(String(30), default="info")
    ref_id: Mapped[Optional[str]] = mapped_column(String(36))
    read_at: Mapped[Optional[datetime]] = mapped_column(DateTime)


# ---------------------------------------------------------------- library
class LibraryItem(TimestampMixin, Base):
    __tablename__ = "library_items"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[Optional[str]] = mapped_column(ForeignKey("schools.id"), index=True)  # NULL = platform-wide
    title: Mapped[str] = mapped_column(String(300))
    item_type: Mapped[str] = mapped_column(String(30), default="textbook")  # textbook|teacher_guide|reference|admin
    grade_level: Mapped[Optional[int]] = mapped_column(Integer)
    subject_name: Mapped[Optional[str]] = mapped_column(String(100))
    term: Mapped[Optional[str]] = mapped_column(String(30))
    part: Mapped[Optional[str]] = mapped_column(String(30))
    edition: Mapped[Optional[str]] = mapped_column(String(50))
    publication_year: Mapped[Optional[str]] = mapped_column(String(10))
    source: Mapped[Optional[str]] = mapped_column(String(300))
    verification_status: Mapped[str] = mapped_column(String(20), default="unverified")  # unverified|verified
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))


class LibraryFile(TimestampMixin, Base):
    __tablename__ = "library_files"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    item_id: Mapped[str] = mapped_column(ForeignKey("library_items.id"), index=True)
    filename: Mapped[str] = mapped_column(String(300))
    stored_path: Mapped[str] = mapped_column(String(500))
    size: Mapped[int] = mapped_column(Integer)
    sha256: Mapped[str] = mapped_column(String(64))
    content_type: Mapped[str] = mapped_column(String(100))


# ---------------------------------------------------------------- finance
class Revenue(TimestampMixin, Base):
    __tablename__ = "revenues"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    category: Mapped[str] = mapped_column(String(100))
    amount: Mapped[float] = mapped_column(Float)
    day: Mapped[date] = mapped_column(Date)
    receipt_no: Mapped[Optional[str]] = mapped_column(String(50))
    description: Mapped[Optional[str]] = mapped_column(String(300))
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))


class Expense(TimestampMixin, Base):
    __tablename__ = "expenses"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    category: Mapped[str] = mapped_column(String(100))
    amount: Mapped[float] = mapped_column(Float)
    day: Mapped[date] = mapped_column(Date)
    receipt_no: Mapped[Optional[str]] = mapped_column(String(50))
    description: Mapped[Optional[str]] = mapped_column(String(300))
    created_by: Mapped[str] = mapped_column(ForeignKey("users.id"))


# ---------------------------------------------------------------- sync & audit
class ProcessedOperation(Base):
    """Server-side record of every pushed offline operation (idempotency / PendingOperations)."""
    __tablename__ = "processed_operations"
    op_id: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    school_id: Mapped[Optional[str]] = mapped_column(String(36))
    device_id: Mapped[Optional[str]] = mapped_column(String(100))
    entity: Mapped[str] = mapped_column(String(40))
    record_id: Mapped[Optional[str]] = mapped_column(String(36))
    status: Mapped[str] = mapped_column(String(20))  # accepted|conflict|rejected
    result: Mapped[dict] = mapped_column(JSON, default=dict)
    client_created_at: Mapped[Optional[str]] = mapped_column(String(40))
    processed_at: Mapped[datetime] = mapped_column(DateTime, default=now)


class SyncLog(Base):
    __tablename__ = "sync_log"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"), index=True)
    device_id: Mapped[Optional[str]] = mapped_column(String(100))
    direction: Mapped[str] = mapped_column(String(10))  # push|pull
    accepted: Mapped[int] = mapped_column(Integer, default=0)
    rejected: Mapped[int] = mapped_column(Integer, default=0)
    conflicts: Mapped[int] = mapped_column(Integer, default=0)
    duplicates: Mapped[int] = mapped_column(Integer, default=0)
    created_at: Mapped[datetime] = mapped_column(DateTime, default=now, index=True)


class ConflictLog(TimestampMixin, Base):
    __tablename__ = "conflict_log"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[str] = mapped_column(ForeignKey("schools.id"), index=True)
    entity: Mapped[str] = mapped_column(String(40))
    record_id: Mapped[str] = mapped_column(String(36))
    op_id: Mapped[str] = mapped_column(String(64))
    user_id: Mapped[str] = mapped_column(ForeignKey("users.id"))
    client_base_version: Mapped[Optional[int]] = mapped_column(Integer)
    server_version: Mapped[Optional[int]] = mapped_column(Integer)
    client_data: Mapped[dict] = mapped_column(JSON, default=dict)
    server_data: Mapped[dict] = mapped_column(JSON, default=dict)
    status: Mapped[str] = mapped_column(String(20), default="open")  # open|kept_server|applied_client
    resolved_by: Mapped[Optional[str]] = mapped_column(ForeignKey("users.id"))


class AuditLog(Base):
    __tablename__ = "audit_log"
    id: Mapped[str] = mapped_column(String(36), primary_key=True, default=uid)
    school_id: Mapped[Optional[str]] = mapped_column(String(36), index=True)
    user_id: Mapped[Optional[str]] = mapped_column(String(36), index=True)
    action: Mapped[str] = mapped_column(String(60))
    entity: Mapped[Optional[str]] = mapped_column(String(40))
    record_id: Mapped[Optional[str]] = mapped_column(String(36))
    details: Mapped[dict] = mapped_column(JSON, default=dict)
    ip: Mapped[Optional[str]] = mapped_column(String(64))
    created_at: Mapped[datetime] = mapped_column(DateTime, default=now, index=True)


Index("ix_att_class_day", Attendance.class_id, Attendance.day)
