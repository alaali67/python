/* School administration desktop interface (responsive web app, RTL, Arabic/English, light/dark/auto). */
"use strict";
const S = {
  token: localStorage.getItem("tok"), refresh: localStorage.getItem("rtok"),
  user: JSON.parse(localStorage.getItem("user") || "null"), schools: JSON.parse(localStorage.getItem("schools") || "[]"),
  schoolId: localStorage.getItem("sid"), lang: localStorage.getItem("lang") || "ar", theme: localStorage.getItem("theme") || "auto",
  fs: localStorage.getItem("fs") || "15", page: "dashboard", cache: {},
};
const API = localStorage.getItem("api") || "";
const t = (k) => (I18N[S.lang] || I18N.ar)[k] || k;
const st = (k) => (S.lang === "ar" ? STATUS_AR[k] : k) || k || "";
const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));
const $ = (s, r = document) => r.querySelector(s);
const school = () => S.schools.find((x) => x.id === S.schoolId);
const can = (p) => (school()?.permissions || []).includes(p);
const badge = (s) => {
  const cls = { approved: "b-ok", pass: "b-ok", present: "b-ok", active: "b-ok", verified: "b-ok", published: "b-ok",
    returned: "b-bad", fail: "b-bad", absent: "b-bad", suspended: "b-bad", unexcused: "b-bad",
    submitted: "b-info", resubmitted: "b-info", under_review: "b-warn", incomplete: "b-warn", late: "b-warn", pending: "b-warn", unverified: "b-warn" }[s] || "";
  return `<span class="badge ${cls}">${esc(st(s))}</span>`;
};

function applyPrefs() {
  document.documentElement.lang = S.lang;
  document.documentElement.dir = S.lang === "ar" ? "rtl" : "ltr";
  document.documentElement.dataset.theme = S.theme;
  document.documentElement.style.setProperty("--fs", S.fs + "px");
}
function toast(msg, err = false) {
  const el = $("#toast"); el.textContent = msg; el.className = err ? "err" : ""; el.style.display = "block";
  clearTimeout(toast.t); toast.t = setTimeout(() => (el.style.display = "none"), 4500);
}
function saveSession(d) {
  S.token = d.access_token; S.refresh = d.refresh_token; S.user = d.user; S.schools = d.schools;
  if (!S.schools.find((x) => x.id === S.schoolId)) S.schoolId = S.schools[0]?.id || null;
  localStorage.setItem("tok", S.token); localStorage.setItem("rtok", S.refresh);
  localStorage.setItem("user", JSON.stringify(S.user)); localStorage.setItem("schools", JSON.stringify(S.schools));
  if (S.schoolId) localStorage.setItem("sid", S.schoolId);
}
function logout() { ["tok", "rtok", "user", "schools"].forEach((k) => localStorage.removeItem(k)); S.token = null; render(); }

async function api(path, opts = {}, retry = true) {
  const headers = opts.headers || {};
  if (S.token) headers.Authorization = "Bearer " + S.token;
  let body = opts.body;
  if (body && !(body instanceof FormData)) { headers["Content-Type"] = "application/json"; body = JSON.stringify(body); }
  const r = await fetch(API + path, { method: opts.method || (body ? "POST" : "GET"), headers, body });
  if (r.status === 401 && retry && S.refresh && !path.startsWith("/api/auth")) {
    const rr = await fetch(API + "/api/auth/refresh", { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ refresh_token: S.refresh }) });
    if (rr.ok) { saveSession(await rr.json()); return api(path, opts, false); }
    logout(); throw new Error("انتهت الجلسة");
  }
  if (opts.raw) { if (!r.ok) throw new Error((await r.json().catch(() => ({}))).detail || r.statusText); return r; }
  const data = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(typeof data.detail === "string" ? data.detail : JSON.stringify(data.detail || r.statusText));
  return data;
}
const sp = (p) => `/api/schools/${S.schoolId}${p}`;
async function guard(fn) { try { return await fn(); } catch (e) { toast(e.message, true); } }

function table(cols, rows, empty = t("empty")) {
  if (!rows || !rows.length) return `<div class="card muted">${empty}</div>`;
  return `<div class="tablewrap"><table><thead><tr>${cols.map((c) => `<th>${esc(c.l)}</th>`).join("")}</tr></thead><tbody>${rows
    .map((r, i) => `<tr>${cols.map((c) => `<td>${c.f ? c.f(r, i) : esc(r[c.k])}</td>`).join("")}</tr>`).join("")}</tbody></table></div>`;
}
function openModal(html) { $("#modal-body").innerHTML = html; $("#modal").classList.remove("hidden"); }
function closeModal() { $("#modal").classList.add("hidden"); }
/** fields: [{k,l,type,options,req,val}] */
function formModal(title, fields, onSubmit) {
  openModal(`<h2>${esc(title)}</h2><form id="mf">${fields.map((f) => {
    const v = esc(f.val ?? "");
    let inp;
    if (f.type === "select") inp = `<select name="${f.k}" ${f.req ? "required" : ""}>${(f.options || []).map(([a, b]) => `<option value="${esc(a)}" ${String(a) === String(f.val) ? "selected" : ""}>${esc(b)}</option>`).join("")}</select>`;
    else if (f.type === "textarea") inp = `<textarea name="${f.k}" ${f.req ? "required" : ""}>${v}</textarea>`;
    else if (f.type === "file") inp = `<input type="file" name="${f.k}" ${f.accept ? `accept="${f.accept}"` : ""} ${f.req ? "required" : ""}>`;
    else inp = `<input name="${f.k}" type="${f.type || "text"}" value="${v}" ${f.step ? `step="${f.step}"` : ""} ${f.req ? "required" : ""}>`;
    return `<label>${esc(f.l)}</label>${inp}`;
  }).join("")}<div class="toolbar" style="margin-top:14px"><button class="btn">${t("save")}</button><button type="button" class="btn sec" onclick="closeModal()">${t("cancel")}</button></div></form>`);
  $("#mf").onsubmit = async (e) => {
    e.preventDefault();
    const fd = new FormData(e.target), obj = {};
    fields.forEach((f) => { const v = fd.get(f.k); obj[f.k] = f.type === "file" ? v : (v === "" ? null : (f.type === "number" ? Number(v) : v)); });
    await guard(async () => { await onSubmit(obj, fd); closeModal(); });
  };
}
async function lookups(force = false) {
  if (S.cache.sid === S.schoolId && !force) return S.cache;
  const [structure, users] = await Promise.all([api(sp("/structure")), api(sp("/users")).catch(() => [])]);
  S.cache = { sid: S.schoolId, ...structure, users };
  S.cache.className = (id) => (S.cache.classes.find((c) => c.id === id) || {}).name || "";
  S.cache.subjectName = (id) => (S.cache.subjects.find((c) => c.id === id) || {}).name || "";
  S.cache.userName = (id) => (S.cache.users.find((c) => c.id === id) || {}).full_name || "";
  return S.cache;
}
const classOpts = (c) => c.classes.map((x) => [x.id, x.name]);
const subjOpts = (c) => c.subjects.map((x) => [x.id, x.name]);

// ------------------------------------------------------------------ login
function loginView() {
  return `<div class="login card"><div class="logo"><b>${t("app")}</b><span class="muted">${t("admin")}</span></div>
  <div class="tabs"><button class="btn" id="tl">${t("login")}</button><button class="btn sec" id="ta">${t("activate")}</button></div>
  <form id="lf"><label>${t("username")}</label><input name="username" required autocomplete="username">
  <div id="pwrow"><label>${t("password")}</label><input name="password" type="password" autocomplete="current-password"></div>
  <div id="actrow" style="display:none"><label>${t("code")}</label><input name="code"><label>${t("newpw")}</label><input name="newpw" type="password" autocomplete="new-password"></div>
  <div class="toolbar" style="margin-top:14px"><button class="btn" style="flex:1">${t("login")}</button></div></form>
  <div class="toolbar"><button class="btn sec sm" onclick="toggleLang()">${t("lang")}</button>
  <select onchange="setTheme(this.value)">${["auto", "light", "dark"].map((x) => `<option value="${x}" ${S.theme === x ? "selected" : ""}>${t("theme")}: ${t(x)}</option>`).join("")}</select></div></div>`;
}
function bindLogin() {
  let mode = "login";
  const set = (m) => { mode = m; $("#pwrow").style.display = m === "login" ? "" : "none"; $("#actrow").style.display = m === "login" ? "none" : "";
    $("#tl").className = "btn" + (m === "login" ? "" : " sec"); $("#ta").className = "btn" + (m === "act" ? "" : " sec"); };
  $("#tl").onclick = () => set("login"); $("#ta").onclick = () => set("act");
  $("#lf").onsubmit = (e) => { e.preventDefault(); const f = new FormData(e.target);
    guard(async () => {
      const d = mode === "login"
        ? await api("/api/auth/login", { body: { username: f.get("username"), password: f.get("password"), device_id: "web-admin", device_name: "Web" } })
        : await api("/api/auth/activate", { body: { username: f.get("username"), activation_code: f.get("code"), new_password: f.get("newpw"), device_id: "web-admin" } });
      saveSession(d); S.page = d.user.is_super && !d.schools.length ? "schools" : "dashboard"; render();
    });
  };
}
function toggleLang() { S.lang = S.lang === "ar" ? "en" : "ar"; localStorage.setItem("lang", S.lang); render(); }
function setTheme(v) { S.theme = v; localStorage.setItem("theme", v); applyPrefs(); }
function setFs(v) { S.fs = v; localStorage.setItem("fs", v); applyPrefs(); }

