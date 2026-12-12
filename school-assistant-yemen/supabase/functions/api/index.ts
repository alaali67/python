// School Administration Assistant — central API (Supabase Edge Function).
// Same REST contract as backend/ (FastAPI). All authorization is enforced here; the database
// has RLS enabled with no public policies, so only this function (service role) can read or write it.
import { createClient } from "npm:@supabase/supabase-js@2";
import bcrypt from "npm:bcryptjs@2.4.3";
import { SignJWT, jwtVerify } from "npm:jose@5";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const db = createClient(SUPABASE_URL, SERVICE_KEY, { auth: { persistSession: false } });
const KEY = new TextEncoder().encode("school-assistant-jwt:" + SERVICE_KEY);
const OFFLINE_GRACE_DAYS = 21;
const BUCKET = "chat";

class HttpErr extends Error {
  constructor(public status: number, msg: string) { super(msg); }
}
const err = (s: number, m: string): never => { throw new HttpErr(s, m); };
const now = () => new Date().toISOString().replace("Z", "");
const uid = () => crypto.randomUUID();
const today = () => new Date().toISOString().slice(0, 10);

async function q<T = any>(p: PromiseLike<{ data: T; error: any }>): Promise<T> {
  const { data, error } = await p;
  if (error) throw new HttpErr(500, "خطأ في قاعدة البيانات: " + error.message);
  return data;
}
async function one(table: string, match: Record<string, unknown>) {
  return await q(db.from(table).select("*").match(match).maybeSingle());
}
async function sha256hex(s: string) {
  const h = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(h)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
const hashCode = (c: string) => sha256hex("act:" + c.trim().toUpperCase());
function newCode() {
  const a = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
  const r = crypto.getRandomValues(new Uint8Array(8));
  return [...r].map((x) => a[x % a.length]).join("");
}
function pwProblem(p: string) {
  if (!p || p.length < 8) return "كلمة المرور يجب ألا تقل عن 8 أحرف";
  if (/^\d+$/.test(p) || /^[^\d]+$/.test(p)) return "كلمة المرور يجب أن تحتوي على أحرف وأرقام";
  return null;
}

// ------------------------------------------------------------------ tokens & principal
async function makeToken(u: any, typ: string, dev: string | null) {
  return await new SignJWT({ tv: u.token_version, typ, dev })
    .setProtectedHeader({ alg: "HS256" }).setSubject(u.id).setIssuedAt()
    .setExpirationTime(typ === "access" ? "12h" : "30d").sign(KEY);
}

async function principal(req: Request) {
  const a = req.headers.get("authorization") || "";
  if (!a.toLowerCase().startsWith("bearer ")) err(401, "يلزم تسجيل الدخول");
  let p: any;
  try { p = (await jwtVerify(a.slice(7), KEY)).payload; } catch { err(401, "انتهت الجلسة أو الرمز غير صالح"); }
  if (p.typ !== "access") err(401, "رمز غير صالح");
  const user = await one("users", { id: p.sub });
  if (!user || user.token_version !== p.tv) err(401, "انتهت الجلسة، يرجى تسجيل الدخول مجددًا");
  if (user.status !== "active") err(403, "الحساب موقوف أو غير مفعل");
  if (p.dev) {
    const d = await one("devices", { user_id: user.id, device_id: p.dev });
    if (d?.revoked) err(401, "تم إلغاء صلاحية هذا الجهاز " + (d.wipe_requested ? "[DEVICE_WIPE]" : "[DEVICE_REVOKED]"));
  }
  await db.from("users").update({ last_seen: now() }).eq("id", user.id);
  return { user, dev: p.dev as string | null };
}

async function rolePerms(schoolId: string, role: string): Promise<Set<string>> {
  const rows = await q(db.from("role_permissions").select("*").eq("role_code", role)
    .or(`school_id.is.null,school_id.eq.${schoolId}`));
  const m = new Map<string, boolean>();
  for (const r of rows.sort((x: any, y: any) => (x.school_id ? 1 : 0) - (y.school_id ? 1 : 0))) m.set(r.permission_code, r.allowed);
  return new Set([...m].filter(([, v]) => v).map(([k]) => k));
}

async function sessionPayload(u: any, dev: string | null) {
  const mems = await q(db.from("user_school_memberships").select("*").eq("user_id", u.id).eq("status", "active"));
  const schools = [];
  for (const m of mems) {
    const s = await one("schools", { id: m.school_id });
    if (s && s.status === "active") {
      schools.push({ id: s.id, name: s.name, name_en: s.name_en, role: m.role_code, is_demo: s.is_demo,
        permissions: [...(await rolePerms(s.id, m.role_code))].sort() });
    }
  }
  return {
    access_token: await makeToken(u, "access", dev), refresh_token: await makeToken(u, "refresh", dev),
    token_type: "bearer", offline_grace_days: OFFLINE_GRACE_DAYS, server_time: now(),
    user: { id: u.id, username: u.username, full_name: u.full_name, is_super: u.is_super, email: u.email }, schools,
  };
}

async function registerDevice(u: any, deviceId?: string, name?: string) {
  if (!deviceId) return;
  let d = await one("devices", { user_id: u.id, device_id: deviceId });
  if (!d) {
    d = await q(db.from("devices").insert({ user_id: u.id, device_id: deviceId, name: name ?? null }).select().single());
  }
  if (d.revoked) err(403, "هذا الجهاز ملغى من الإدارة. تواصل مع إدارة المدرسة");
  await db.from("devices").update({ last_seen: now() }).eq("id", d.id);
}

async function audit(userId: string | null, action: string, schoolId: string | null, entity?: string, recordId?: string, details: any = {}) {
  await db.from("audit_log").insert({ id: uid(), user_id: userId, action, school_id: schoolId, entity: entity ?? null,
    record_id: recordId ?? null, details, created_at: now() });
}
async function notify(userId: string, title: string, body: string, schoolId: string, kind: string, refId?: string) {
  await db.from("notifications").insert({ user_id: userId, title, body, school_id: schoolId, kind, ref_id: refId ?? null });
}
async function usersWithPerm(schoolId: string, perm: string) {
  const mems = await q(db.from("user_school_memberships").select("*").eq("school_id", schoolId).eq("status", "active"));
  const out: string[] = [];
  for (const m of mems) if ((await rolePerms(schoolId, m.role_code)).has(perm)) out.push(m.user_id);
  return out;
}

// ------------------------------------------------------------------ school context
async function schoolCtx(schoolId: string, P: any) {
  const school = await one("schools", { id: schoolId });
  if (!school) err(404, "المدرسة غير موجودة");
  const mem = await one("user_school_memberships", { user_id: P.user.id, school_id: schoolId });
  if (!mem || mem.status !== "active") err(403, "لا تملك صلاحية الوصول إلى بيانات هذه المدرسة");
  if (school.status !== "active") err(403, "المدرسة موقوفة حاليًا");
  const perms = await rolePerms(schoolId, mem.role_code);
  const asg = await q(db.from("teacher_assignments").select("class_id,subject_id").eq("school_id", schoolId)
    .eq("teacher_user_id", P.user.id).eq("active", true));
  const pairs = new Set(asg.map((a: any) => a.class_id + "|" + a.subject_id));
  const ctx = {
    user: P.user, school, role: mem.role_code as string, perms, dev: P.dev, pairs,
    classIds: new Set<string>(asg.map((a: any) => a.class_id)),
    has: (p: string) => perms.has(p),
    need: (...ps: string[]) => { if (!ps.some((p) => perms.has(p))) err(403, "ليست لديك صلاحية لهذه العملية"); },
    get isTeacher() { return mem.role_code === "teacher"; },
    canPair: (c: string, s: string) => pairs.has(c + "|" + s),
    async owned(table: string, id: string | null | undefined, label = "السجل") {
      if (!id) return null;
      const r = await one(table, { id });
      if (!r || r.school_id !== schoolId) err(404, `${label} غير موجود في هذه المدرسة`);
      return r;
    },
    async visibleStudentIds(): Promise<string[] | null> {
      if (perms.has("students.view") || perms.has("students.manage")) return null;
      if (!ctx.classIds.size) return [];
      const rows = await q(db.from("student_enrollments").select("student_id").eq("school_id", schoolId)
        .in("class_id", [...ctx.classIds]).eq("status", "active"));
      return [...new Set<string>(rows.map((r: any) => r.student_id))];
    },
  };
  return ctx;
}

class Conflict extends Error { constructor(public server: any) { super("conflict"); } }
function checkVersion(obj: any, base: number | null | undefined) {
  if (obj && (base == null || base !== obj.version)) throw new Conflict(obj);
}

// ------------------------------------------------------------------ domain rules
const ATT = ["present", "absent", "late", "permitted", "excused", "unexcused"];
const MARK_ST = ["entered", "missing", "absent", "excused"];
const PLAN_T = ["annual", "semester", "monthly", "weekly", "daily", "lesson"];
const EXAM_T = ["monthly", "participation", "homework", "semester", "final", "other"];

async function upsertAttendance(ctx: any, d: any, base: any, recordId: any) {
  const cls = await ctx.owned("classes", d.class_id, "الصف");
  const subj = await ctx.owned("subjects", d.subject_id, "المادة");
  if (!cls || !subj) err(422, "الصف والمادة مطلوبان");
  if (!(ctx.has("attendance.manage") || (ctx.has("attendance.record") && ctx.canPair(cls.id, subj.id))))
    err(403, "لا تملك صلاحية رصد حضور هذا الصف");
  const st = await ctx.owned("students", d.student_id, "الطالب");
  const en = await q(db.from("student_enrollments").select("id").eq("student_id", st.id).eq("class_id", cls.id).eq("status", "active").limit(1));
  if (!en.length) err(422, "الطالب غير مسجل في هذا الصف");
  if (!ATT.includes(d.status)) err(422, "حالة حضور غير صالحة");
  if (!d.day) err(422, "التاريخ مطلوب");
  const day = String(d.day).slice(0, 10);
  let obj = await one("attendance", { student_id: st.id, day, subject_id: subj.id });
  if (obj) {
    if (obj.status === d.status && (obj.note ?? "") === (d.note ?? "")) return obj;
    checkVersion(obj, base);
    return await q(db.from("attendance").update({ status: d.status, note: d.note ?? null, recorded_by: ctx.user.id, version: obj.version + 1 })
      .eq("id", obj.id).select().single());
  }
  obj = await q(db.from("attendance").insert({ id: recordId || uid(), school_id: ctx.school.id, class_id: cls.id, subject_id: subj.id,
    student_id: st.id, day, status: d.status, note: d.note ?? null, recorded_by: ctx.user.id }).select().single());
  return obj;
}

async function upsertMark(ctx: any, d: any, base: any, recordId: any) {
  const exam = await ctx.owned("exams", d.exam_id, "الاختبار");
  if (!exam) err(422, "الاختبار مطلوب");
  if (!(ctx.has("marks.review") || (ctx.has("marks.enter") && ctx.canPair(exam.class_id, exam.subject_id))))
    err(403, "لا تملك صلاحية رصد درجات هذه المادة");
  const st = await ctx.owned("students", d.student_id, "الطالب");
  const status = d.mark_status || "entered";
  if (!MARK_ST.includes(status)) err(422, "حالة الدرجة غير صالحة");
  let mark: number | null = null;
  if (status === "entered") {
    if (d.mark === null || d.mark === undefined || d.mark === "") err(422, "أدخل الدرجة أو اختر حالة (غائب/لم ترصد)");
    mark = Number(d.mark);
    if (Number.isNaN(mark)) err(422, "الدرجة يجب أن تكون رقمًا");
    if (mark < 0 || mark > exam.max_mark) err(422, `الدرجة يجب أن تكون بين 0 و ${exam.max_mark}`);
  }
  const obj = await one("student_marks", { exam_id: exam.id, student_id: st.id });
  if (obj) {
    if (obj.locked || exam.status === "approved") err(409, "الدرجة معتمدة ولا يمكن تعديلها إلا بإعادة فتحها من الإدارة");
    if (obj.mark === mark && obj.mark_status === status) return obj;
    checkVersion(obj, base);
    await db.from("mark_history").insert({ school_id: ctx.school.id, mark_id: obj.id, old_mark: obj.mark, new_mark: mark,
      old_status: obj.mark_status, new_status: status, changed_by: ctx.user.id });
    return await q(db.from("student_marks").update({ mark, mark_status: status, entered_by: ctx.user.id, version: obj.version + 1 })
      .eq("id", obj.id).select().single());
  }
  if (exam.status === "approved") err(409, "الاختبار معتمد ولا يقبل درجات جديدة");
  return await q(db.from("student_marks").insert({ id: recordId || uid(), school_id: ctx.school.id, exam_id: exam.id,
    student_id: st.id, mark, mark_status: status, entered_by: ctx.user.id }).select().single());
}

async function createExam(ctx: any, d: any, recordId: any) {
  if (recordId) {
    const ex = await one("exams", { id: recordId });
    if (ex) { if (ex.school_id !== ctx.school.id) err(404, "الاختبار غير موجود"); return ex; }
  }
  const cls = await ctx.owned("classes", d.class_id, "الصف");
  const subj = await ctx.owned("subjects", d.subject_id, "المادة");
  if (!cls || !subj) err(422, "الصف والمادة مطلوبان");
  if (!(ctx.has("exams.manage") || (ctx.has("marks.enter") && ctx.canPair(cls.id, subj.id))))
    err(403, "لا تملك صلاحية إنشاء اختبار لهذه المادة");
  if (!EXAM_T.includes(d.exam_type)) err(422, "نوع الاختبار غير صالح");
  const max = Number(d.max_mark);
  if (!(max > 0 && max <= 1000)) err(422, "الدرجة العظمى غير صالحة");
  if (!String(d.name ?? "").trim()) err(422, "اسم الاختبار مطلوب");
  const e = await q(db.from("exams").insert({ id: recordId || uid(), school_id: ctx.school.id, year_id: cls.year_id, class_id: cls.id,
    subject_id: subj.id, name: String(d.name).trim().slice(0, 200), exam_type: d.exam_type, max_mark: max,
    exam_date: d.exam_date ? String(d.exam_date).slice(0, 10) : null, status: "open", created_by: ctx.user.id }).select().single());
  await audit(ctx.user.id, "exam", ctx.school.id, "exam", e.id, { detail: e.name });
  return e;
}

async function upsertPlan(ctx: any, d: any, base: any, recordId: any) {
  ctx.need("plans.own");
  if (!PLAN_T.includes(d.plan_type)) err(422, "نوع الخطة غير صالح");
  if (!String(d.title ?? "").trim()) err(422, "عنوان الخطة مطلوب");
  if (d.subject_id) await ctx.owned("subjects", d.subject_id, "المادة");
  if (d.class_id) await ctx.owned("classes", d.class_id, "الصف");
  const fields = { plan_type: d.plan_type, title: String(d.title).trim().slice(0, 300), subject_id: d.subject_id || null,
    class_id: d.class_id || null, plan_date: d.plan_date ? String(d.plan_date).slice(0, 10) : null, content: d.content || {} };
  const obj = recordId ? await one("lesson_plans", { id: recordId }) : null;
  if (obj) {
    if (obj.school_id !== ctx.school.id || obj.teacher_user_id !== ctx.user.id) err(403, "لا يمكنك تعديل خطة معلم آخر");
    if (obj.status === "approved") err(409, "الخطة معتمدة من الإدارة ولا يمكن تعديلها");
    checkVersion(obj, base);
    const r = await q(db.from("lesson_plans").update({ ...fields, version: obj.version + 1 }).eq("id", obj.id).select().single());
    await audit(ctx.user.id, "plan", ctx.school.id, "lesson_plan", r.id, { detail: r.title });
    return r;
  }
  const r = await q(db.from("lesson_plans").insert({ id: recordId || uid(), school_id: ctx.school.id, teacher_user_id: ctx.user.id,
    status: "draft", ...fields }).select().single());
  await audit(ctx.user.id, "plan", ctx.school.id, "lesson_plan", r.id, { detail: r.title });
  return r;
}

async function submit(ctx: any, d: any, recordId: any) {
  const kind = d.kind;
  if (!["grades", "attendance", "lesson_plan", "report"].includes(kind)) err(422, "نوع الإرسالية غير صالح");
  if (kind === "grades") {
    const exam = await ctx.owned("exams", d.ref_id, "الاختبار");
    if (!(ctx.has("marks.view_all") || ctx.has("exams.manage") || ctx.canPair(exam.class_id, exam.subject_id)))
      err(403, "لا تملك صلاحية إرسال درجات هذا الاختبار");
  } else if (kind === "lesson_plan") {
    const plan = await ctx.owned("lesson_plans", d.ref_id, "الخطة");
    if (plan.teacher_user_id !== ctx.user.id) err(403, "لا يمكنك إرسال خطة معلم آخر");
  }
  let obj = recordId ? await one("submissions", { id: recordId }) : null;
  let action = "submission";
  if (obj) {
    if (obj.school_id !== ctx.school.id || obj.teacher_user_id !== ctx.user.id) err(403, "لا يمكنك تعديل إرسالية معلم آخر");
    if (["submitted", "resubmitted", "under_review"].includes(obj.status)) return obj;
    if (obj.status !== "returned") err(409, "لا يمكن إعادة إرسال إرسالية معتمدة أو مؤرشفة");
    obj = await q(db.from("submissions").update({ status: "resubmitted", note: d.note ?? null, submitted_at: now(), version: obj.version + 1 })
      .eq("id", obj.id).select().single());
    action = "resubmission";
  } else {
    obj = await q(db.from("submissions").insert({ id: recordId || uid(), school_id: ctx.school.id, teacher_user_id: ctx.user.id,
      kind, ref_id: d.ref_id ?? null, title: String(d.title || kind).slice(0, 300), note: d.note ?? null, status: "submitted",
      submitted_at: now() }).select().single());
  }
  if (kind === "lesson_plan") await db.from("lesson_plans").update({ status: "submitted" }).eq("id", d.ref_id);
  await audit(ctx.user.id, "submission", ctx.school.id, "submission", obj.id, { detail: obj.title, kind });
  for (const u of await usersWithPerm(ctx.school.id, "submissions.review")) {
    await notify(u, action === "submission" ? "إرسالية جديدة من معلم" : "أعاد معلم إرسالية بعد التعديل",
      `${ctx.user.full_name}: ${obj.title}`, ctx.school.id, "submission", obj.id);
  }
  return obj;
}

async function sendMessage(ctx: any, d: any, recordId: any) {
  ctx.need("messages.send");
  if (recordId) {
    const ex = await one("messages", { id: recordId });
    if (ex) { if (ex.sender_id !== ctx.user.id) err(403, "غير مصرح"); return ex; }
  }
  const mem = await one("user_school_memberships", { user_id: d.recipient_id, school_id: ctx.school.id });
  if (!mem) err(422, "المستلم ليس من هذه المدرسة");
  if (ctx.isTeacher && mem.role_code === "teacher") err(403, "المراسلات الرسمية تكون مع إدارة المدرسة");
  let att = d.attachment ?? null;
  if (att) {
    if (!att.file_id) err(422, "المرفق لم يُرفع بعد");
    const f = await one("chat_files", { id: att.file_id });
    if (!f || f.school_id !== ctx.school.id || f.uploader_id !== ctx.user.id) err(422, "مرفق غير صالح");
    att = { file_id: f.id, kind: att.kind, name: f.name, size: f.size, seconds: att.seconds ?? null };
  }
  const m = await q(db.from("messages").insert({ id: recordId || uid(), school_id: ctx.school.id, sender_id: ctx.user.id,
    recipient_id: d.recipient_id, subject: String(d.subject ?? "").slice(0, 300), body: String(d.body ?? ""), attachment: att })
    .select().single());
  await notify(d.recipient_id, "رسالة جديدة", `${ctx.user.full_name}: ${m.body.slice(0, 80)}`, ctx.school.id, "message", m.id);
  await audit(ctx.user.id, "message", ctx.school.id, "message", m.id, { detail: "" });
  return m;
}

const HANDLERS: Record<string, (ctx: any, op: any) => Promise<any>> = {
  attendance: (c, o) => upsertAttendance(c, o.data, o.base_version, o.record_id),
  mark: (c, o) => upsertMark(c, o.data, o.base_version, o.record_id),
  lesson_plan: (c, o) => upsertPlan(c, o.data, o.base_version, o.record_id),
  submission: (c, o) => submit(c, o.data, o.record_id),
  message: (c, o) => sendMessage(c, o.data, o.record_id),
  exam: (c, o) => createExam(c, o.data, o.record_id),
};

// ------------------------------------------------------------------ sync
async function push(P: any, body: any) {
  const results: any[] = [];
  const stats = { accepted: 0, rejected: 0, conflicts: 0, duplicates: 0 };
  const cache = new Map<string, any>();
  const touched = new Map<string, number>(); // activity summary per school
  for (const op of (body.operations ?? []).slice(0, 500)) {
    const prev = await one("processed_operations", { op_id: op.op_id });
    if (prev) {
      if (prev.user_id !== P.user.id) { results.push({ op_id: op.op_id, status: "rejected", error: "معرف عملية غير صالح" }); stats.rejected++; continue; }
      stats.duplicates++; results.push({ ...prev.result, op_id: op.op_id, duplicate: true }); continue;
    }
    const res: any = { op_id: op.op_id };
    try {
      if (!HANDLERS[op.entity] || (op.action ?? "upsert") !== "upsert") err(422, "نوع عملية غير مدعوم");
      if (!cache.has(op.school_id)) cache.set(op.school_id, await schoolCtx(op.school_id, P));
      const obj = await HANDLERS[op.entity](cache.get(op.school_id), op);
      Object.assign(res, { status: "accepted", record_id: obj.id, server_version: obj.version ?? null, record: obj });
      stats.accepted++;
      if (op.entity === "attendance" || op.entity === "mark") touched.set(op.school_id + "|" + op.entity, (touched.get(op.school_id + "|" + op.entity) ?? 0) + 1);
    } catch (e) {
      if (e instanceof Conflict) {
        await db.from("conflict_log").insert({ school_id: op.school_id, entity: op.entity, record_id: e.server.id, op_id: op.op_id,
          user_id: P.user.id, client_base_version: op.base_version ?? null, server_version: e.server.version, client_data: op.data,
          server_data: e.server, status: "open" });
        Object.assign(res, { status: "conflict", record_id: e.server.id, server_version: e.server.version, record: e.server,
          error: "تعارض: عُدّل السجل في الخادم بعد آخر تحميل. أحيل للإدارة للمراجعة" });
        stats.conflicts++;
      } else if (e instanceof HttpErr && e.status < 500) {
        Object.assign(res, { status: "rejected", error: e.message, http_status: e.status }); stats.rejected++;
      } else {
        results.push({ ...res, status: "error", error: "خطأ مؤقت في الخادم" }); continue;
      }
    }
    await db.from("processed_operations").insert({ op_id: op.op_id, user_id: P.user.id, school_id: op.school_id, device_id: body.device_id ?? null,
      entity: op.entity, record_id: res.record_id ?? null, status: res.status, result: res, client_created_at: op.created_at ?? null });
    results.push(res);
  }
  for (const [k, n] of touched) {
    const [sid, ent] = k.split("|");
    await audit(P.user.id, ent === "mark" ? "marks" : "attendance", sid, ent, undefined, { detail: ent === "mark" ? `${n} درجة` : `${n} سجل حضور` });
  }
  await db.from("sync_log").insert({ user_id: P.user.id, device_id: body.device_id ?? P.dev, direction: "push", ...stats });
  return { results, stats, server_time: now() };
}

async function pull(P: any, schoolId: string, since: string | null) {
  const ctx: any = await schoolCtx(schoolId, P);
  const cursor = now();
  const sEff = since ? new Date(new Date(since + "Z").getTime() - 5000).toISOString().replace("Z", "") : null;
  const ch = (b: any) => (sEff ? b.gte("updated_at", sEff) : b);
  const sid = schoolId;
  const teacherOnly = !(ctx.has("students.view") || ctx.has("attendance.view_all"));
  const allClasses = await q(db.from("classes").select("*").eq("school_id", sid));
  const classIds: string[] = teacherOnly ? [...ctx.classIds] : allClasses.map((c: any) => c.id);
  const subjIds = new Set([...ctx.pairs].map((p: string) => p.split("|")[1]));
  const visible = await ctx.visibleStudentIds();
  const allStudentIds = visible === null ? (await q(db.from("students").select("id").eq("school_id", sid))).map((r: any) => r.id) : visible;
  const none = ["-"];
  let students = await q(ch(db.from("students").select("*").eq("school_id", sid).in("id", allStudentIds.length ? allStudentIds : none)));
  let exams = await q(db.from("exams").select("*").eq("school_id", sid).in("class_id", classIds.length ? classIds : none));
  if (teacherOnly) exams = exams.filter((e: any) => ctx.canPair(e.class_id, e.subject_id));
  const examIds = exams.map((e: any) => e.id);
  let attQ = db.from("attendance").select("*").eq("school_id", sid).in("class_id", classIds.length ? classIds : none);
  if (teacherOnly) attQ = attQ.in("subject_id", subjIds.size ? [...subjIds] : none);
  if (!since) attQ = attQ.gte("day", new Date(Date.now() - 120 * 864e5).toISOString().slice(0, 10));
  const mySubs = await q(db.from("submissions").select("*").eq("school_id", sid).eq("teacher_user_id", P.user.id));
  const reads = new Set((await q(db.from("announcement_reads").select("announcement_id").eq("user_id", P.user.id))).map((r: any) => r.announcement_id));
  const anns = (await q(ch(db.from("announcements").select("*").eq("school_id", sid))))
    .filter((a: any) => !a.audience?.length || a.audience.includes(P.user.id) || ctx.has("announcements.send"));
  const members = await q(db.from("user_school_memberships").select("user_id,role_code,status").eq("school_id", sid).eq("status", "active"));
  const users = await q(db.from("users").select("id,full_name,last_seen").in("id", members.map((m: any) => m.user_id)));
  const uname = new Map(users.map((u: any) => [u.id, u]));
  const staff = members.filter((m: any) => !(ctx.isTeacher && m.role_code === "teacher" && m.user_id !== P.user.id))
    .map((m: any) => ({ id: m.user_id, full_name: (uname.get(m.user_id) as any)?.full_name, role: m.role_code,
      last_seen: (uname.get(m.user_id) as any)?.last_seen, school_id: sid }));
  let actQ = db.from("audit_log").select("*").eq("school_id", sid)
    .in("action", ["attendance", "marks", "exam", "submission", "plan", "message", "approved", "returned"])
    .order("created_at", { ascending: false }).limit(300);
  if (!ctx.has("submissions.review")) actQ = actQ.eq("user_id", P.user.id);
  const activity = (await q(actQ)).map((a: any) => ({ id: a.id, school_id: sid, user_id: a.user_id,
    user_name: (uname.get(a.user_id) as any)?.full_name, action: a.action, detail: a.details?.detail ?? "", created_at: a.created_at }));
  const out = {
    server_time: cursor, full: !since,
    school: { ...ctx.school, my_role: ctx.role, my_permissions: [...ctx.perms].sort() },
    years: await q(db.from("academic_years").select("*").eq("school_id", sid)),
    terms: await q(db.from("academic_terms").select("*").eq("school_id", sid)),
    grades: await q(db.from("grades").select("*").eq("school_id", sid)),
    classes: allClasses.filter((c: any) => classIds.includes(c.id)),
    subjects: (await q(db.from("subjects").select("*").eq("school_id", sid))).filter((s: any) => !teacherOnly || subjIds.has(s.id)),
    assignments: await q(db.from("teacher_assignments").select("*").eq("school_id", sid).eq("teacher_user_id", P.user.id).eq("active", true)),
    visible_student_ids: allStudentIds, visible_exam_ids: examIds, students,
    enrollments: await q(ch(db.from("student_enrollments").select("*").eq("school_id", sid).in("class_id", classIds.length ? classIds : none))),
    exams: exams.filter((e: any) => !sEff || e.updated_at >= sEff),
    marks: await q(ch(db.from("student_marks").select("*").in("exam_id", examIds.length ? examIds : none))),
    attendance: await q(ch(attQ)),
    plans: await q(ch(db.from("lesson_plans").select("*").eq("school_id", sid).eq("teacher_user_id", P.user.id))),
    submissions: mySubs.filter((x: any) => !sEff || x.updated_at >= sEff),
    reviews: (await q(db.from("submission_reviews").select("*").in("submission_id", mySubs.length ? mySubs.map((x: any) => x.id) : none)))
      .filter((r: any) => !sEff || r.created_at >= sEff),
    announcements: anns.map((a: any) => ({ ...a, read: reads.has(a.id) })),
    messages: await q(ch(db.from("messages").select("*").eq("school_id", sid).or(`sender_id.eq.${P.user.id},recipient_id.eq.${P.user.id}`))),
    notifications: await q(ch(db.from("notifications").select("*").eq("user_id", P.user.id).eq("school_id", sid))),
    timetable: await q(db.from("timetables").select("*").eq("school_id", sid)
      .or(`teacher_user_id.eq.${P.user.id},class_id.in.(${(classIds.length ? classIds : none).join(",")})`)),
    library: [], staff, activity,
  };
  await db.from("sync_log").insert({ user_id: P.user.id, device_id: P.dev, direction: "pull", accepted: 0, rejected: 0, conflicts: 0, duplicates: 0 });
  return out;
}

// ------------------------------------------------------------------ submissions & review
async function examMarks(ctx: any, examId: string) {
  const e = await ctx.owned("exams", examId, "الاختبار");
  if (!(ctx.has("marks.view_all") || ctx.canPair(e.class_id, e.subject_id))) err(403, "لا تملك صلاحية عرض هذه الدرجات");
  const enr = await q(db.from("student_enrollments").select("student_id").eq("class_id", e.class_id).eq("status", "active"));
  const st = await q(db.from("students").select("id,student_no,full_name").in("id", enr.length ? enr.map((x: any) => x.student_id) : ["-"]));
  const marks = new Map((await q(db.from("student_marks").select("*").eq("exam_id", e.id))).map((m: any) => [m.student_id, m]));
  const rows = st.sort((a: any, b: any) => a.full_name.localeCompare(b.full_name, "ar")).map((s: any) => {
    const m: any = marks.get(s.id);
    return { student_id: s.id, student_no: s.student_no, name: s.full_name, mark: m?.mark ?? null, mark_status: m?.mark_status ?? "missing",
      version: m?.version ?? null, locked: m?.locked ?? false, id: m?.id ?? null };
  });
  const missing = rows.filter((r: any) => r.mark === null && r.mark_status === "missing").length;
  return { exam: e, rows, incomplete: missing > 0, missing_count: missing };
}

async function reviewSubmission(ctx: any, subId: string, action: string, comment: string | null) {
  ctx.need("submissions.review");
  const s = await ctx.owned("submissions", subId, "الإرسالية");
  const tr: Record<string, [string[], string]> = {
    start_review: [["submitted", "resubmitted"], "under_review"],
    approve: [["submitted", "resubmitted", "under_review"], "approved"],
    return: [["submitted", "resubmitted", "under_review"], "returned"],
    archive: [["approved", "returned"], "archived"],
  };
  if (!tr[action]) err(422, "إجراء غير صالح");
  const [allowed, next] = tr[action];
  if (!allowed.includes(s.status)) err(409, "لا يمكن تنفيذ هذا الإجراء على هذه الإرسالية");
  if (action === "return" && !(comment ?? "").trim()) err(422, "يرجى كتابة سبب الإعادة للمعلم");
  const updated = await q(db.from("submissions").update({ status: next, version: s.version + 1 }).eq("id", s.id).select().single());
  await db.from("submission_reviews").insert({ school_id: ctx.school.id, submission_id: s.id, reviewer_id: ctx.user.id, action, comment });
  if (s.kind === "grades" && action === "approve" && s.ref_id) {
    await db.from("exams").update({ status: "approved" }).eq("id", s.ref_id);
    const ms = await q(db.from("student_marks").select("id,version").eq("exam_id", s.ref_id));
    for (const m of ms) await db.from("student_marks").update({ locked: true, version: m.version + 1 }).eq("id", m.id);
  }
  if (s.kind === "lesson_plan" && s.ref_id && (next === "approved" || next === "returned")) {
    const p = await one("lesson_plans", { id: s.ref_id });
    if (p) await db.from("lesson_plans").update({ status: next, admin_feedback: comment ?? p.admin_feedback, version: p.version + 1 }).eq("id", p.id);
  }
  if (next === "approved" || next === "returned") await audit(ctx.user.id, next, ctx.school.id, "submission", s.id, { detail: s.title });
  const label: Record<string, string> = { approved: "تم اعتماد إرساليتك", returned: "أعيدت إرساليتك للتعديل",
    under_review: "إرساليتك قيد المراجعة", archived: "تمت أرشفة إرساليتك" };
  await notify(s.teacher_user_id, label[next], s.title + (comment ? " — " + comment : ""), ctx.school.id, "review", s.id);
  return updated;
}

// ------------------------------------------------------------------ administration from the phone
async function adminOverview(ctx: any) {
  ctx.need("users.manage", "structure.manage");
  const sid = ctx.school.id;
  const mems = await q(db.from("user_school_memberships").select("*").eq("school_id", sid));
  const users = await q(db.from("users").select("id,username,full_name,status,last_seen").in("id", mems.length ? mems.map((m: any) => m.user_id) : ["-"]));
  const um = new Map(users.map((u: any) => [u.id, u]));
  const enr = await q(db.from("student_enrollments").select("class_id").eq("school_id", sid).eq("status", "active"));
  const counts: Record<string, number> = {};
  for (const e of enr) counts[e.class_id] = (counts[e.class_id] ?? 0) + 1;
  return {
    school: ctx.school,
    users: mems.map((m: any) => ({ ...(um.get(m.user_id) as any), role: m.role_code, membership_status: m.status })),
    grades: await q(db.from("grades").select("*").eq("school_id", sid).order("level")),
    classes: (await q(db.from("classes").select("*").eq("school_id", sid))).map((c: any) => ({ ...c, students: counts[c.id] ?? 0 })),
    subjects: await q(db.from("subjects").select("*").eq("school_id", sid)),
    assignments: await q(db.from("teacher_assignments").select("*").eq("school_id", sid).eq("active", true)),
  };
}

async function createStaff(ctx: any, d: any) {
  ctx.need("users.manage");
  const role = d.role || "teacher";
  if (!["teacher", "deputy", "student_affairs", "exam_officer", "accountant", "principal"].includes(role)) err(422, "دور غير صالح");
  const username = String(d.username ?? "").trim().toLowerCase();
  if (!/^[a-z0-9_.@-]{3,40}$/.test(username)) err(422, "اسم المستخدم: 3 أحرف إنجليزية أو أرقام على الأقل بدون مسافات");
  if (!String(d.full_name ?? "").trim()) err(422, "الاسم مطلوب");
  if (await one("users", { username })) err(409, "اسم المستخدم مستخدم مسبقًا");
  const code = newCode();
  const u = await q(db.from("users").insert({ username, full_name: String(d.full_name).trim(), status: "pending",
    activation_code_hash: await hashCode(code), activation_expires: new Date(Date.now() + 7 * 864e5).toISOString().replace("Z", ""),
    is_super: false, is_demo: false }).select().single());
  await q(db.from("user_school_memberships").insert({ user_id: u.id, school_id: ctx.school.id, role_code: role, status: "active" }));
  if (role === "teacher") await db.from("teachers").insert({ school_id: ctx.school.id, user_id: u.id });
  await audit(ctx.user.id, "user.create", ctx.school.id, "user", u.id, { role });
  return { user: { id: u.id, username, full_name: u.full_name, role }, activation_code: code };
}

async function resetUser(ctx: any, userId: string) {
  ctx.need("users.manage");
  const mem = await one("user_school_memberships", { user_id: userId, school_id: ctx.school.id });
  if (!mem) err(404, "المستخدم ليس من هذه المدرسة");
  if (userId === ctx.user.id) err(422, "لا يمكنك إعادة تعيين حسابك من هنا");
  const u = await one("users", { id: userId });
  const code = newCode();
  await q(db.from("users").update({ activation_code_hash: await hashCode(code), password_hash: null, status: "pending",
    activation_expires: new Date(Date.now() + 7 * 864e5).toISOString().replace("Z", ""), token_version: u.token_version + 1 }).eq("id", userId));
  await audit(ctx.user.id, "user.reset", ctx.school.id, "user", userId);
  return { activation_code: code, username: u.username };
}

async function setMemberStatus(ctx: any, userId: string, status: string) {
  ctx.need("users.manage");
  if (!["active", "suspended"].includes(status)) err(422, "حالة غير صالحة");
  if (userId === ctx.user.id) err(422, "لا يمكنك إيقاف نفسك");
  await q(db.from("user_school_memberships").update({ status }).eq("user_id", userId).eq("school_id", ctx.school.id));
  const u = await one("users", { id: userId });
  await db.from("users").update({ token_version: u.token_version + 1 }).eq("id", userId);
  return { ok: true };
}

async function createClass(ctx: any, d: any) {
  ctx.need("structure.manage");
  const lv = Number(d.level);
  const g = await one("grades", { school_id: ctx.school.id, level: lv });
  if (!g) err(422, "المستوى غير صالح (1-12)");
  const y = (await q(db.from("academic_years").select("*").eq("school_id", ctx.school.id).eq("is_current", true).limit(1)))[0];
  const section = String(d.section || "أ").trim().slice(0, 20);
  return await q(db.from("classes").insert({ school_id: ctx.school.id, grade_id: g.id, year_id: y.id, section,
    name: `${g.name} - ${section}`, room: d.room ?? null }).select().single());
}

async function createSubject(ctx: any, d: any) {
  ctx.need("structure.manage");
  const name = String(d.name ?? "").trim();
  if (!name) err(422, "اسم المادة مطلوب");
  if (await one("subjects", { school_id: ctx.school.id, name })) err(409, "المادة موجودة مسبقًا");
  return await q(db.from("subjects").insert({ school_id: ctx.school.id, name }).select().single());
}

async function createStudents(ctx: any, d: any) {
  ctx.need("students.manage");
  const cls = await ctx.owned("classes", d.class_id, "الصف");
  const names: string[] = String(d.names ?? d.full_name ?? "").split(/\n|،|,/).map((s) => s.trim()).filter(Boolean);
  if (!names.length) err(422, "أدخل اسم طالب واحد على الأقل");
  const count = (await q(db.from("students").select("id").eq("school_id", ctx.school.id))).length;
  const out = [];
  let n = count;
  for (const name of names.slice(0, 200)) {
    n++;
    const st = await q(db.from("students").insert({ school_id: ctx.school.id, full_name: name.slice(0, 200),
      student_no: `S-${String(n).padStart(4, "0")}`, gender: d.gender ?? null, status: "active", enrollment_date: today() }).select().single());
    await q(db.from("student_enrollments").insert({ school_id: ctx.school.id, student_id: st.id, class_id: cls.id, year_id: cls.year_id,
      status: "active", start_date: today() }));
    out.push(st);
  }
  await audit(ctx.user.id, "student.create", ctx.school.id, "class", cls.id, { n: out.length });
  return { created: out.length };
}

async function createAssignment(ctx: any, d: any) {
  ctx.need("structure.manage");
  const mem = await one("user_school_memberships", { user_id: d.teacher_user_id, school_id: ctx.school.id });
  if (!mem || mem.role_code !== "teacher") err(422, "المستخدم ليس معلمًا في هذه المدرسة");
  await ctx.owned("classes", d.class_id, "الصف");
  await ctx.owned("subjects", d.subject_id, "المادة");
  const ex = await one("teacher_assignments", { teacher_user_id: d.teacher_user_id, class_id: d.class_id, subject_id: d.subject_id });
  if (ex) return await q(db.from("teacher_assignments").update({ active: true, version: ex.version + 1 }).eq("id", ex.id).select().single());
  return await q(db.from("teacher_assignments").insert({ school_id: ctx.school.id, teacher_user_id: d.teacher_user_id,
    class_id: d.class_id, subject_id: d.subject_id, active: true }).select().single());
}

// ------------------------------------------------------------------ router
const J = (data: unknown, status = 200) => new Response(JSON.stringify(data), {
  status, headers: { "content-type": "application/json; charset=utf-8", "access-control-allow-origin": "*" },
});

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, { headers: { "access-control-allow-origin": "*", "access-control-allow-headers": "authorization, content-type",
      "access-control-allow-methods": "GET, POST, PATCH, DELETE, OPTIONS" } });
  }
  const url = new URL(req.url);
  const path = url.pathname.replace(/^.*?\/api(?=\/api\/)/, "");
  const M = req.method;
  const body = async () => { try { return await req.json(); } catch { return {}; } };
  const m = (re: RegExp) => path.match(re);
  try {
    if (path === "/api/health") return J({ status: "ok", database: true, server_time: now() });

    if (path === "/api/auth/login" && M === "POST") {
      const b = await body();
      const u = await one("users", { username: String(b.username ?? "").trim().toLowerCase() });
      if (!u || !u.password_hash || !bcrypt.compareSync(String(b.password ?? ""), u.password_hash)) {
        await audit(u?.id ?? null, "auth.login_failed", null, undefined, undefined, { username: b.username });
        err(401, "اسم المستخدم أو كلمة المرور غير صحيحة");
      }
      if (u.status === "pending") err(403, "الحساب غير مفعل بعد. استخدم رمز التفعيل");
      if (u.status !== "active") err(403, "الحساب موقوف. تواصل مع الإدارة");
      await registerDevice(u, b.device_id, b.device_name);
      await db.from("users").update({ last_login_at: now(), last_seen: now() }).eq("id", u.id);
      return J(await sessionPayload(u, b.device_id ?? null));
    }
    if (path === "/api/auth/activate" && M === "POST") {
      const b = await body();
      const u = await one("users", { username: String(b.username ?? "").trim().toLowerCase() });
      if (!u || !u.activation_code_hash || u.activation_code_hash !== await hashCode(String(b.activation_code ?? "")) ||
          (u.activation_expires && new Date(u.activation_expires + "Z") < new Date())) err(400, "رمز التفعيل غير صحيح أو منتهي الصلاحية");
      if (u.status === "suspended") err(403, "الحساب موقوف");
      const prob = pwProblem(String(b.new_password ?? ""));
      if (prob) err(422, prob);
      const upd = await q(db.from("users").update({ password_hash: bcrypt.hashSync(String(b.new_password), 10), activation_code_hash: null,
        activation_expires: null, status: "active", token_version: u.token_version + 1, last_seen: now() }).eq("id", u.id).select().single());
      await registerDevice(upd, b.device_id, b.device_name);
      await audit(u.id, "auth.activate", null);
      return J(await sessionPayload(upd, b.device_id ?? null));
    }
    if (path === "/api/auth/refresh" && M === "POST") {
      const b = await body();
      let p: any;
      try { p = (await jwtVerify(String(b.refresh_token ?? ""), KEY)).payload; } catch { err(401, "انتهت الجلسة، سجل الدخول مجددًا"); }
      if (p.typ !== "refresh") err(401, "رمز غير صالح");
      const u = await one("users", { id: p.sub });
      if (!u || u.token_version !== p.tv || u.status !== "active") err(401, "انتهت الجلسة، سجل الدخول مجددًا");
      if (p.dev) {
        const d = await one("devices", { user_id: u.id, device_id: p.dev });
        if (d?.revoked) err(401, "تم إلغاء صلاحية هذا الجهاز " + (d.wipe_requested ? "[DEVICE_WIPE]" : "[DEVICE_REVOKED]"));
      }
      return J(await sessionPayload(u, p.dev ?? null));
    }
    if (path === "/api/auth/change-password" && M === "POST") {
      const P = await principal(req);
      const b = await body();
      if (!P.user.password_hash || !bcrypt.compareSync(String(b.old_password ?? ""), P.user.password_hash)) err(400, "كلمة المرور الحالية غير صحيحة");
      const prob = pwProblem(String(b.new_password ?? ""));
      if (prob) err(422, prob);
      const u = await q(db.from("users").update({ password_hash: bcrypt.hashSync(String(b.new_password), 10), token_version: P.user.token_version + 1 })
        .eq("id", P.user.id).select().single());
      return J(await sessionPayload(u, P.dev));
    }

    const P = await principal(req);
    if (path === "/api/sync/push" && M === "POST") return J(await push(P, await body()));
    if (path === "/api/sync/pull" && M === "GET") return J(await pull(P, url.searchParams.get("school_id") ?? "", url.searchParams.get("since")));

    const sm = m(/^\/api\/schools\/([^/]+)(\/.*)?$/);
    if (!sm) err(404, "غير موجود");
    const ctx: any = await schoolCtx(sm![1], P);
    const sub = sm![2] ?? "";
    let mm: RegExpMatchArray | null;

    if (sub === "/dashboard") {
      const sid = ctx.school.id;
      const cnt = async (b: any) => ((await q(b)) as any[]).length;
      return J({
        role: ctx.role,
        students: await cnt(db.from("students").select("id").eq("school_id", sid).eq("status", "active")),
        teachers: await cnt(db.from("user_school_memberships").select("id").eq("school_id", sid).eq("role_code", "teacher")),
        pending_submissions: await cnt(db.from("submissions").select("id").eq("school_id", sid).in("status", ["submitted", "resubmitted", "under_review"])),
        activity_today: await cnt(db.from("audit_log").select("id").eq("school_id", sid).gte("created_at", today())),
      });
    }
    if (sub === "/submissions" && M === "GET") {
      let b = db.from("submissions").select("*").eq("school_id", ctx.school.id).order("submitted_at", { ascending: false });
      if (!ctx.has("submissions.review")) b = b.eq("teacher_user_id", ctx.user.id);
      const rows = await q(b);
      const us = await q(db.from("users").select("id,full_name").in("id", rows.length ? [...new Set(rows.map((r: any) => r.teacher_user_id))] : ["-"]));
      const nm = new Map(us.map((u: any) => [u.id, u.full_name]));
      return J(rows.map((r: any) => ({ ...r, teacher_name: nm.get(r.teacher_user_id) })));
    }
    if ((mm = sub.match(/^\/submissions\/([^/]+)$/)) && M === "GET") {
      const s = await ctx.owned("submissions", mm[1], "الإرسالية");
      if (!ctx.has("submissions.review") && s.teacher_user_id !== ctx.user.id) err(403, "لا يمكنك الاطلاع على إرسالية معلم آخر");
      const out: any = { ...s, reviews: await q(db.from("submission_reviews").select("*").eq("submission_id", s.id).order("created_at")) };
      if (s.kind === "grades" && s.ref_id) out.content = await examMarks(ctx, s.ref_id);
      if (s.kind === "lesson_plan" && s.ref_id) out.content = await one("lesson_plans", { id: s.ref_id });
      return J(out);
    }
    if ((mm = sub.match(/^\/submissions\/([^/]+)\/review$/)) && M === "POST") {
      const b = await body();
      return J(await reviewSubmission(ctx, mm[1], b.action, b.comment ?? null));
    }
    if ((mm = sub.match(/^\/messages\/([^/]+)\/read$/)) && M === "POST") {
      const msg = await ctx.owned("messages", mm[1], "الرسالة");
      if (msg.recipient_id !== ctx.user.id) err(403, "غير مصرح");
      if (!msg.read_at) await db.from("messages").update({ read_at: now() }).eq("id", msg.id);
      return J({ ok: true });
    }
    if ((mm = sub.match(/^\/announcements\/([^/]+)\/read$/)) && M === "POST") {
      const a = await ctx.owned("announcements", mm[1], "التعميم");
      if (!(await one("announcement_reads", { announcement_id: a.id, user_id: ctx.user.id })))
        await db.from("announcement_reads").insert({ announcement_id: a.id, user_id: ctx.user.id });
      return J({ ok: true });
    }
    if (sub === "/announcements" && M === "POST") {
      ctx.need("announcements.send");
      const b = await body();
      if (!String(b.title ?? "").trim()) err(422, "العنوان مطلوب");
      const a = await q(db.from("announcements").insert({ school_id: ctx.school.id, kind: b.kind || "announcement", title: String(b.title).slice(0, 300),
        body: String(b.body ?? ""), audience: b.audience ?? [], created_by: ctx.user.id }).select().single());
      const mems = await q(db.from("user_school_memberships").select("user_id").eq("school_id", ctx.school.id).eq("status", "active"));
      for (const x of mems) if (x.user_id !== ctx.user.id && (!a.audience.length || a.audience.includes(x.user_id)))
        await notify(x.user_id, "تعميم جديد", a.title, ctx.school.id, "announcement", a.id);
      return J(a);
    }
    if ((mm = sub.match(/^\/reports\/([a-z]+)$/))) {
      ctx.need("reports.view");
      const sid = ctx.school.id;
      if (mm[1] === "students") {
        const st = await q(db.from("students").select("*").eq("school_id", sid).eq("status", "active").order("full_name"));
        return J({ columns: [{ key: "student_no", label: "الرقم المدرسي" }, { key: "full_name", label: "اسم الطالب" }], rows: st });
      }
      if (mm[1] === "submissions") {
        const rows = await q(db.from("submissions").select("title,status,teacher_user_id").eq("school_id", sid));
        const us = await q(db.from("users").select("id,full_name").in("id", rows.length ? rows.map((r: any) => r.teacher_user_id) : ["-"]));
        const nm = new Map(us.map((u: any) => [u.id, u.full_name]));
        return J({ columns: [{ key: "teacher", label: "المعلم" }, { key: "title", label: "العنوان" }, { key: "status", label: "الحالة" }],
          rows: rows.map((r: any) => ({ ...r, teacher: nm.get(r.teacher_user_id) })) });
      }
      const mems = await q(db.from("user_school_memberships").select("user_id,role_code").eq("school_id", sid));
      const us = await q(db.from("users").select("id,full_name,username").in("id", mems.map((x: any) => x.user_id)));
      const rm = new Map(mems.map((x: any) => [x.user_id, x.role_code]));
      return J({ columns: [{ key: "full_name", label: "الاسم" }, { key: "username", label: "اسم المستخدم" }, { key: "role", label: "الدور" }],
        rows: us.map((u: any) => ({ ...u, role: rm.get(u.id) })) });
    }
    // ---- chat files
    if (sub === "/files" && M === "POST") {
      ctx.need("messages.send");
      const recipient = url.searchParams.get("recipient_id") ?? "";
      const name = (url.searchParams.get("name") ?? "file").replace(/[\\/]/g, "_").slice(0, 200);
      if (!(await one("user_school_memberships", { user_id: recipient, school_id: ctx.school.id }))) err(422, "المستلم ليس من هذه المدرسة");
      const bytes = new Uint8Array(await req.arrayBuffer());
      if (!bytes.length) err(422, "الملف فارغ");
      if (bytes.length > 50 * 1024 * 1024) err(413, "الملف أكبر من 50 ميغابايت");
      const id = uid();
      const objectPath = `${ctx.school.id}/${id}`;
      const mime = req.headers.get("content-type") || "application/octet-stream";
      const up = await db.storage.from(BUCKET).upload(objectPath, bytes, { contentType: mime, upsert: false });
      if (up.error) err(500, "تعذر حفظ الملف: " + up.error.message);
      await q(db.from("chat_files").insert({ id, school_id: ctx.school.id, uploader_id: ctx.user.id, recipient_id: recipient,
        path: objectPath, name, size: bytes.length, mime }));
      return J({ file_id: id, name, size: bytes.length });
    }
    if ((mm = sub.match(/^\/files\/([^/]+)$/)) && M === "GET") {
      const f = await ctx.owned("chat_files", mm[1], "الملف");
      if (f.uploader_id !== ctx.user.id && f.recipient_id !== ctx.user.id) err(403, "غير مصرح");
      const dl = await db.storage.from(BUCKET).download(f.path);
      if (dl.error || !dl.data) err(404, "الملف غير متوفر");
      return new Response(dl.data, { headers: { "content-type": f.mime || "application/octet-stream", "content-length": String(f.size) } });
    }
    // ---- administration from the phone
    if (sub === "/admin/overview") return J(await adminOverview(ctx));
    if (sub === "/admin/staff" && M === "POST") return J(await createStaff(ctx, await body()));
    if ((mm = sub.match(/^\/admin\/users\/([^/]+)\/reset$/)) && M === "POST") return J(await resetUser(ctx, mm[1]));
    if ((mm = sub.match(/^\/admin\/users\/([^/]+)\/status$/)) && M === "POST") return J(await setMemberStatus(ctx, mm[1], (await body()).status));
    if (sub === "/admin/classes" && M === "POST") return J(await createClass(ctx, await body()));
    if (sub === "/admin/subjects" && M === "POST") return J(await createSubject(ctx, await body()));
    if (sub === "/admin/students" && M === "POST") return J(await createStudents(ctx, await body()));
    if (sub === "/admin/assignments" && M === "POST") return J(await createAssignment(ctx, await body()));
    if ((mm = sub.match(/^\/admin\/assignments\/([^/]+)$/)) && M === "DELETE") {
      ctx.need("structure.manage");
      const a = await ctx.owned("teacher_assignments", mm[1], "التكليف");
      await db.from("teacher_assignments").update({ active: false, version: a.version + 1 }).eq("id", a.id);
      return J({ ok: true });
    }
    if (sub === "/admin/school" && M === "POST") {
      ctx.need("school.manage");
      const b = await body();
      const name = String(b.name ?? "").trim();
      if (!name) err(422, "اسم المدرسة مطلوب");
      return J(await q(db.from("schools").update({ name: name.slice(0, 200), district: b.district ?? ctx.school.district })
        .eq("id", ctx.school.id).select().single()));
    }
    err(404, "غير موجود");
  } catch (e) {
    if (e instanceof HttpErr) return J({ detail: e.message }, e.status);
    console.error(e);
    return J({ detail: "خطأ في الخادم" }, 500);
  }
  return J({ detail: "غير موجود" }, 404);
});
