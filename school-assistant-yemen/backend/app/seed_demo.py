"""Clearly-labelled demonstration data. ALL names are fictional. Never loaded when APP_ENV=production."""
import hashlib
import os
import random
from datetime import date, timedelta

from sqlalchemy import select

from . import models as m
from .config import settings
from .routers.platform import seed_school_defaults
from .security import hash_password

DEMO_PASSWORD = "Demo@2026"

FIRST = ["أحمد", "محمد", "علي", "سالم", "عمر", "خالد", "عبدالله", "حسن", "يوسف", "سعيد", "فهد", "ناصر",
         "مريم", "فاطمة", "عائشة", "خديجة", "سارة", "هدى", "أسماء", "زينب"]
FAMILY = ["باوزير", "بن سلمان", "الكثيري", "باعباد", "الحضرمي", "بامطرف", "العمودي", "بن شيخان", "بارجاء", "السقاف"]


def _minimal_pdf() -> bytes:
    """A tiny valid PDF used only to demonstrate offline download (not a curriculum book)."""
    content = b"BT /F1 18 Tf 60 750 Td (DEMO FILE - not a real curriculum book) Tj ET"
    objs = [b"<< /Type /Catalog /Pages 2 0 R >>", b"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
            b"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
            b"<< /Length %d >>\nstream\n" % len(content) + content + b"\nendstream",
            b"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"]
    out, offsets = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offsets.append(len(out))
        out += b"%d 0 obj\n" % i + o + b"\nendobj\n"
    xref = len(out)
    out += b"xref\n0 %d\n0000000000 65535 f \n" % (len(objs) + 1)
    out += b"".join(b"%010d 00000 n \n" % off for off in offsets)
    out += b"trailer\n<< /Size %d /Root 1 0 R >>\nstartxref\n%d\n%%%%EOF\n" % (len(objs) + 1, xref)
    return out


def _user(db, username, name, is_super=False):
    u = m.User(username=username, full_name=name, password_hash=hash_password(DEMO_PASSWORD), status="active",
               is_super=is_super, is_demo=True)
    db.add(u)
    db.flush()
    return u