// ------------------------------------------------------------------ layout
const NAV = [
  ["dashboard", null], ["submissions", "submissions.review"], ["students", "students.view"], ["staff", "users.manage"],
  ["structure", "structure.manage"], ["assignments", "structure.manage"], ["attendance", "attendance.view_all"],
  ["exams", "marks.view_all"], ["results", "results.manage"], ["plans", "plans.review"], ["timetable", "timetable.manage"],
  ["comms", "announcements.send"], ["library", "library.manage"], ["finance", "finance.view"], ["reports", "reports.view"],
  ["conflicts", "conflicts.resolve"], ["devices", "users.manage"], ["permissions", "users.manage"], ["audit", "audit.view"],
  ["settings", "school.manage"],
];
const SUPER_NAV = [["schools"], ["health"], ["backup"]];
function render() {
  applyPrefs();
  const app = $("#app");
  if (!S.token) { app.innerHTML = loginView(); bindLogin(); return; }
  const sc = school();
  const nav = (sc ? NAV.filter(([k, p]) => !p || can(p) || (k === "results" && can("results.approve"))) : []).map(([k]) => k);
  const snav = S.user?.is_super ? SUPER_NAV.map(([k]) => k) : [];
  if (![...nav, ...snav].includes(S.page)) S.page = nav[0] || snav[0];
  app.innerHTML = `<div class="layout"><aside class="side"><div class="brand"><b>${t("app")}</b><small>${t("admin")}</small></div>
    ${nav.map((k) => `<button class="nav ${S.page === k ? "active" : ""}" data-p="${k}">${t(k)}</button>`).join("")}
    ${snav.length ? `<div class="brand" style="margin-top:10px;border-top:1px solid rgba(255,255,255,.12);padding-top:8px"><small>مدير النظام</small></div>` : ""}
    ${snav.map((k) => `<button class="nav ${S.page === k ? "active" : ""}" data-p="${k}">${t(k)}</button>`).join("")}</aside>
    <div class="main"><div class="topbar"><div class="toolbar" style="margin:0">
    ${S.schools.length ? `<select id="schoolSel">${S.schools.map((s) => `<option value="${s.id}" ${s.id === S.schoolId ? "selected" : ""}>${esc(s.name)} — ${esc(st(s.role))}</option>`).join("")}</select>` : ""}
    ${sc?.is_demo ? `<span class="demo-banner">${t("demo")}</span>` : ""}</div>
    <div class="toolbar" style="margin:0"><span class="muted">${esc(S.user.full_name)}</span>
    <select onchange="setTheme(this.value)">${["auto", "light", "dark"].map((x) => `<option value="${x}" ${S.theme === x ? "selected" : ""}>${t(x)}</option>`).join("")}</select>
    <select onchange="setFs(this.value)" title="${t("fontsize")}">${[13, 15, 17, 19].map((x) => `<option ${String(x) === S.fs ? "selected" : ""}>${x}</option>`).join("")}</select>
    <button class="btn sec sm" onclick="toggleLang()">${t("lang")}</button><button class="btn sec sm" onclick="logout()">${t("logout")}</button></div></div>
    <div class="content" id="page"><p class="muted">${t("loading")}</p></div></div></div><div class="print-area" id="print"></div>${tickerHtml()}`;
  app.querySelectorAll("button.nav").forEach((b) => (b.onclick = () => { S.page = b.dataset.p; render(); }));
  const sel = $("#schoolSel"); if (sel) sel.onchange = () => { S.schoolId = sel.value; localStorage.setItem("sid", S.schoolId); S.cache = {}; render(); };
  guard(() => PAGES[S.page]($("#page")));
}
const QUOTES = ["بالعلم نرتقي، وبالإتقان نبني.", "تعلّم اليوم، لتصنع الغد.", "العلم بداية كل نهضة.", "ازرع معرفةً، واترك أثرًا.",
  "ثمرة العلم حُسن العمل.", "الإدارة أمانة، والقيادة قدوة.", "خطّط بوعي، وأنجز بإتقان.", "وضوح الأهداف يُحسن توجيه الجهود.",
  "بالعدل تُبنى الثقة.", "حُسن التدبير مفتاح الإنجاز.", "عِلمٌ ينير، وإدارةٌ تُثمر.", "نعلّم بإخلاص، ونقود بحكمة."];
function tickerHtml() {
  const seq = QUOTES.map((q) => `<span>${esc(q)}</span><b>✦</b>`).join("");
  return `<div class="ticker" title="إيقاف مؤقت عند المرور"><i>📖</i><div class="ticker-view"><div class="ticker-track">${seq}${seq}</div></div></div>`;
}
const reload = () => guard(() => PAGES[S.page]($("#page")));

// ------------------------------------------------------------------ pages
const PAGES = {};
PAGES.dashboard = async (el) => {
  const d = await api(sp("/dashboard"));
  const stat = (n, l) => `<div class="stat"><b>${esc(n ?? 0)}</b><span>${esc(l)}</span></div>`;
  const att = d.attendance_today || {};
  el.innerHTML = `<h1>${t("dashboard")} — ${esc(school().name)}</h1><div class="stats">
    ${stat(d.students, "الطلاب النشطون")}${stat(d.teachers, "المعلمون")}${stat(d.classes, "الصفوف")}
    ${stat(d.pending_submissions, "إرساليات بانتظار المراجعة")}${stat(d.open_exams, "اختبارات مفتوحة")}${stat(d.open_conflicts, "تعارضات مفتوحة")}
    ${stat(att.present || 0, "حضور اليوم")}${stat(att.absent || 0, "غياب اليوم")}</div>
    <h2>آخر النشاطات</h2>${table([{ l: "الوقت", f: (r) => esc(r.created_at.replace("T", " ").slice(0, 16)) }, { l: "العملية", k: "action" }, { l: "النوع", k: "entity" }], d.recent_activity)}
    <h2>آخر عمليات المزامنة</h2>${table([{ l: "الوقت", f: (r) => esc(r.created_at.replace("T", " ").slice(0, 16)) }, { l: "الاتجاه", k: "direction" }, { l: "الجهاز", k: "device_id" }, { l: "مقبول", k: "accepted" }, { l: "مرفوض", k: "rejected" }, { l: "تعارض", k: "conflicts" }], d.last_sync)}
    <p class="muted">جميع الأرقام محسوبة من قاعدة البيانات الفعلية.</p>`;
};

PAGES.submissions = async (el) => {
  const status = el.dataset.f || "";
  const rows = await api(sp("/submissions" + (status ? `?status=${status}` : "")));
  el.innerHTML = `<h1>${t("submissions")}</h1><div class="toolbar"><select id="fs"><option value="">كل الحالات</option>${["submitted", "resubmitted", "under_review", "returned", "approved", "archived"].map((s) => `<option value="${s}" ${s === status ? "selected" : ""}>${st(s)}</option>`).join("")}</select></div>
  ${table([{ l: "المعلم", k: "teacher_name" }, { l: "العنوان", k: "title" }, { l: "النوع", f: (r) => esc(st(r.kind)) }, { l: "الحالة", f: (r) => badge(r.status) },
    { l: "تاريخ الإرسال", f: (r) => esc(r.submitted_at.replace("T", " ").slice(0, 16)) }, { l: "", f: (r) => `<button class="btn sm" onclick="openSubmission('${r.id}')">${t("open")}</button>` }], rows)}`;
  $("#fs").onchange = (e) => { el.dataset.f = e.target.value; reload(); };
};
async function openSubmission(id) {
  await guard(async () => {
    const s = await api(sp(`/submissions/${id}`));
    let body = "";
    if (s.kind === "grades" && s.content) body = `<p>${esc(s.content.exam.name)} — العظمى ${esc(s.content.exam.max_mark)} ${s.content.incomplete ? `<span class="badge b-warn">ناقص ${s.content.missing_count}</span>` : ""}</p>` +
      table([{ l: "#", f: (r, i) => i + 1 }, { l: "الطالب", k: "name" }, { l: "الدرجة", f: (r) => r.mark ?? `<span class="badge b-warn">${esc(st(r.mark_status))}</span>` }], s.content.rows);
    if (s.kind === "lesson_plan" && s.content) body = `<h3>${esc(s.content.title)}</h3>` + Object.entries(s.content.content || {}).map(([k, v]) => `<p><b>${esc(PLAN_LABELS[k] || k)}:</b> ${esc(v)}</p>`).join("");
    const canAct = ["submitted", "resubmitted", "under_review"].includes(s.status);
    openModal(`<h2>${esc(s.title)} ${badge(s.status)}</h2>${s.note ? `<p class="muted">ملاحظة المعلم: ${esc(s.note)}</p>` : ""}${body}
      <h3>سجل المراجعة</h3>${table([{ l: "الإجراء", k: "action" }, { l: "التعليق", k: "comment" }, { l: "الوقت", f: (r) => esc(r.created_at.slice(0, 16)) }], s.reviews)}
      ${canAct ? `<label>تعليق الإدارة (مطلوب عند الإعادة)</label><textarea id="rc"></textarea>
      <div class="toolbar" style="margin-top:10px"><button class="btn" onclick="reviewSub('${id}','approve')">${t("approve")}</button>
      <button class="btn danger" onclick="reviewSub('${id}','return')">${t("return")}</button>
      ${s.status !== "under_review" ? `<button class="btn sec" onclick="reviewSub('${id}','start_review')">قيد المراجعة</button>` : ""}` : `<div class="toolbar">${["approved", "returned"].includes(s.status) ? `<button class="btn sec" onclick="reviewSub('${id}','archive')">أرشفة</button>` : ""}`}
      <button class="btn sec" onclick="closeModal()">${t("close")}</button></div>`);
  });
}
async function reviewSub(id, action) {
  if (action === "approve" && !confirm("اعتماد الإرسالية؟ عند اعتماد الدرجات تُقفل ولا تُعدل إلا بإعادة فتح موثقة.")) return;
  await guard(async () => { await api(sp(`/submissions/${id}/review`), { body: { action, comment: $("#rc")?.value || null } }); closeModal(); toast("تم"); reload(); });
}
const PLAN_LABELS = { objectives: "الأهداف", methods: "طرائق التدريس", materials: "الوسائل", introduction: "التمهيد", explanation: "شرح الدرس",
  activities: "الأنشطة", assessment: "التقويم", homework: "الواجب", notes: "ملاحظات المعلم" };

