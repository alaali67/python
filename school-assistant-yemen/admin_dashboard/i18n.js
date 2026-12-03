// Interface strings. Arabic is the primary language; English is offered as a choice.
const I18N = {
  ar: {
    app: "مساعد الإدارة المدرسية والمعلم المتميز", admin: "لوحة الإدارة", login: "تسجيل الدخول", activate: "تفعيل حساب",
    username: "اسم المستخدم", password: "كلمة المرور", code: "رمز التفعيل", newpw: "كلمة المرور الجديدة", server: "عنوان الخادم",
    logout: "خروج", lang: "English", theme: "المظهر", light: "فاتح", dark: "داكن", auto: "تلقائي", school: "المدرسة",
    dashboard: "الرئيسية", students: "الطلاب", staff: "المعلمون والموظفون", structure: "الصفوف والمواد", assignments: "التكليفات",
    attendance: "الحضور والغياب", exams: "الاختبارات والدرجات", results: "النتائج", submissions: "إرساليات المعلمين",
    plans: "الخطط والتحضير", timetable: "الجداول", comms: "التعاميم والرسائل", library: "المكتبة التعليمية", finance: "المحاسبة",
    reports: "التقارير والطباعة", conflicts: "تعارضات المزامنة", devices: "الأجهزة", audit: "سجل التدقيق", permissions: "الصلاحيات",
    settings: "إعدادات المدرسة", schools: "المدارس", health: "حالة النظام", backup: "النسخ الاحتياطي",
    save: "حفظ", add: "إضافة", cancel: "إلغاء", close: "إغلاق", search: "بحث", print: "طباعة", export: "تصدير Excel (CSV)",
    approve: "اعتماد", return: "إعادة للتعديل", open: "فتح", loading: "جارٍ التحميل…", empty: "لا توجد بيانات", fontsize: "حجم الخط",
    demo: "نسخة تجريبية — بيانات وهمية", noperm: "ليست لديك صلاحية", confirm: "هل أنت متأكد؟",
  },
  en: {
    app: "School Administration Assistant & Distinguished Teacher", admin: "Administration", login: "Sign in", activate: "Activate account",
    username: "Username", password: "Password", code: "Activation code", newpw: "New password", server: "Server address",
    logout: "Sign out", lang: "العربية", theme: "Theme", light: "Light", dark: "Dark", auto: "Auto", school: "School",
    dashboard: "Dashboard", students: "Students", staff: "Teachers & staff", structure: "Classes & subjects", assignments: "Assignments",
    attendance: "Attendance", exams: "Exams & marks", results: "Results", submissions: "Teacher submissions",
    plans: "Plans & lessons", timetable: "Timetables", comms: "Announcements & messages", library: "Library", finance: "Accounting",
    reports: "Reports & printing", conflicts: "Sync conflicts", devices: "Devices", audit: "Audit log", permissions: "Permissions",
    settings: "School settings", schools: "Schools", health: "System health", backup: "Backup",
    save: "Save", add: "Add", cancel: "Cancel", close: "Close", search: "Search", print: "Print", export: "Export Excel (CSV)",
    approve: "Approve", return: "Return for correction", open: "Open", loading: "Loading…", empty: "No data", fontsize: "Font size",
    demo: "DEMO — fictional data", noperm: "You do not have permission", confirm: "Are you sure?",
  },
};
const STATUS_AR = {
  present: "حاضر", absent: "غائب", late: "متأخر", permitted: "مستأذن", excused: "غياب بعذر", unexcused: "غياب دون عذر",
  submitted: "تم الإرسال", under_review: "قيد المراجعة", returned: "معاد للتعديل", resubmitted: "أعيد الإرسال",
  approved: "معتمد", archived: "مؤرشف", draft: "مسودة", open: "مفتوح", active: "نشط", suspended: "موقوف", pending: "بانتظار التفعيل",
  pass: "ناجح", fail: "راسب", incomplete: "غير مكتمل", published: "منشور", entered: "مرصودة", missing: "لم ترصد",
  transferred: "منقول", graduated: "متخرج", verified: "تم التحقق", unverified: "غير متحقق",
  principal: "مدير المدرسة", deputy: "وكيل المدرسة", student_affairs: "شؤون الطلاب", teacher: "معلم", exam_officer: "مسؤول الاختبارات",
  accountant: "محاسب", monthly: "شهري", participation: "مشاركة", homework: "واجبات", semester: "فصلي", final: "نهائي", other: "أخرى",
  grades: "درجات", lesson_plan: "تحضير/خطة", report: "تقرير", lesson: "تحضير درس", annual: "سنوية", weekly: "أسبوعية", daily: "يومية",
};