def seed_demo(db):
    if db.scalar(select(m.User).where(m.User.username == "superadmin")):
        return
    rnd = random.Random(42)
    _user(db, "superadmin", "مدير النظام (تجريبي)", is_super=True)

    schools = {}
    for key, code, name, district in (("A", "DEMO-A", "مدرسة تجريبية (أ) — بيانات وهمية", "تريم"),
                                      ("B", "DEMO-B", "مدرسة تجريبية (ب) — بيانات وهمية", "عمد")):
        s = m.School(code=code, name=name, name_en=f"Demo School {key}", governorate="حضرموت", district=district,
                     is_demo=True, pilot_confirmed=False)
        db.add(s)
        db.flush()
        seed_school_defaults(db, s)
        schools[key] = s

    def member(u, s, role):
        db.add(m.UserSchoolMembership(user_id=u.id, school_id=s.id, role_code=role))
        if role == "teacher":
            db.add(m.Teacher(school_id=s.id, user_id=u.id, employee_no=f"T-{rnd.randint(1000, 9999)}",
                             qualification="بكالوريوس تربية", specialization="—"))

    A, B = schools["A"], schools["B"]
    member(_user(db, "principal_a", "مدير المدرسة (أ)"), A, "principal")
    member(_user(db, "principal_b", "مدير المدرسة (ب)"), B, "principal")
    math = _user(db, "math_teacher", "معلم الرياضيات (تجريبي)")
    member(math, A, "teacher")
    sci = _user(db, "science_teacher", "معلمة العلوم (تجريبي)")
    member(sci, A, "teacher")
    arab = _user(db, "arabic_teacher", "معلم اللغة العربية (تجريبي)")
    member(arab, B, "teacher")
    member(_user(db, "exam_officer", "مسؤول الاختبارات (تجريبي)"), A, "exam_officer")
    member(_user(db, "accountant", "المحاسب (تجريبي)"), A, "accountant")
    db.flush()

    def build(s, teachers):
        year = db.scalar(select(m.AcademicYear).where(m.AcademicYear.school_id == s.id))
        term = db.scalar(select(m.AcademicTerm).where(m.AcademicTerm.school_id == s.id))
        subj = {}
        for n, c in (("الرياضيات", "MATH"), ("العلوم", "SCI"), ("اللغة العربية", "AR"), ("التربية الإسلامية", "ISL"),
                     ("اللغة الإنجليزية", "EN"), ("الاجتماعيات", "SOC")):
            subj[c] = m.Subject(school_id=s.id, name=n, code=c)
            db.add(subj[c])
        db.flush()
        classes = []
        for lv in (6, 7):
            g = db.scalar(select(m.GradeLevel).where(m.GradeLevel.school_id == s.id, m.GradeLevel.level == lv))
            c = m.ClassSection(school_id=s.id, grade_id=g.id, year_id=year.id, section="أ", name=f"{g.name} - أ",
                               room=f"قاعة {lv}")
            db.add(c)
            classes.append(c)
        db.flush()
        n = 1
        for c in classes:
            for _ in range(12):
                st = m.Student(school_id=s.id, student_no=f"{s.code}-{n:04d}",
                               full_name=f"{rnd.choice(FIRST)} {rnd.choice(FIRST)} {rnd.choice(FAMILY)}",
                               gender=rnd.choice(["ذكر", "أنثى"]), enrollment_date=date.today() - timedelta(days=60))
                db.add(st)
                db.flush()
                db.add(m.StudentEnrollment(school_id=s.id, student_id=st.id, class_id=c.id, year_id=year.id,
                                           start_date=st.enrollment_date))
                g = m.Guardian(school_id=s.id, full_name=f"ولي أمر {st.full_name.split()[0]}", phone="7XXXXXXXX",
                               relation="الأب")
                db.add(g)
                db.flush()
                db.add(m.StudentGuardian(school_id=s.id, student_id=st.id, guardian_id=g.id))
                n += 1
        db.flush()
        for (user, code, cls_idx) in teachers:
            for ci in cls_idx:
                db.add(m.TeacherAssignment(school_id=s.id, teacher_user_id=user.id, class_id=classes[ci].id,
                                           subject_id=subj[code].id))
        db.flush()
        # timetable (Saturday..Wednesday)
        slot = 1
        for (user, code, cls_idx) in teachers:
            for ci in cls_idx:
                for wd in (0, 2):
                    db.add(m.TimetableEntry(school_id=s.id, class_id=classes[ci].id, subject_id=subj[code].id,
                                            teacher_user_id=user.id, weekday=wd, period=slot, room=classes[ci].room))
                slot += 1
        # one monthly exam per assignment with some marks (some deliberately missing)
        for (user, code, cls_idx) in teachers:
            for ci in cls_idx:
                ex = m.Exam(school_id=s.id, year_id=year.id, term_id=term.id, class_id=classes[ci].id,
                            subject_id=subj[code].id, name=f"اختبار الشهر الأول - {subj[code].name}",
                            exam_type="monthly", max_mark=20, exam_date=date.today() - timedelta(days=10),
                            created_by=user.id)
                db.add(ex)
                db.flush()
                sids = db.scalars(select(m.StudentEnrollment.student_id).where(
                    m.StudentEnrollment.class_id == classes[ci].id)).all()
                for i, sid in enumerate(sids[:-2]):
                    db.add(m.StudentMark(school_id=s.id, exam_id=ex.id, student_id=sid, mark=float(rnd.randint(8, 20)),
                                         entered_by=user.id))
                # attendance for the last 3 days
                for d in range(1, 4):
                    for sid in sids:
                        db.add(m.Attendance(school_id=s.id, class_id=classes[ci].id, subject_id=subj[code].id,
                                            student_id=sid, day=date.today() - timedelta(days=d),
                                            status=rnd.choice(["present"] * 8 + ["absent", "late"]), recorded_by=user.id))
            db.add(m.LessonPlan(school_id=s.id, teacher_user_id=user.id, plan_type="lesson", subject_id=subj[code].id,
                                class_id=classes[cls_idx[0]].id, title=f"درس تجريبي في {subj[code].name}",
                                plan_date=date.today(), content={"objectives": "أن يتعرف الطالب على ...",
                                                                 "methods": "الحوار والمناقشة", "homework": "تمارين الكتاب"}))
        db.add(m.Announcement(school_id=s.id, title="مرحبًا بكم في النسخة التجريبية",
                              body="هذه بيانات وهمية لأغراض العرض والتجربة فقط.",
                              created_by=db.scalar(select(m.UserSchoolMembership.user_id).where(
                                  m.UserSchoolMembership.school_id == s.id, m.UserSchoolMembership.role_code == "principal"))))
        db.add(m.Revenue(school_id=s.id, category="رسوم أنشطة", amount=50000, day=date.today(), receipt_no="R-001",
                         description="تجريبي", created_by=teachers[0][0].id))
        return subj

    build(A, [(math, "MATH", [0, 1]), (sci, "SCI", [0])])
    build(B, [(arab, "AR", [0, 1])])

    # demo library item with a tiny generated PDF (no copyrighted content)
    os.makedirs(os.path.join(settings.storage_dir, "library"), exist_ok=True)
    item = m.LibraryItem(school_id=A.id, title="ملف تجريبي لاختبار التنزيل دون إنترنت", item_type="reference",
                         grade_level=6, subject_name="الرياضيات", source="مولّد آليًا للعرض",
                         verification_status="unverified",
                         created_by=db.scalar(select(m.User.id).where(m.User.username == "principal_a")))
    db.add(item)
    db.flush()
    pdf = _minimal_pdf()
    path = os.path.join(settings.storage_dir, "library", f"{item.id}.pdf")
    with open(path, "wb") as f:
        f.write(pdf)
    db.add(m.LibraryFile(item_id=item.id, filename="demo.pdf", stored_path=path, size=len(pdf),
                         sha256=hashlib.sha256(pdf).hexdigest(), content_type="application/pdf"))
    db.commit()
