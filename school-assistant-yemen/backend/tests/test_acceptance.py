"""Backend acceptance tests mapped to section 18 of the requirements (numbers in test names)."""
import io
import uuid
from datetime import date, timedelta

from conftest import login

TODAY = date.today().isoformat()


def op(entity, school_id, data, record_id=None, base_version=None, op_id=None):
    return {"op_id": op_id or str(uuid.uuid4()), "entity": entity, "school_id": school_id, "data": data,
            "record_id": record_id, "base_version": base_version, "created_at": TODAY}


def teacher_context(client, sid, username="math_teacher"):
    h, _ = login(client, username)
    pull = client.get(f"/api/sync/pull?school_id={sid}", headers=h).json()
    return h, pull


# ---------------------------------------------------------------- isolation & authorization
def test_01_teacher_cannot_see_other_teacher_private_records(client, ids):
    sid = ids["A"]
    hm, pm = teacher_context(client, sid, "math_teacher")
    hs, ps = teacher_context(client, sid, "science_teacher")
    sci_plan = ps["plans"][0]
    # math teacher never receives science teacher's plans
    assert all(p["teacher_user_id"] != sci_plan["teacher_user_id"] for p in pm["plans"])
    r = client.get(f"/api/schools/{sid}/plans", headers=hm).json()
    assert all(p["id"] != sci_plan["id"] for p in r)
    # cannot overwrite it via the API either
    r = client.post(f"/api/schools/{sid}/plans", headers=hm, json={**sci_plan, "title": "hijack"})
    assert r.status_code == 403
    # science exam marks are invisible to the math teacher
    sci_exam = ps["exams"][0]["id"]
    assert client.get(f"/api/schools/{sid}/exams/{sci_exam}/marks", headers=hm).status_code == 403
    # and a submission of another teacher cannot be read
    sub = client.post(f"/api/schools/{sid}/submissions", headers=hs,
                      json={"kind": "lesson_plan", "ref_id": sci_plan["id"], "title": "خطة العلوم"}).json()
    assert client.get(f"/api/schools/{sid}/submissions/{sub['id']}", headers=hm).status_code == 403


def test_02_user_cannot_access_other_school(client, ids):
    h, _ = login(client, "math_teacher")
    hb, _ = login(client, "principal_b")
    for path in ("", "/students", "/dashboard", "/structure", "/submissions"):
        assert client.get(f"/api/schools/{ids['B']}{path}", headers=h).status_code == 403
        assert client.get(f"/api/schools/{ids['A']}{path}", headers=hb).status_code == 403
    assert client.get(f"/api/sync/pull?school_id={ids['B']}", headers=h).status_code == 403


def test_02b_cross_school_reference_rejected(client, ids):
    """A principal of school B cannot enroll a student into a class of school A (backend + DB constraint)."""
    ha, _ = login(client, "principal_a")
    hb, _ = login(client, "principal_b")
    class_a = client.get(f"/api/schools/{ids['A']}/structure", headers=ha).json()["classes"][0]["id"]
    r = client.post(f"/api/schools/{ids['B']}/students", headers=hb,
                    json={"student_no": "X-1", "full_name": "طالب اختبار", "class_id": class_a})
    assert r.status_code == 404


def test_02c_database_constraint_blocks_cross_school_rows(client, ids):
    import pytest
    from sqlalchemy.exc import IntegrityError
    from sqlalchemy import select
    from app.db import SessionLocal
    from app import models as m
    with SessionLocal() as db:
        cls_a = db.scalar(select(m.ClassSection).where(m.ClassSection.school_id == ids["A"]))
        st_b = db.scalar(select(m.Student).where(m.Student.school_id == ids["B"]))
        db.add(m.StudentEnrollment(school_id=ids["B"], student_id=st_b.id, class_id=cls_a.id, year_id=cls_a.year_id))
        with pytest.raises(IntegrityError):
            db.commit()