PAGES.students = async (el) => {
  const c = await lookups();
  const q = el.dataset.q || "", cls = el.dataset.c || "", status = el.dataset.s || "active";
  const rows = await api(sp(`/students?size=500&status=${status}${q ? `&q=${encodeURIComponent(q)}` : ""}${cls ? `&class_id=${cls}` : ""}`));
  const manage = can("students.manage");
  el.innerHTML = `<h1>${t("students")} <span class="muted">(${rows.length})</span></h1>
  <div class="toolbar"><input id="q" placeholder="${t("search")}: الاسم أو الرقم" value="${esc(q)}"><select id="cls"><option value="">كل الصفوف</option>${classOpts(c).map(([a, b]) => `<option value="${a}" ${a === cls ? "selected" : ""}>${esc(b)}</option>`).join("")}</select>
  <select id="sts">${["active", "transferred", "graduated", "archived"].map((s) => `<option value="${s}" ${s === status ? "selected" : ""}>${st(s)}</option>`).join("")}</select>
  ${manage ? `<button class="btn" id="addS">${t("add")}</button><button class="btn sec" id="impS">استيراد Excel/CSV</button>` : ""}</div>
  ${table([{ l: "الرقم المدرسي", k: "student_no" }, { l: "الاسم", k: "full_name" }, { l: "الجنس", k: "gender" }, { l: "الصف", f: (r) => esc(c.className(r.class_id)) }, { l: "الحالة", f: (r) => badge(r.status) },
    { l: "", f: (r) => `<button class="btn sm sec" onclick="studentCard('${r.id}')">${t("open")}</button>` }], rows)}`;
  $("#q").onchange = (e) => { el.dataset.q = e.target.value; reload(); };
  $("#cls").onchange = (e) => { el.dataset.c = e.target.value; reload(); };
  $("#sts").onchange = (e) => { el.dataset.s = e.target.value; reload(); };
  if (manage) {
    $("#addS").onclick = () => formModal("طالب جديد", [{ k: "student_no", l: "الرقم المدرسي", req: 1 }, { k: "full_name", l: "الاسم الكامل", req: 1 },
      { k: "gender", l: "الجنس", type: "select", options: [["", "—"], ["ذكر", "ذكر"], ["أنثى", "أنثى"]] }, { k: "birth_date", l: "تاريخ الميلاد", type: "date" },
      { k: "enrollment_date", l: "تاريخ الالتحاق", type: "date" }, { k: "class_id", l: "الصف", type: "select", options: [["", "—"], ...classOpts(c)] },
      { k: "guardian_name", l: "اسم ولي الأمر" }, { k: "guardian_phone", l: "هاتف ولي الأمر" }, { k: "guardian_relation", l: "صلة القرابة" }],
      async (o) => { await api(sp("/students"), { body: o }); toast("تمت الإضافة"); reload(); });
    $("#impS").onclick = () => importStudents();
  }
};
function importStudents() {
  openModal(`<h2>استيراد الطلاب</h2><p class="muted">الأعمدة: الرقم المدرسي، الاسم، الجنس، تاريخ الميلاد، الصف (اسم الصف كما في النظام)، ولي الأمر، هاتف ولي الأمر. يُفحص الملف أولًا ولا يُحفظ شيء قبل التأكيد.</p>
  <input type="file" id="imf" accept=".xlsx,.csv"><div class="toolbar" style="margin-top:10px"><button class="btn" id="imp1">فحص الملف</button><button class="btn sec" onclick="closeModal()">${t("close")}</button></div><div id="imr"></div>`);
  const run = (dry) => guard(async () => {
    const f = $("#imf").files[0]; if (!f) return toast("اختر ملفًا", true);
    const fd = new FormData(); fd.append("file", f);
    const r = await api(sp(`/students/import?dry_run=${dry}`), { method: "POST", body: fd });
    $("#imr").innerHTML = `<p>الإجمالي ${r.total} — الصالح ${r.valid} ${dry ? "" : `— تم إنشاء ${r.created}`}</p>` +
      table([{ l: "السطر", k: "row" }, { l: "الرقم", k: "student_no" }, { l: "الاسم", k: "full_name" }, { l: "الملاحظات", f: (x) => x.problems.length ? `<span class="badge b-bad">${esc(x.problems.join("، "))}</span>` : badge("approved") }], r.rows) +
      (dry && r.valid ? `<button class="btn" id="imp2" style="margin-top:10px">استيراد ${r.valid} طالب صالح</button>` : "");
    if (dry && r.valid) $("#imp2").onclick = () => run(false);
    if (!dry) reload();
  });
  $("#imp1").onclick = () => run(true);
}
async function studentCard(id) {
  await guard(async () => {
    const c = await lookups(); const s = await api(sp(`/students/${id}`));
    openModal(`<h2>${esc(s.full_name)} ${badge(s.status)}</h2><p>الرقم المدرسي: ${esc(s.student_no)} — الجنس: ${esc(s.gender || "—")} — الميلاد: ${esc(s.birth_date || "—")}</p>
      <h3>أولياء الأمور</h3>${table([{ l: "الاسم", k: "full_name" }, { l: "الهاتف", k: "phone" }, { l: "الصلة", k: "relation" }], s.guardians)}
      <h3>سجل القيد (محفوظ تاريخيًا)</h3>${table([{ l: "الصف", f: (r) => esc(c.className(r.class_id)) }, { l: "الحالة", f: (r) => badge(r.status) }, { l: "من", k: "start_date" }, { l: "إلى", k: "end_date" }], s.enrollments)}
      ${can("students.manage") ? `<h3>إجراءات</h3><div class="row"><div><label>الإجراء</label><select id="mvA"><option value="transfer_class">نقل إلى صف آخر</option><option value="promote">ترفيع</option><option value="transfer_out">نقل خارج المدرسة</option><option value="graduate">تخرج</option><option value="archive">أرشفة</option><option value="reactivate">إعادة تنشيط</option></select></div>
      <div><label>الصف الجديد</label><select id="mvC"><option value="">—</option>${classOpts(c).map(([a, b]) => `<option value="${a}">${esc(b)}</option>`).join("")}</select></div><div><button class="btn" id="mvB">تنفيذ</button></div></div>` : ""}
      <div class="toolbar" style="margin-top:12px"><button class="btn sec" onclick="closeModal()">${t("close")}</button></div>`);
    const b = $("#mvB"); if (b) b.onclick = () => { if (!confirm(t("confirm"))) return; guard(async () => { await api(sp(`/students/${id}/move`), { body: { action: $("#mvA").value, class_id: $("#mvC").value || null } }); toast("تم"); closeModal(); reload(); }); };
  });
}