def test_03_unauthorized_direct_api_requests_rejected(client, ids):
    sid = ids["A"]
    assert client.get(f"/api/schools/{sid}/students").status_code == 401
    assert client.get(f"/api/schools/{sid}/students", headers={"Authorization": "Bearer forged"}).status_code == 401
    h, _ = login(client, "math_teacher")
    assert client.post(f"/api/schools/{sid}/students", headers=h, json={"student_no": "1", "full_name": "x"}).status_code == 403
    assert client.get("/api/platform/schools", headers=h).status_code == 403
    assert client.get(f"/api/schools/{sid}/finance", headers=h).status_code == 403
    ha, _ = login(client, "accountant")
    assert client.get(f"/api/schools/{sid}/finance", headers=ha).status_code == 200
    assert client.get(f"/api/schools/{sid}/students", headers=ha).json() == []  # no academic data for accountant
    # super admin has no automatic access to student records
    hs, _ = login(client, "superadmin")
    assert client.get(f"/api/schools/{sid}/students", headers=hs).status_code == 403


# ---------------------------------------------------------------- workflow & sync
def test_04_07_08_11_offline_grades_sync_submission_and_approval(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid)
    exam = pull["exams"][0]
    students = [e["student_id"] for e in pull["enrollments"] if e["class_id"] == exam["class_id"]]
    # (7) queued offline operations are pushed after reconnection
    ops = [op("mark", sid, {"exam_id": exam["id"], "student_id": s, "mark": 15, "mark_status": "entered"},
              base_version=next((mk["version"] for mk in pull["marks"]
                                 if mk["exam_id"] == exam["id"] and mk["student_id"] == s), None))
           for s in students]
    sub_id = str(uuid.uuid4())
    ops.append(op("submission", sid, {"kind": "grades", "ref_id": exam["id"], "title": "درجات الشهر الأول"},
                  record_id=sub_id))
    r = client.post("/api/sync/push", headers=h, json={"device_id": "dev-1", "operations": ops}).json()
    assert r["stats"]["accepted"] == len(ops), r
    # (8) the same batch again creates no duplicates
    r2 = client.post("/api/sync/push", headers=h, json={"device_id": "dev-1", "operations": ops}).json()
    assert r2["stats"]["duplicates"] == len(ops) and r2["stats"]["accepted"] == 0
    hp, _ = login(client, "principal_a")
    subs = client.get(f"/api/schools/{sid}/submissions", headers=hp).json()
    assert len([s for s in subs if s["id"] == sub_id]) == 1  # (4) administration received it once
    marks = client.get(f"/api/schools/{sid}/exams/{exam['id']}/marks", headers=hp).json()
    assert all(r["mark"] == 15 for r in marks["rows"])
    # synced != approved
    assert next(s for s in subs if s["id"] == sub_id)["status"] == "submitted"
    # (11) approval is reflected on the teacher device at next pull
    assert client.post(f"/api/schools/{sid}/submissions/{sub_id}/review", headers=hp,
                       json={"action": "approve"}).status_code == 200
    since = pull["server_time"]
    pull2 = client.get(f"/api/sync/pull?school_id={sid}&since={since}", headers=h).json()
    assert next(s for s in pull2["submissions"] if s["id"] == sub_id)["status"] == "approved"
    assert any(n["ref_id"] == sub_id for n in pull2["notifications"])
    # (15) approved grades cannot be silently overwritten
    mk = next(x for x in pull2["marks"] if x["exam_id"] == exam["id"])
    r3 = client.post("/api/sync/push", headers=h, json={"operations": [
        op("mark", sid, {"exam_id": exam["id"], "student_id": mk["student_id"], "mark": 2}, base_version=mk["version"])]}).json()
    assert r3["results"][0]["status"] == "rejected"
    marks_after = client.get(f"/api/schools/{sid}/exams/{exam['id']}/marks", headers=hp).json()
    assert all(r["mark"] == 15 for r in marks_after["rows"])


def test_09_conflicting_edits_detected_and_logged(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid)
    hp, _ = login(client, "principal_a")
    att = pull["attendance"][0]
    # administration edits the record online
    r = client.post(f"/api/schools/{sid}/attendance", headers=hp, json={
        "class_id": att["class_id"], "subject_id": att["subject_id"], "day": att["day"],
        "rows": [{"student_id": att["student_id"], "status": "excused", "version": att["version"]}]})
    assert r.status_code == 200, r.text
    # teacher pushes an offline edit based on the old version
    new_status = "late" if att["status"] != "late" else "absent"
    res = client.post("/api/sync/push", headers=h, json={"operations": [
        op("attendance", sid, {**att, "status": new_status}, record_id=att["id"], base_version=att["version"])]}).json()
    assert res["results"][0]["status"] == "conflict"
    conflicts = client.get(f"/api/schools/{sid}/conflicts", headers=hp).json()
    assert any(c["record_id"] == att["id"] for c in conflicts)
    # server value was not overwritten
    rows = client.get(f"/api/schools/{sid}/attendance?class_id={att['class_id']}&day={att['day']}", headers=hp).json()
    assert next(x for x in rows if x["id"] == att["id"])["status"] == "excused"