PAGES.staff = async (el) => {
  const rows = await api(sp("/users")); S.cache = {};
  el.innerHTML = `<h1>${t("staff")}</h1><div class="toolbar"><button class="btn" id="addU">إنشاء حساب</button></div>
  ${table([{ l: "الاسم", k: "full_name" }, { l: "اسم المستخدم", k: "username" }, { l: "الدور", f: (r) => esc(st(r.role)) }, { l: "الحساب", f: (r) => badge(r.status) },
    { l: "العضوية", f: (r) => badge(r.membership_status) }, { l: "آخر دخول", f: (r) => esc((r.last_login_at || "").slice(0, 16)) },
    { l: "", f: (r) => r.id === S.user.id ? "" : `<button class="btn sm sec" onclick="resetUser('${r.id}')">رمز تفعيل جديد</button> <button class="btn sm ${r.membership_status === "active" ? "danger" : ""}" onclick="toggleMember('${r.id}','${r.membership_status === "active" ? "suspended" : "active"}')">${r.membership_status === "active" ? "إيقاف" : "تنشيط"}</button>` }], rows)}
  <p class="muted">لا يمكن للإدارة الاطلاع على كلمات مرور الموظفين؛ يمكن فقط إصدار رمز تفعيل جديد.</p>`;
  $("#addU").onclick = () => formModal("حساب جديد", [{ k: "full_name", l: "الاسم الكامل", req: 1 }, { k: "username", l: "اسم المستخدم أو الرقم الوظيفي", req: 1 },
    { k: "role", l: "الدور", type: "select", options: ["teacher", "deputy", "student_affairs", "exam_officer", "accountant", "principal"].map((r) => [r, st(r)]) },
    { k: "email", l: "البريد (اختياري)" }, { k: "phone", l: "الهاتف (اختياري)" }, { k: "employee_no", l: "الرقم الوظيفي (للمعلم)" },
    { k: "qualification", l: "المؤهل" }, { k: "specialization", l: "التخصص" }],
    async (o) => { const r = await api(sp("/users"), { body: o }); setTimeout(() => showCode(o.username, r.activation_code), 50); reload(); });
};
function showCode(u, code) { openModal(`<h2>رمز التفعيل للمستخدم ${esc(u)}</h2><div class="code">${esc(code)}</div><p class="muted">سلّم الرمز للموظف بشكل آمن. يستخدمه مرة واحدة لتعيين كلمة مروره من التطبيق. لن يظهر الرمز مرة أخرى.</p><button class="btn" onclick="closeModal()">${t("close")}</button>`); }
async function resetUser(id) { if (!confirm("سيتم إلغاء كلمة المرور الحالية وتسجيل خروج المستخدم من كل الأجهزة. متابعة؟")) return; await guard(async () => { const r = await api(sp(`/users/${id}/reset`), { method: "POST" }); showCode("", r.activation_code); }); }
async function toggleMember(id, status) { if (!confirm(t("confirm"))) return; await guard(async () => { await api(sp(`/users/${id}`), { method: "PATCH", body: { status } }); reload(); }); }

PAGES.structure = async (el) => {
  const c = await lookups(true);
  el.innerHTML = `<h1>${t("structure")}</h1>
  <h2>الأعوام الدراسية</h2><div class="toolbar"><button class="btn sm" id="addY">${t("add")}</button></div>${table([{ l: "العام", k: "name" }, { l: "الحالي", f: (r) => r.is_current ? "✓" : "" }], c.years)}
  <h2>الفصول الدراسية</h2><div class="toolbar"><button class="btn sm" id="addT">${t("add")}</button></div>${table([{ l: "الفصل", k: "name" }, { l: "العام", f: (r) => esc((c.years.find((y) => y.id === r.year_id) || {}).name) }], c.terms)}
  <h2>الصفوف والشعب</h2><div class="toolbar"><button class="btn sm" id="addC">${t("add")}</button></div>${table([{ l: "الصف/الشعبة", k: "name" }, { l: "القاعة", k: "room" }], c.classes)}
  <h2>المواد</h2><div class="toolbar"><button class="btn sm" id="addSb">${t("add")}</button></div>${table([{ l: "المادة", k: "name" }, { l: "الرمز", k: "code" }], c.subjects)}
  <h2>إعدادات الدرجات</h2><div class="toolbar">${can("results.approve") ? `<button class="btn sm" id="addG">قالب جديد</button>` : ""}</div>
  ${table([{ l: "الاسم", k: "name" }, { l: "الأوزان", f: (r) => esc(Object.entries(r.weights).map(([k, v]) => `${st(k)}: ${v}`).join("، ")) }, { l: "نسبة النجاح", k: "pass_percent" },
    { l: "معتمد رسميًا", f: (r) => r.officially_approved ? badge("approved") : `<span class="badge b-warn">غير معتمد</span>` }, { l: "فعال", f: (r) => r.is_active ? "✓" : "" }], c.grading_configs)}
  <p class="muted">لا يفترض النظام لائحة درجات رسمية؛ أدخل قالب المدرسة المعتمد وحدد أنه معتمد رسميًا قبل اعتماد النتائج.</p>`;
  $("#addY").onclick = () => formModal("عام دراسي", [{ k: "name", l: "الاسم (مثل 2026-2027)", req: 1 }, { k: "start_date", l: "البداية", type: "date" }, { k: "end_date", l: "النهاية", type: "date" }, { k: "is_current", l: "العام الحالي؟", type: "select", options: [["false", "لا"], ["true", "نعم"]] }],
    async (o) => { o.is_current = o.is_current === "true"; await api(sp("/years"), { body: o }); reload(); });
  $("#addT").onclick = () => formModal("فصل دراسي", [{ k: "year_id", l: "العام", type: "select", options: c.years.map((y) => [y.id, y.name]) }, { k: "name", l: "الاسم", req: 1 }, { k: "order", l: "الترتيب", type: "number", val: 1 }],
    async (o) => { await api(sp("/terms"), { body: o }); reload(); });
  $("#addC").onclick = () => formModal("صف/شعبة", [{ k: "grade_id", l: "المستوى", type: "select", options: c.grades.sort((a, b) => a.level - b.level).map((g) => [g.id, g.name]) },
    { k: "year_id", l: "العام", type: "select", options: c.years.map((y) => [y.id, y.name]) }, { k: "section", l: "الشعبة", val: "أ" }, { k: "room", l: "القاعة" }],
    async (o) => { await api(sp("/classes"), { body: o }); reload(); });
  $("#addSb").onclick = () => formModal("مادة", [{ k: "name", l: "اسم المادة", req: 1 }, { k: "code", l: "الرمز" }], async (o) => { await api(sp("/subjects"), { body: o }); reload(); });
  const g = $("#addG"); if (g) g.onclick = () => formModal("قالب درجات", [{ k: "name", l: "الاسم", req: 1 }, { k: "weights", l: "الأوزان (JSON) مثل {\"monthly\":20,\"semester\":30,\"final\":50}", type: "textarea", val: '{"monthly":20,"participation":10,"homework":10,"semester":20,"final":40}' },
    { k: "pass_percent", l: "نسبة النجاح لكل مادة %", type: "number", val: 50 }, { k: "absent_counts_as_zero", l: "الغائب يحسب صفرًا؟", type: "select", options: [["false", "لا (يبقى ناقصًا)"], ["true", "نعم"]] },
    { k: "officially_approved", l: "قالب معتمد رسميًا من الجهة المختصة؟", type: "select", options: [["false", "لا"], ["true", "نعم"]] }],
    async (o) => { o.weights = JSON.parse(o.weights); o.absent_counts_as_zero = o.absent_counts_as_zero === "true"; o.officially_approved = o.officially_approved === "true"; await api(sp("/grading-configs"), { body: o }); reload(); });
};

PAGES.assignments = async (el) => {
  const c = await lookups(true); const rows = (await api(sp("/assignments"))).filter((a) => a.active);
  const teachers = c.users.filter((u) => u.role === "teacher");
  el.innerHTML = `<h1>${t("assignments")}</h1><div class="toolbar"><button class="btn" id="addA">تكليف جديد</button></div>
  ${table([{ l: "المعلم", f: (r) => esc(c.userName(r.teacher_user_id)) }, { l: "الصف", f: (r) => esc(c.className(r.class_id)) }, { l: "المادة", f: (r) => esc(c.subjectName(r.subject_id)) },
    { l: "", f: (r) => `<button class="btn sm danger" onclick="revokeA('${r.id}')">سحب التكليف</button>` }], rows)}
  <p class="muted">المعلم يرى فقط الصفوف والمواد والطلاب المرتبطين بتكليفاته. سحب التكليف يمنع مزامنة أي بيانات لاحقة لهذا الصف.</p>`;
  $("#addA").onclick = () => formModal("تكليف معلم", [{ k: "teacher_user_id", l: "المعلم", type: "select", options: teachers.map((u) => [u.id, u.full_name]) },
    { k: "class_id", l: "الصف", type: "select", options: classOpts(c) }, { k: "subject_id", l: "المادة", type: "select", options: subjOpts(c) }],
    async (o) => { await api(sp("/assignments"), { body: o }); reload(); });
};
async function revokeA(id) { if (!confirm(t("confirm"))) return; await guard(async () => { await api(sp(`/assignments/${id}`), { method: "DELETE" }); reload(); }); }