def test_10_revoked_permission_blocks_sync(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid, "science_teacher")
    hp, _ = login(client, "principal_a")
    asg = client.get(f"/api/schools/{sid}/assignments", headers=hp).json()
    sci_user = pull["assignments"][0]["teacher_user_id"]
    a = next(x for x in asg if x["teacher_user_id"] == sci_user)
    assert client.delete(f"/api/schools/{sid}/assignments/{a['id']}", headers=hp).status_code == 200
    student = next(e["student_id"] for e in pull["enrollments"] if e["class_id"] == a["class_id"])
    res = client.post("/api/sync/push", headers=h, json={"operations": [op("attendance", sid, {
        "class_id": a["class_id"], "subject_id": a["subject_id"], "student_id": student,
        "day": (date.today() + timedelta(days=1)).isoformat(), "status": "present"})]}).json()
    assert res["results"][0]["status"] == "rejected"
    # after the next pull the device is told to drop data it may no longer keep
    pull2 = client.get(f"/api/sync/pull?school_id={sid}", headers=h).json()
    assert pull2["assignments"] == [] and pull2["visible_student_ids"] == []
    client.post(f"/api/schools/{sid}/assignments", headers=hp, json={
        "teacher_user_id": sci_user, "class_id": a["class_id"], "subject_id": a["subject_id"]})


def test_12_returned_submission_can_be_corrected_and_resubmitted(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid)
    hp, _ = login(client, "principal_a")
    plan_id = str(uuid.uuid4())
    sub_id = str(uuid.uuid4())
    r = client.post("/api/sync/push", headers=h, json={"operations": [
        op("lesson_plan", sid, {"plan_type": "lesson", "title": "الكسور", "content": {"objectives": "..."}}, record_id=plan_id),
        op("submission", sid, {"kind": "lesson_plan", "ref_id": plan_id, "title": "تحضير درس الكسور"}, record_id=sub_id)]}).json()
    assert r["stats"]["accepted"] == 2, r
    assert client.post(f"/api/schools/{sid}/submissions/{sub_id}/review", headers=hp,
                       json={"action": "return"}).status_code == 422  # reason required
    assert client.post(f"/api/schools/{sid}/submissions/{sub_id}/review", headers=hp,
                       json={"action": "return", "comment": "أضف أسئلة التقويم"}).status_code == 200
    plan = client.get(f"/api/schools/{sid}/plans", headers=h).json()
    plan = next(p for p in plan if p["id"] == plan_id)
    assert plan["status"] == "returned" and plan["admin_feedback"]
    r = client.post("/api/sync/push", headers=h, json={"operations": [
        op("lesson_plan", sid, {"plan_type": "lesson", "title": "الكسور", "content": {"assessment": "س1..."}},
           record_id=plan_id, base_version=plan["version"]),
        op("submission", sid, {"kind": "lesson_plan", "ref_id": plan_id, "title": "تحضير درس الكسور", "note": "تم التعديل"},
           record_id=sub_id)]}).json()
    assert r["stats"]["accepted"] == 2, r
    s = client.get(f"/api/schools/{sid}/submissions/{sub_id}", headers=hp).json()
    assert s["status"] == "resubmitted" and len(s["reviews"]) == 1