PAGES.attendance = async (el) => {
  const c = await lookups();
  const cls = el.dataset.c || c.classes[0]?.id, day = el.dataset.d || new Date().toISOString().slice(0, 10);
  const subj = el.dataset.s || c.subjects[0]?.id;
  if (!cls) { el.innerHTML = `<h1>${t("attendance")}</h1><div class="card muted">${t("empty")}</div>`; return; }
  const [students, rows, summary] = await Promise.all([api(sp(`/students?class_id=${cls}&size=500`)), api(sp(`/attendance?class_id=${cls}&day=${day}&subject_id=${subj}`)),
    api(sp(`/attendance/summary?period=${el.dataset.p || "monthly"}&class_id=${cls}`)).catch(() => ({ students: [] }))]);
  const by = Object.fromEntries(rows.map((r) => [r.student_id, r]));
  const opts = ["present", "absent", "late", "permitted", "excused", "unexcused"];
  const manage = can("attendance.manage");
  el.innerHTML = `<h1>${t("attendance")}</h1><div class="toolbar"><select id="ac">${classOpts(c).map(([a, b]) => `<option value="${a}" ${a === cls ? "selected" : ""}>${esc(b)}</option>`).join("")}</select>
  <select id="as">${subjOpts(c).map(([a, b]) => `<option value="${a}" ${a === subj ? "selected" : ""}>${esc(b)}</option>`).join("")}</select><input type="date" id="ad" value="${day}">
  ${manage ? `<button class="btn sec" id="allP">الكل حاضر</button><button class="btn" id="saveAtt">${t("save")}</button>` : ""}</div>
  ${table([{ l: "#", f: (r, i) => i + 1 }, { l: "الطالب", k: "full_name" }, { l: "الحالة", f: (r) => manage ? `<select data-s="${r.id}" data-v="${by[r.id]?.version ?? ""}">${["", ...opts].map((o) => `<option value="${o}" ${by[r.id]?.status === o ? "selected" : ""}>${o ? st(o) : "—"}</option>`).join("")}</select>` : badge(by[r.id]?.status) }], students)}
  <h2>ملخص الحضور</h2><div class="toolbar"><select id="ap">${["daily", "weekly", "monthly", "semester", "annual"].map((p) => `<option value="${p}" ${p === (el.dataset.p || "monthly") ? "selected" : ""}>${{ daily: "يومي", weekly: "أسبوعي", monthly: "شهري", semester: "فصلي", annual: "سنوي" }[p]}</option>`).join("")}</select></div>
  ${table([{ l: "الطالب", k: "name" }, ...opts.map((o) => ({ l: st(o), f: (r) => esc(r[o] || 0) }))], summary.students)}`;
  $("#ac").onchange = (e) => { el.dataset.c = e.target.value; reload(); }; $("#ad").onchange = (e) => { el.dataset.d = e.target.value; reload(); };
  $("#as").onchange = (e) => { el.dataset.s = e.target.value; reload(); }; $("#ap").onchange = (e) => { el.dataset.p = e.target.value; reload(); };
  if (manage) {
    $("#allP").onclick = () => el.querySelectorAll("select[data-s]").forEach((s) => { if (!s.value) s.value = "present"; });
    $("#saveAtt").onclick = () => guard(async () => {
      const rows2 = [...el.querySelectorAll("select[data-s]")].filter((s) => s.value).map((s) => ({ student_id: s.dataset.s, status: s.value, version: s.dataset.v ? Number(s.dataset.v) : null }));
      await api(sp("/attendance"), { body: { class_id: cls, subject_id: subj, day, rows: rows2 } }); toast("تم الحفظ"); reload();
    });
  }
};

PAGES.exams = async (el) => {
  const c = await lookups(); const rows = await api(sp("/exams"));
  el.innerHTML = `<h1>${t("exams")}</h1><div class="toolbar">${can("exams.manage") ? `<button class="btn" id="addE">اختبار جديد</button>` : ""}</div>
  ${table([{ l: "الاختبار", k: "name" }, { l: "الصف", f: (r) => esc(c.className(r.class_id)) }, { l: "المادة", f: (r) => esc(c.subjectName(r.subject_id)) }, { l: "النوع", f: (r) => esc(st(r.exam_type)) },
    { l: "العظمى", k: "max_mark" }, { l: "الحالة", f: (r) => badge(r.status) }, { l: "", f: (r) => `<button class="btn sm" onclick="openMarks('${r.id}')">الدرجات</button>` }], rows)}`;
  const b = $("#addE"); if (b) b.onclick = () => formModal("اختبار جديد", [{ k: "name", l: "اسم الاختبار", req: 1 }, { k: "class_id", l: "الصف", type: "select", options: classOpts(c) },
    { k: "subject_id", l: "المادة", type: "select", options: subjOpts(c) }, { k: "exam_type", l: "النوع", type: "select", options: ["monthly", "participation", "homework", "semester", "final", "other"].map((x) => [x, st(x)]) },
    { k: "max_mark", l: "الدرجة العظمى", type: "number", req: 1, val: 20, step: "0.5" }, { k: "exam_date", l: "التاريخ", type: "date" }, { k: "term_id", l: "الفصل", type: "select", options: [["", "—"], ...c.terms.map((x) => [x.id, x.name])] }],
    async (o) => { await api(sp("/exams"), { body: o }); reload(); });
};
async function openMarks(id) {
  await guard(async () => {
    const d = await api(sp(`/exams/${id}/marks`)); const edit = can("marks.review") && d.exam.status !== "approved";
    openModal(`<h2>${esc(d.exam.name)} ${badge(d.exam.status)}</h2><p class="muted">العظمى ${esc(d.exam.max_mark)} — الخانة الفارغة تعني "لم ترصد" ولا تُحسب صفرًا. ${d.incomplete ? `<span class="badge b-warn">كشف غير مكتمل: ${d.missing_count}</span>` : ""}</p>
      ${table([{ l: "#", f: (r, i) => i + 1 }, { l: "الطالب", k: "name" }, { l: "الدرجة", f: (r) => edit && !r.locked ? `<input class="mark" type="number" step="0.25" min="0" max="${d.exam.max_mark}" data-s="${r.student_id}" data-v="${r.version ?? ""}" value="${r.mark ?? ""}">` : esc(r.mark ?? "") },
        { l: "الحالة", f: (r) => edit && !r.locked ? `<select data-st="${r.student_id}">${["entered", "missing", "absent", "excused"].map((s) => `<option value="${s}" ${r.mark_status === s ? "selected" : ""}>${st(s)}</option>`).join("")}</select>` : badge(r.mark_status) },
        { l: "", f: (r) => r.id ? `<button class="btn sm sec" onclick="markHistory('${r.id}')">السجل</button>` : "" }], d.rows)}
      <div class="toolbar" style="margin-top:10px">${edit ? `<input id="mreason" placeholder="سبب التعديل (يحفظ في سجل التصحيح)"><button class="btn" id="saveM">${t("save")}</button>` : ""}
      ${d.exam.status === "approved" && can("results.approve") ? `<button class="btn danger" id="reopen">إعادة فتح (موثقة)</button>` : ""}<button class="btn sec" onclick="closeModal()">${t("close")}</button></div>`);
    const sm = $("#saveM"); if (sm) sm.onclick = () => guard(async () => {
      const rows = [...document.querySelectorAll("input[data-s]")].map((i) => { const status = document.querySelector(`select[data-st="${i.dataset.s}"]`).value;
        return { student_id: i.dataset.s, mark: status === "entered" && i.value !== "" ? Number(i.value) : null, mark_status: status === "entered" && i.value === "" ? "missing" : status, version: i.dataset.v ? Number(i.dataset.v) : null }; });
      await api(sp(`/exams/${id}/marks`), { body: { rows, reason: $("#mreason").value || null } }); toast("تم الحفظ"); openMarks(id);
    });
    const ro = $("#reopen"); if (ro) ro.onclick = () => { const reason = prompt("سبب إعادة فتح الدرجات المعتمدة:"); if (reason) guard(async () => { await api(sp(`/exams/${id}/reopen?reason=${encodeURIComponent(reason)}`), { method: "POST" }); openMarks(id); }); };
  });
}
async function markHistory(id) { await guard(async () => { const h = await api(sp(`/marks/${id}/history`)); alert(h.length ? h.map((x) => `${x.changed_at.slice(0, 16)}: ${x.old_mark ?? x.old_status} ← ${x.new_mark ?? x.new_status} ${x.reason || ""}`).join("\n") : "لا تعديلات"); }); }

PAGES.results = async (el) => {
  const c = await lookups(); const cls = el.dataset.c || c.classes[0]?.id;
  if (!cls) { el.innerHTML = `<div class="card muted">${t("empty")}</div>`; return; }
  const d = await api(sp(`/results?class_id=${cls}`));
  const subjIds = [...new Set(d.rows.flatMap((r) => Object.keys(r.details || {})))];
  el.innerHTML = `<h1>${t("results")}</h1><div class="toolbar"><select id="rc">${classOpts(c).map(([a, b]) => `<option value="${a}" ${a === cls ? "selected" : ""}>${esc(b)}</option>`).join("")}</select>
  ${can("results.manage") || can("results.approve") ? `<button class="btn" id="comp">احتساب النتائج</button>` : ""}${can("results.approve") ? `<button class="btn sec" id="appr">${t("approve")}</button>` : ""}<button class="btn sec" id="prR">${t("print")}</button></div>
  ${table([{ l: "#", f: (r, i) => i + 1 }, { l: "الطالب", k: "student_name" }, ...subjIds.map((s) => ({ l: d.subjects[s] || s, f: (r) => { const x = r.details[s]; return x ? (x.incomplete ? `<span class="badge b-warn">ناقص</span>` : esc(x.percent + "%")) : ""; } })),
    { l: "المجموع", f: (r) => esc(r.total != null ? `${r.total}/${r.max_total}` : "") }, { l: "النسبة", f: (r) => esc(r.percentage ?? "") }, { l: "النتيجة", f: (r) => badge(r.result) }, { l: "الحالة", f: (r) => badge(r.status) }], d.rows)}
  <p class="muted">الحساب وفق قالب الدرجات الفعّال للمدرسة. النتائج المعتمدة لا يُعاد حسابها. أي درجة ناقصة تجعل النتيجة "غير مكتمل" ولا تُحسب صفرًا.</p>`;
  $("#rc").onchange = (e) => { el.dataset.c = e.target.value; reload(); };
  const cp = $("#comp"); if (cp) cp.onclick = () => guard(async () => { const r = await api(sp(`/results/compute?class_id=${cls}`), { method: "POST" }); toast(r.official_template ? "تم الاحتساب" : "تم الاحتساب بقالب غير معتمد رسميًا (للمراجعة فقط)"); reload(); });
  const ap = $("#appr"); if (ap) ap.onclick = () => { if (confirm("اعتماد نتائج هذا الصف؟ لن يمكن تعديلها بعد ذلك.")) guard(async () => { await api(sp(`/results/approve?class_id=${cls}`), { method: "POST" }); toast("تم الاعتماد"); reload(); }); };
  $("#prR").onclick = () => printTable(`النتائج — ${c.className(cls)}`, el.querySelector("table")?.outerHTML || "");
};

PAGES.plans = async (el) => {
  const c = await lookups(); const rows = await api(sp("/plans"));
  el.innerHTML = `<h1>${t("plans")}</h1>${table([{ l: "المعلم", f: (r) => esc(c.userName(r.teacher_user_id)) }, { l: "النوع", f: (r) => esc(st(r.plan_type)) }, { l: "العنوان", k: "title" },
    { l: "المادة", f: (r) => esc(c.subjectName(r.subject_id)) }, { l: "التاريخ", k: "plan_date" }, { l: "الحالة", f: (r) => badge(r.status) },
    { l: "", f: (r) => `<button class="btn sm sec" onclick='showPlan(${JSON.stringify(r).replace(/'/g, "&#39;")})'>${t("open")}</button>` }], rows)}
  <p class="muted">تظهر هنا الخطط المرسلة من المعلمين فقط؛ المسودات الخاصة لا تظهر للإدارة. الاعتماد يتم من صفحة الإرساليات.</p>`;
};
function showPlan(p) { openModal(`<h2>${esc(p.title)} ${badge(p.status)}</h2>${Object.entries(p.content || {}).map(([k, v]) => `<p><b>${esc(PLAN_LABELS[k] || k)}:</b> ${esc(v)}</p>`).join("")}${p.admin_feedback ? `<p class="muted">ملاحظات الإدارة: ${esc(p.admin_feedback)}</p>` : ""}<button class="btn sec" onclick="closeModal()">${t("close")}</button>`); }

const DAYS = ["السبت", "الأحد", "الاثنين", "الثلاثاء", "الأربعاء", "الخميس"];
PAGES.timetable = async (el) => {
  const c = await lookups(); const cls = el.dataset.c || c.classes[0]?.id;
  const rows = await api(sp(`/timetable${cls ? `?class_id=${cls}` : ""}`));
  const P = Math.max(7, ...rows.map((r) => r.period));
  const cell = (d, p) => rows.filter((r) => r.weekday === d && r.period === p).map((r) => `${esc(c.subjectName(r.subject_id))}<br><span class="muted">${esc(c.userName(r.teacher_user_id))}</span> <a href="#" onclick="delSlot('${r.id}');return false">✕</a>`).join("");
  el.innerHTML = `<h1>${t("timetable")}</h1><div class="toolbar"><select id="tc">${classOpts(c).map(([a, b]) => `<option value="${a}" ${a === cls ? "selected" : ""}>${esc(b)}</option>`).join("")}</select>
  <button class="btn" id="addSl">إضافة حصة</button><button class="btn sec" id="prT">${t("print")}</button></div>
  <div class="tablewrap"><table class="grid-tt"><thead><tr><th>اليوم / الحصة</th>${Array.from({ length: P }, (_, i) => `<th>${i + 1}</th>`).join("")}</tr></thead><tbody>
  ${DAYS.map((d, di) => `<tr><th>${d}</th>${Array.from({ length: P }, (_, i) => `<td>${cell(di, i + 1)}</td>`).join("")}</tr>`).join("")}</tbody></table></div>
  <p class="muted">يكتشف النظام تلقائيًا تعارض المعلم أو الصف أو القاعة في نفس الحصة.</p>`;
  $("#tc").onchange = (e) => { el.dataset.c = e.target.value; reload(); };
  $("#prT").onclick = () => printTable(`الجدول المدرسي — ${c.className(cls)}`, el.querySelector("table").outerHTML);
  $("#addSl").onclick = () => formModal("حصة", [{ k: "class_id", l: "الصف", type: "select", options: classOpts(c), val: cls }, { k: "subject_id", l: "المادة", type: "select", options: subjOpts(c) },
    { k: "teacher_user_id", l: "المعلم", type: "select", options: c.users.filter((u) => u.role === "teacher").map((u) => [u.id, u.full_name]) },
    { k: "weekday", l: "اليوم", type: "select", options: DAYS.map((d, i) => [i, d]) }, { k: "period", l: "رقم الحصة", type: "number", val: 1 }, { k: "room", l: "القاعة" }],
    async (o) => { o.weekday = Number(o.weekday); await api(sp("/timetable"), { body: o }); reload(); });
};
async function delSlot(id) { if (confirm(t("confirm"))) await guard(async () => { await api(sp(`/timetable/${id}`), { method: "DELETE" }); reload(); }); }

PAGES.comms = async (el) => {
  const c = await lookups(); const [anns, msgs] = await Promise.all([api(sp("/announcements")), api(sp("/messages"))]);
  el.innerHTML = `<h1>${t("comms")}</h1><div class="toolbar"><button class="btn" id="addAn">تعميم / خطاب جديد</button><button class="btn sec" id="addMs">رسالة خاصة</button></div>
  <h2>التعاميم</h2>${table([{ l: "العنوان", k: "title" }, { l: "النوع", k: "kind" }, { l: "المستلمون", f: (r) => r.audience.length ? `${r.audience.length} محدد` : "كل المدرسة" }, { l: "قرأها", k: "read_count" }, { l: "التاريخ", f: (r) => esc(r.created_at.slice(0, 10)) }], anns)}
  <h2>الرسائل الخاصة</h2>${table([{ l: "من", k: "sender_name" }, { l: "إلى", k: "recipient_name" }, { l: "الموضوع", k: "subject" }, { l: "النص", k: "body" }, { l: "قُرئت", f: (r) => r.read_at ? "✓" : "" }], msgs)}`;
  const users = c.users.filter((u) => u.id !== S.user.id);
  $("#addAn").onclick = () => {
    openModal(`<h2>تعميم جديد</h2><label>النوع</label><select id="ak"><option value="announcement">تعميم</option><option value="letter">خطاب رسمي</option><option value="instruction">تعليمات</option></select>
    <label>العنوان</label><input id="at"><label>النص</label><textarea id="ab"></textarea><label>المستلمون (اتركها فارغة لكل المدرسة)</label>
    <div class="card" style="max-height:200px;overflow:auto">${users.map((u) => `<label style="display:flex;gap:6px"><input type="checkbox" value="${u.id}" style="width:auto"> ${esc(u.full_name)} — ${esc(st(u.role))}</label>`).join("")}</div>
    <div class="toolbar"><button class="btn" id="sendA">إرسال</button><button class="btn sec" onclick="closeModal()">${t("cancel")}</button></div>`);
    $("#sendA").onclick = () => guard(async () => { await api(sp("/announcements"), { body: { kind: $("#ak").value, title: $("#at").value, body: $("#ab").value, audience: [...document.querySelectorAll("#modal input[type=checkbox]:checked")].map((x) => x.value) } }); closeModal(); reload(); });
  };
  $("#addMs").onclick = () => formModal("رسالة خاصة", [{ k: "recipient_id", l: "إلى", type: "select", options: users.map((u) => [u.id, u.full_name]) }, { k: "subject", l: "الموضوع", req: 1 }, { k: "body", l: "النص", type: "textarea", req: 1 }],
    async (o) => { await api(sp("/messages"), { body: o }); reload(); });
};

PAGES.library = async (el) => {
  const rows = await api(sp("/library"));
  el.innerHTML = `<h1>${t("library")}</h1><div class="toolbar"><button class="btn" id="up">رفع ملف</button></div>
  ${table([{ l: "العنوان", k: "title" }, { l: "الصف", k: "grade_level" }, { l: "المادة", k: "subject_name" }, { l: "الفصل", k: "term" }, { l: "الجزء", k: "part" }, { l: "الطبعة", k: "edition" }, { l: "السنة", k: "publication_year" },
    { l: "المصدر", k: "source" }, { l: "التحقق", f: (r) => badge(r.verification_status) }, { l: "الحجم", f: (r) => esc(r.files.map((f) => (f.size / 1048576).toFixed(2) + "MB").join(", ")) },
    { l: "", f: (r) => r.school_id ? `<button class="btn sm sec" onclick="verifyLib('${r.id}',${r.verification_status !== "verified"})">${r.verification_status === "verified" ? "إلغاء التحقق" : "تأكيد التحقق"}</button>` : "" }], rows)}
  <p class="muted">ارفع فقط الكتب المصرح بتوزيعها. لا يُعتمد أي كتاب قبل مطابقة العنوان والغلاف والطبعة وسنة الإصدار. تنزّل الكتب على هواتف المعلمين عند الطلب فقط.</p>`;
  $("#up").onclick = () => formModal("رفع ملف للمكتبة", [{ k: "title", l: "العنوان", req: 1 }, { k: "item_type", l: "النوع", type: "select", options: [["textbook", "كتاب مدرسي"], ["teacher_guide", "دليل المعلم"], ["reference", "مرجع"], ["admin", "مورد إداري"]] },
    { k: "grade_level", l: "الصف (1-12)", type: "number" }, { k: "subject_name", l: "المادة" }, { k: "term", l: "الفصل" }, { k: "part", l: "الجزء" }, { k: "edition", l: "الطبعة" }, { k: "publication_year", l: "سنة الإصدار" },
    { k: "source", l: "المصدر وإذن التوزيع", req: 1 }, { k: "file", l: "الملف (PDF/EPUB/صورة)", type: "file", req: 1, accept: ".pdf,.epub,image/*" }],
    async (o, fd) => { const f2 = new FormData(); for (const [k, v] of fd.entries()) if (v !== "") f2.append(k, v); await api(sp("/library"), { method: "POST", body: f2 }); reload(); });
};
async function verifyLib(id, v) { await guard(async () => { await api(sp(`/library/${id}/verify?verified=${v}`), { method: "POST" }); reload(); }); }

PAGES.finance = async (el) => {
  const f = el.dataset.f || "", to = el.dataset.t || "";
  const d = await api(sp(`/finance?${f ? `date_from=${f}&` : ""}${to ? `date_to=${to}` : ""}`));
  const cols = [{ l: "التاريخ", k: "day" }, { l: "البند", k: "category" }, { l: "المبلغ", k: "amount" }, { l: "رقم السند", k: "receipt_no" }, { l: "البيان", k: "description" }];
  el.innerHTML = `<h1>${t("finance")}</h1><div class="toolbar"><input type="date" id="ff" value="${f}"><input type="date" id="ft" value="${to}">
  ${can("finance.manage") ? `<button class="btn" id="addR">إيراد</button><button class="btn sec" id="addX">مصروف</button>` : ""}<button class="btn sec" id="prF">${t("print")}</button></div>
  <div class="stats"><div class="stat"><b>${d.revenues_total}</b><span>الإيرادات</span></div><div class="stat"><b>${d.expenses_total}</b><span>المصروفات</span></div><div class="stat"><b>${d.balance}</b><span>الرصيد</span></div></div>
  <h2>الإيرادات</h2>${table(cols, d.revenues)}<h2>المصروفات</h2>${table(cols, d.expenses)}`;
  $("#ff").onchange = (e) => { el.dataset.f = e.target.value; reload(); }; $("#ft").onchange = (e) => { el.dataset.t = e.target.value; reload(); };
  const add = (kind) => formModal(kind === "revenues" ? "إيراد" : "مصروف", [{ k: "category", l: "البند", req: 1 }, { k: "amount", l: "المبلغ", type: "number", req: 1, step: "0.01" },
    { k: "day", l: "التاريخ", type: "date", req: 1, val: new Date().toISOString().slice(0, 10) }, { k: "receipt_no", l: "رقم السند" }, { k: "description", l: "البيان" }],
    async (o) => { await api(sp(`/finance/${kind}`), { body: o }); reload(); });
  if ($("#addR")) { $("#addR").onclick = () => add("revenues"); $("#addX").onclick = () => add("expenses"); }
  $("#prF").onclick = () => printTable("التقرير المالي", el.querySelectorAll(".tablewrap")[0]?.outerHTML + (el.querySelectorAll(".tablewrap")[1]?.outerHTML || "") + `<p>الرصيد: ${d.balance}</p>`);
};

PAGES.reports = async (el) => {
  const c = await lookups(); const exams = await api(sp("/exams")).catch(() => []);
  const list = [["students", "كشف أسماء الطلاب"], ["teachers", "كشف المعلمين والأنصبة"], ["grades", "كشف درجات اختبار"], ["submissions", "متابعة الإرساليات"], ["sync", "تقرير المزامنة"]];
  el.innerHTML = `<h1>${t("reports")}</h1><div class="toolbar"><select id="rt">${list.map(([a, b]) => `<option value="${a}">${b}</option>`).join("")}</select>
  <select id="rcl"><option value="">كل الصفوف</option>${classOpts(c).map(([a, b]) => `<option value="${a}">${esc(b)}</option>`).join("")}</select>
  <select id="rex">${exams.map((e) => `<option value="${e.id}">${esc(e.name)} — ${esc(c.className(e.class_id))}</option>`).join("")}</select>
  <button class="btn" id="show">عرض</button><button class="btn sec" id="pr">${t("print")}</button><button class="btn sec" id="csv">${t("export")}</button></div><div id="rout"></div>`;
  const q = () => `/reports/${$("#rt").value}?${$("#rcl").value ? `class_id=${$("#rcl").value}&` : ""}${$("#rt").value === "grades" ? `exam_id=${$("#rex").value}` : ""}`;
  let last = null;
  $("#show").onclick = () => guard(async () => { last = await api(sp(q())); $("#rout").innerHTML = `<h2>${esc(last.title)}</h2>` + table([{ l: "#", f: (r, i) => i + 1 }, ...last.columns.map((x) => ({ l: x.label, k: x.key }))], last.rows); });
  $("#pr").onclick = async () => { if (!last) await $("#show").onclick(); if (last) printTable(last.title, $("#rout table")?.outerHTML || "", last.header); };
  $("#csv").onclick = () => guard(async () => { const r = await api(sp(q() + "&fmt=csv"), { raw: true }); const b = await r.blob(); const a = document.createElement("a"); a.href = URL.createObjectURL(b); a.download = $("#rt").value + ".csv"; a.click(); });
};
/** Arabic A4 print preview with school header and signature fields. */
async function printTable(title, html, header) {
  const sc = school(); let h = header;
  if (!h) { try { h = (await api(sp(""))).settings?.report_header || {}; } catch { h = {}; } }
  const sigs = h.signatures || ["المعلم", "وكيل المدرسة", "مدير المدرسة"];
  $("#print").innerHTML = `<div class="print-head"><div><b>${esc(h.title || "الجمهورية اليمنية")}</b><br>${esc(h.subtitle || "مكتب التربية والتعليم")}<br>${esc(sc?.name || "")}</div>
    <div style="text-align:center"><h2 style="margin:0">${esc(title)}</h2><small>${new Date().toLocaleDateString("ar")}</small></div><div>${h.show_logo !== false ? `<img src="${API}${sp("/logo")}" onerror="this.remove()" style="max-height:70px">` : ""}</div></div>
    ${html}<div class="sign">${sigs.map((s) => `<div>${esc(s)}<br><br>..................</div>`).join("")}</div>`;
  setTimeout(() => window.print(), 200);
}

PAGES.conflicts = async (el) => {
  const rows = await api(sp("/conflicts"));
  el.innerHTML = `<h1>${t("conflicts")}</h1>${table([{ l: "النوع", k: "entity" }, { l: "الوقت", f: (r) => esc(r.created_at.slice(0, 16)) }, { l: "نسخة الجهاز", f: (r) => `<code>${esc(JSON.stringify(r.client_data))}</code>` },
    { l: "نسخة الخادم", f: (r) => `<code>${esc(JSON.stringify({ status: r.server_data.status, mark: r.server_data.mark, title: r.server_data.title }))}</code>` },
    { l: "", f: (r) => `<button class="btn sm sec" onclick="resolveC('${r.id}','kept_server')">إبقاء نسخة الخادم</button> ${r.entity !== "lesson_plan" ? `<button class="btn sm" onclick="resolveC('${r.id}','applied_client')">اعتماد نسخة الجهاز</button>` : ""}` }], rows, "لا توجد تعارضات مفتوحة")}
  <p class="muted">لا يكتب النظام فوق البيانات الأكاديمية تلقائيًا عند التعارض؛ كل تعارض يُعرض هنا لقرار الإدارة.</p>`;
};
async function resolveC(id, resolution) { await guard(async () => { await api(sp(`/conflicts/${id}/resolve`), { body: { resolution } }); reload(); }); }

PAGES.devices = async (el) => {
  const rows = await api(sp("/devices"));
  el.innerHTML = `<h1>${t("devices")}</h1>${table([{ l: "المستخدم", k: "user_name" }, { l: "الجهاز", k: "name" }, { l: "المعرف", k: "device_id" }, { l: "آخر اتصال", f: (r) => esc((r.last_seen || "").slice(0, 16)) },
    { l: "الحالة", f: (r) => r.revoked ? `<span class="badge b-bad">ملغى${r.wipe_requested ? " + مسح" : ""}</span>` : badge("active") },
    { l: "", f: (r) => r.revoked ? "" : `<button class="btn sm danger" onclick="revokeDev('${r.id}')">جهاز مفقود: إلغاء ومسح</button>` }], rows)}
  <p class="muted">تنبيه: الجهاز غير المتصل لا يستلم أمر المسح إلا عند اتصاله بالإنترنت. يتم إلغاء جلساته على الخادم فورًا.</p>`;
};
async function revokeDev(id) { if (confirm("إلغاء صلاحية الجهاز وطلب مسح بياناته المحلية؟")) await guard(async () => { await api(sp(`/devices/${id}/revoke?wipe=true`), { method: "POST" }); reload(); }); }

PAGES.permissions = async (el) => {
  const d = await api(sp("/permissions")); const roles = Object.keys(d.roles);
  el.innerHTML = `<h1>${t("permissions")}</h1><div class="tablewrap"><table><thead><tr><th>الصلاحية</th>${roles.map((r) => `<th>${esc(S.lang === "ar" ? d.roles[r].ar : d.roles[r].en)}</th>`).join("")}</tr></thead><tbody>
  ${Object.entries(d.permissions).map(([p, desc]) => `<tr><td>${esc(desc)}<br><small class="muted">${p}</small></td>${roles.map((r) => `<td><input type="checkbox" style="width:auto" data-r="${r}" data-p="${p}" ${d.matrix[r].includes(p) ? "checked" : ""}></td>`).join("")}</tr>`).join("")}
  </tbody></table></div><p class="muted">التعديل يخص هذه المدرسة فقط ويُسجل في سجل التدقيق. صلاحيات المعلم محصورة دائمًا بصفوفه وموادّه المسندة.</p>`;
  el.querySelectorAll("input[data-r]").forEach((cb) => (cb.onchange = () => guard(async () => { await api(sp("/permissions"), { method: "PUT", body: { role: cb.dataset.r, permission: cb.dataset.p, allowed: cb.checked } }); toast("تم"); })));
};
PAGES.audit = async (el) => {
  const rows = await api(sp("/audit?limit=300"));
  el.innerHTML = `<h1>${t("audit")}</h1>${table([{ l: "الوقت", f: (r) => esc(r.created_at.replace("T", " ").slice(0, 19)) }, { l: "العملية", k: "action" }, { l: "النوع", k: "entity" }, { l: "المعرف", k: "record_id" }, { l: "تفاصيل", f: (r) => `<small>${esc(JSON.stringify(r.details))}</small>` }], rows)}`;
};
PAGES.settings = async (el) => {
  const s = await api(sp("")); const h = s.settings.report_header || {};
  el.innerHTML = `<h1>${t("settings")}</h1><div class="card"><div class="row"><div><label>اسم المدرسة</label><input id="sn" value="${esc(s.name)}"></div><div><label>المديرية</label><input id="sd" value="${esc(s.district || "")}"></div><div><label>الهاتف</label><input id="sph" value="${esc(s.phone || "")}"></div></div>
  <div class="toolbar" style="margin-top:10px"><button class="btn" id="sv1">${t("save")}</button></div></div>
  <div class="card"><h2>ترويسة التقارير والتوقيعات</h2><div class="row"><div><label>السطر الأول</label><input id="h1" value="${esc(h.title || "الجمهورية اليمنية")}"></div><div><label>السطر الثاني</label><input id="h2" value="${esc(h.subtitle || "مكتب التربية والتعليم")}"></div></div>
  <label>حقول التوقيع (مفصولة بفاصلة)</label><input id="hs" value="${esc((h.signatures || ["المعلم", "وكيل المدرسة", "مدير المدرسة"]).join("،"))}">
  <label>عرض التاريخ</label><select id="cal"><option value="gregorian">ميلادي</option><option value="hijri" ${(s.settings.date_display || {}).calendar === "hijri" ? "selected" : ""}>هجري</option></select>
  <div class="toolbar" style="margin-top:10px"><button class="btn" id="sv2">${t("save")}</button></div></div>
  <div class="card"><h2>شعار المدرسة</h2><input type="file" id="logo" accept="image/png,image/jpeg"><div class="toolbar" style="margin-top:10px"><button class="btn" id="sv3">رفع الشعار</button></div></div>`;
  $("#sv1").onclick = () => guard(async () => { await api(sp(""), { method: "PATCH", body: { name: $("#sn").value, district: $("#sd").value, phone: $("#sph").value } }); toast("تم"); });
  $("#sv2").onclick = () => guard(async () => { await api(sp("/settings/report_header"), { method: "PUT", body: { title: $("#h1").value, subtitle: $("#h2").value, signatures: $("#hs").value.split(/[،,]/).map((x) => x.trim()).filter(Boolean) } });
    await api(sp("/settings/date_display"), { method: "PUT", body: { calendar: $("#cal").value } }); toast("تم"); });
  $("#sv3").onclick = () => guard(async () => { const f = $("#logo").files[0]; if (!f) return; const fd = new FormData(); fd.append("file", f); await api(sp("/logo"), { method: "POST", body: fd }); toast("تم رفع الشعار"); });
};

// ------------------------------------------------------------------ super admin
PAGES.schools = async (el) => {
  const rows = await api("/api/platform/schools");
  el.innerHTML = `<h1>${t("schools")}</h1><div class="toolbar"><button class="btn" id="addSc">مدرسة جديدة</button></div>
  ${table([{ l: "الرمز", k: "code" }, { l: "المدرسة", k: "name" }, { l: "المديرية", k: "district" }, { l: "المستخدمون", k: "users" }, { l: "الطلاب", k: "students" },
    { l: "الحالة", f: (r) => badge(r.status) }, { l: "تجريبية معتمدة؟", f: (r) => r.pilot_confirmed ? "✓" : `<span class="badge b-warn">غير مؤكد</span>` },
    { l: "", f: (r) => `<button class="btn sm" onclick="newPrincipal('${r.id}')">حساب مدير</button> <button class="btn sm ${r.status === "active" ? "danger" : "sec"}" onclick="toggleSchool('${r.id}','${r.status === "active" ? "suspended" : "active"}')">${r.status === "active" ? "تعليق" : "تفعيل"}</button>` }], rows)}`;
  $("#addSc").onclick = () => formModal("مدرسة جديدة", [{ k: "code", l: "رمز فريد", req: 1 }, { k: "name", l: "الاسم بالعربية", req: 1 }, { k: "name_en", l: "الاسم بالإنجليزية" },
    { k: "governorate", l: "المحافظة", val: "حضرموت" }, { k: "district", l: "المديرية", val: "تريم" }, { k: "address", l: "العنوان" }, { k: "phone", l: "الهاتف" }],
    async (o) => { await api("/api/platform/schools", { body: o }); reload(); });
};
async function newPrincipal(id) { formModal("حساب مدير مدرسة", [{ k: "full_name", l: "الاسم", req: 1 }, { k: "username", l: "اسم المستخدم", req: 1 }, { k: "email", l: "البريد" }],
  async (o) => { const r = await api(`/api/platform/schools/${id}/principal`, { body: o }); setTimeout(() => showCode(o.username, r.activation_code), 50); }); }
async function toggleSchool(id, status) { if (confirm(t("confirm"))) await guard(async () => { await api(`/api/platform/schools/${id}`, { method: "PATCH", body: { status } }); reload(); }); }
PAGES.health = async (el) => {
  const [d, h, a] = await Promise.all([api("/api/platform/health"), api("/api/health"), api("/api/platform/audit?limit=100")]);
  el.innerHTML = `<h1>${t("health")}</h1><div class="stats"><div class="stat"><b>${h.status}</b><span>الخادم</span></div><div class="stat"><b>${d.schools}</b><span>المدارس</span></div><div class="stat"><b>${d.users}</b><span>المستخدمون</span></div>
  <div class="stat"><b>${d.active_devices}</b><span>الأجهزة النشطة</span></div><div class="stat"><b>${d.sync_24h}</b><span>مزامنات 24 ساعة</span></div><div class="stat"><b>${d.open_conflicts}</b><span>تعارضات مفتوحة</span></div></div>
  <h2>سجل التدقيق (بيانات وصفية فقط)</h2>${table([{ l: "الوقت", f: (r) => esc(r.created_at.slice(0, 19)) }, { l: "العملية", k: "action" }, { l: "المدرسة", k: "school_id" }, { l: "IP", k: "ip" }], a)}`;
};
PAGES.backup = async (el) => {
  el.innerHTML = `<h1>${t("backup")}</h1><div class="card"><p>نسخة احتياطية مشفرة لكامل قاعدة البيانات (تتطلب ضبط BACKUP_KEY على الخادم). احفظ المفتاح في مكان آمن منفصل.</p>
  <button class="btn" id="bk">تنزيل نسخة مشفرة</button></div><div class="card"><h2>استعادة</h2><p class="muted">تحذير: الاستعادة تستبدل جميع البيانات الحالية بمحتوى النسخة.</p><input type="file" id="rf"><div class="toolbar" style="margin-top:10px"><button class="btn danger" id="rs">استعادة</button></div></div>`;
  $("#bk").onclick = () => guard(async () => { const r = await api("/api/platform/backup", { raw: true }); const b = await r.blob(); const a = document.createElement("a"); a.href = URL.createObjectURL(b); a.download = `backup-${Date.now()}.enc`; a.click(); });
  $("#rs").onclick = () => { const f = $("#rf").files[0]; if (!f || !confirm("سيتم استبدال كل البيانات. متابعة؟")) return; guard(async () => { const fd = new FormData(); fd.append("file", f); const r = await api("/api/platform/restore", { method: "POST", body: fd }); toast(`تمت الاستعادة (${r.created_at})`); }); };
};

document.addEventListener("keydown", (e) => { if (e.key === "Escape") closeModal(); });
render();