def test_13_14_invalid_marks_rejected_and_missing_not_zero(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid)
    hp, _ = login(client, "principal_a")
    # create a fresh exam for the math class
    asg = pull["assignments"][0]
    ex = client.post(f"/api/schools/{sid}/exams", headers=h, json={
        "class_id": asg["class_id"], "subject_id": asg["subject_id"], "name": "واجب", "exam_type": "homework",
        "max_mark": 10}).json()
    stu = [e["student_id"] for e in pull["enrollments"] if e["class_id"] == asg["class_id"]]
    for bad in (11, -1, "abc"):
        r = client.post(f"/api/schools/{sid}/exams/{ex['id']}/marks", headers=h,
                        json={"rows": [{"student_id": stu[0], "mark": bad}]})
        assert r.status_code == 422, bad
    r = client.post(f"/api/schools/{sid}/exams/{ex['id']}/marks", headers=h, json={"rows": [
        {"student_id": stu[0], "mark": 0}, {"student_id": stu[1], "mark_status": "absent"},
        {"student_id": stu[2], "mark_status": "missing"}]})
    assert r.status_code == 200, r.text
    rows = {x["student_id"]: x for x in client.get(f"/api/schools/{sid}/exams/{ex['id']}/marks", headers=h).json()["rows"]}
    assert rows[stu[0]]["mark"] == 0 and rows[stu[0]]["mark_status"] == "entered"
    assert rows[stu[1]]["mark"] is None and rows[stu[1]]["mark_status"] == "absent"
    assert rows[stu[2]]["mark"] is None and rows[stu[2]]["mark_status"] == "missing"
    # results with missing marks are "incomplete", never computed as zero
    res = client.post(f"/api/schools/{sid}/results/compute?class_id={asg['class_id']}", headers=hp).json()
    r2 = next(r for r in res["results"] if r["student_id"] == stu[2])
    assert r2["result"] == "incomplete"
    # official approval is refused while template is unapproved / data incomplete
    assert client.post(f"/api/schools/{sid}/results/approve?class_id={asg['class_id']}", headers=hp).status_code == 422


def test_timetable_conflict_detection(client, ids):
    sid = ids["A"]
    hp, _ = login(client, "principal_a")
    tt = client.get(f"/api/schools/{sid}/timetable", headers=hp).json()[0]
    r = client.post(f"/api/schools/{sid}/timetable", headers=hp, json={
        "class_id": tt["class_id"], "subject_id": tt["subject_id"], "teacher_user_id": tt["teacher_user_id"],
        "weekday": tt["weekday"], "period": tt["period"]})
    assert r.status_code == 409


def test_student_import_with_duplicates(client, ids):
    sid = ids["A"]
    hp, _ = login(client, "principal_a")
    cls = client.get(f"/api/schools/{sid}/structure", headers=hp).json()["classes"][0]["name"]
    csv = f"الرقم المدرسي,الاسم,الصف\nNEW-1,طالب جديد,{cls}\nNEW-1,مكرر,{cls}\nDEMO-A-0001,موجود,{cls}\n"
    files = {"file": ("s.csv", io.BytesIO(csv.encode("utf-8")), "text/csv")}
    r = client.post(f"/api/schools/{sid}/students/import?dry_run=false", headers=hp, files=files).json()
    assert r["created"] == 1 and r["valid"] == 1
    assert any("مكرر" in p for row in r["rows"] for p in row["problems"])


def test_activation_flow_and_password_never_exposed(client, ids):
    sid = ids["A"]
    hp, _ = login(client, "principal_a")
    r = client.post(f"/api/schools/{sid}/users", headers=hp, json={
        "username": "new_teacher", "full_name": "معلم جديد", "role": "teacher"}).json()
    code = r["activation_code"]
    assert "password" not in str(r["user"]).lower() or r["user"].get("password_hash") is None
    assert client.post("/api/auth/login", json={"username": "new_teacher", "password": "x"}).status_code == 401
    bad = client.post("/api/auth/activate", json={"username": "new_teacher", "activation_code": "WRONG123",
                                                  "new_password": "Teacher2026"})
    assert bad.status_code == 400
    ok = client.post("/api/auth/activate", json={"username": "new_teacher", "activation_code": code,
                                                 "new_password": "Teacher2026", "device_id": "phone-x"})
    assert ok.status_code == 200
    # code is single-use
    assert client.post("/api/auth/activate", json={"username": "new_teacher", "activation_code": code,
                                                   "new_password": "Teacher2027"}).status_code == 400
    users = client.get(f"/api/schools/{sid}/users", headers=hp).json()
    assert all("password" not in k for u in users for k in u)


def test_lost_device_revocation(client, ids):
    sid = ids["A"]
    h, _ = login(client, "science_teacher", device="lost-phone")
    hp, _ = login(client, "principal_a")
    dev = next(d for d in client.get(f"/api/schools/{sid}/devices", headers=hp).json() if d["device_id"] == "lost-phone")
    client.post(f"/api/schools/{sid}/devices/{dev['id']}/revoke", headers=hp)
    r = client.get(f"/api/sync/pull?school_id={sid}", headers=h)
    assert r.status_code == 401 and "DEVICE_WIPE" in r.json()["detail"]


def test_18_backup_can_actually_be_restored(client, ids):
    hs, _ = login(client, "superadmin")
    hp, _ = login(client, "principal_a")
    sid = ids["A"]
    before = len(client.get(f"/api/schools/{sid}/students?size=500", headers=hp).json())
    blob = client.get("/api/platform/backup", headers=hs)
    assert blob.status_code == 200 and not blob.content.startswith(b"{")  # encrypted, not plain JSON
    # damage data after the backup
    client.post(f"/api/schools/{sid}/students", headers=hp, json={"student_no": "AFTER-BACKUP", "full_name": "يحذف بعد الاستعادة"})
    assert len(client.get(f"/api/schools/{sid}/students?size=500", headers=hp).json()) == before + 1
    r = client.post("/api/platform/restore", headers=hs, files={"file": ("b.enc", io.BytesIO(blob.content), "application/octet-stream")})
    assert r.status_code == 200, r.text
    hp, _ = login(client, "principal_a")
    after = client.get(f"/api/schools/{sid}/students?size=500", headers=hp).json()
    assert len(after) == before and all(s["student_no"] != "AFTER-BACKUP" for s in after)


def test_23_demo_accounts_excluded_in_production(monkeypatch):
    from app.config import Settings
    monkeypatch.setenv("APP_ENV", "production")
    monkeypatch.setenv("SECRET_KEY", "x" * 40)
    monkeypatch.setenv("DEMO_MODE", "true")
    assert Settings().demo_mode is False
    monkeypatch.delenv("SECRET_KEY")
    import pytest
    with pytest.raises(RuntimeError):
        Settings()


def test_library_download_supports_resume(client, ids):
    h, pull = teacher_context(client, ids["A"])
    f = pull["library"][0]["files"][0]
    url = f"/api/schools/{ids['A']}/library/files/{f['id']}"
    full = client.get(url, headers=h)
    assert full.status_code == 200 and full.content.startswith(b"%PDF")
    part = client.get(url, headers={**h, "Range": "bytes=10-"})
    assert part.status_code == 206 and part.content == full.content[10:]
    hb, _ = login(client, "arabic_teacher")
    assert client.get(f"/api/schools/{ids['B']}/library/files/{f['id']}", headers=hb).status_code == 404


def test_health_and_reports_arabic_csv(client, ids):
    assert client.get("/api/health").json()["status"] == "ok"
    hp, _ = login(client, "principal_a")
    r = client.get(f"/api/schools/{ids['A']}/reports/students?fmt=csv", headers=hp)
    assert r.status_code == 200 and r.text.startswith("﻿") and "اسم الطالب" in r.text


def test_offline_exam_creation_then_marks_in_same_batch(client, ids):
    sid = ids["A"]
    h, pull = teacher_context(client, sid)
    asg = pull["assignments"][0]
    stu = next(e["student_id"] for e in pull["enrollments"] if e["class_id"] == asg["class_id"])
    exam_id = str(uuid.uuid4())
    ops = [op("exam", sid, {"class_id": asg["class_id"], "subject_id": asg["subject_id"], "name": "اختبار قصير",
                            "exam_type": "monthly", "max_mark": 10}, record_id=exam_id),
           op("mark", sid, {"exam_id": exam_id, "student_id": stu, "mark": 7})]
    r = client.post("/api/sync/push", headers=h, json={"operations": ops}).json()
    assert r["stats"]["accepted"] == 2, r
    # an exam for a class/subject the teacher is not assigned to is rejected
    hs, ps = teacher_context(client, sid, "science_teacher")
    r = client.post("/api/sync/push", headers=hs, json={"operations": [op("exam", sid, {
        "class_id": asg["class_id"], "subject_id": asg["subject_id"], "name": "x", "exam_type": "monthly", "max_mark": 10})]}).json()
    assert r["results"][0]["status"] == "rejected"
