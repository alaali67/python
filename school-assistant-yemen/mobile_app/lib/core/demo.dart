import 'dart:convert';

import 'package:uuid/uuid.dart';

import 'local_db.dart';
import 'logic.dart';

/// Built-in TEST MODE: works on the phone with no server, using fictional data.
/// Turned off for real distribution by building with --dart-define=DEMO=false.
class Demo {
  static const bool enabled = bool.fromEnvironment('DEMO', defaultValue: true);
  static const String password = 'Test@1234';
  static const String schoolId = 'demo-school';
  static const String adminId = 'demo-admin';
  static const String teacherId = 'demo-teacher';

  static const _adminPerms = [
    'school.manage', 'users.manage', 'structure.manage', 'students.view', 'students.manage', 'teachers.manage',
    'attendance.view_all', 'attendance.manage', 'exams.manage', 'marks.view_all', 'marks.review', 'results.manage',
    'results.approve', 'plans.review', 'submissions.review', 'announcements.send', 'messages.send',
    'timetable.manage', 'library.manage', 'reports.view', 'audit.view', 'conflicts.resolve',
  ];
  static const _teacherPerms = ['attendance.record', 'marks.enter', 'plans.own', 'messages.send'];

  /// Returns the session payload for a demo account, or null if the credentials are not a demo account.
  static Map<String, dynamic>? login(String username, String pw) {
    if (!enabled || pw != password) return null;
    final u = username.trim().toLowerCase();
    final isAdmin = u == 'admin' || u == 'admin@test.com';
    final isTeacher = u == 'teacher' || u == 'teacher@test.com';
    if (!isAdmin && !isTeacher) return null;
    return {
      'access_token': 'demo',
      'refresh_token': 'demo',
      'offline_grace_days': 3650,
      'user': {
        'id': isAdmin ? adminId : teacherId,
        'username': isAdmin ? 'admin' : 'teacher',
        'full_name': isAdmin ? 'مدير المدرسة (تجريبي)' : 'معلم الرياضيات (تجريبي)',
        'is_super': false,
      },
      'schools': [
        {
          'id': schoolId,
          'name': 'مدرسة تجريبية — بيانات وهمية',
          'role': isAdmin ? 'principal' : 'teacher',
          'is_demo': true,
          'permissions': isAdmin ? _adminPerms : _teacherPerms,
        }
      ],
    };
  }

  /// Seeds fictional data once (shared by both demo accounts so the admin can review the teacher's work).
  static Future<void> seed() async {
    final db = LocalDb.instance;
    if (await db.getKv('demo_seeded') == '1') return;
    const uuid = Uuid();
    final now = DateTime.now();
    String ts() => DateTime.now().toIso8601String();
    Future<void> put(String e, Map<String, dynamic> m) => db.putRecord(e, {'school_id': schoolId, 'updated_at': ts(), ...m});

    await put('staff', {'id': adminId, 'full_name': 'مدير المدرسة (تجريبي)', 'role': 'principal'});
    await put('staff', {'id': teacherId, 'full_name': 'معلم الرياضيات (تجريبي)', 'role': 'teacher'});
    final classes = {'c6': 'الصف السادس - أ', 'c7': 'الصف السابع - أ'};
    final subjects = {'math': 'الرياضيات', 'sci': 'العلوم', 'ar': 'اللغة العربية'};
    for (final e in classes.entries) {
      await put('class', {'id': e.key, 'name': e.value, 'version': 1});
    }
    for (final e in subjects.entries) {
      await put('subject', {'id': e.key, 'name': e.value, 'version': 1});
    }
    var a = 0;
    for (final c in classes.keys) {
      for (final s in ['math', 'sci']) {
        await put('assignment', {'id': 'a${a++}', 'teacher_user_id': teacherId, 'class_id': c, 'subject_id': s, 'active': true});
      }
    }
    const first = ['أحمد', 'محمد', 'علي', 'سالم', 'عمر', 'خالد', 'عبدالله', 'حسن', 'يوسف', 'سعيد', 'مريم', 'فاطمة'];
    const family = ['باوزير', 'الكثيري', 'باعباد', 'الحضرمي', 'بامطرف', 'العمودي', 'السقاف', 'بارجاء'];
    var n = 1;
    for (final c in classes.keys) {
      for (var i = 0; i < 12; i++) {
        final id = 'st$n';
        await put('student', {
          'id': id,
          'student_no': 'T-${n.toString().padLeft(4, '0')}',
          'full_name': '${first[(n * 7) % first.length]} ${first[(n * 3 + 1) % first.length]} ${family[n % family.length]}',
          'gender': n % 3 == 0 ? 'أنثى' : 'ذكر',
          'status': 'active',
          'version': 1,
        });
        await put('enrollment', {'id': 'en$n', 'student_id': id, 'class_id': c, 'status': 'active', 'version': 1});
        n++;
      }
    }
    // timetable Sat..Wed
    var slot = 0;
    for (final c in classes.keys) {
      for (final s in ['math', 'sci']) {
        for (final d in [0, 2, 4]) {
          await put('timetable', {
            'id': 'tt${slot}_$d',
            'class_id': c,
            'subject_id': s,
            'teacher_user_id': teacherId,
            'weekday': d,
            'period': slot + 1,
          });
        }
        slot++;
      }
    }
    final examId = uuid.v4();
    await put('exam', {
      'id': examId,
      'class_id': 'c6',
      'subject_id': 'math',
      'name': 'اختبار الشهر الأول - الرياضيات',
      'exam_type': 'monthly',
      'max_mark': 20,
      'status': 'open',
      'created_at': now.subtract(const Duration(days: 5)).toIso8601String(),
      'version': 1,
    });
    await put('announcement', {
      'id': uuid.v4(),
      'title': 'مرحبًا بكم في النسخة التجريبية',
      'body': 'هذه بيانات وهمية للتجربة فقط. سجّل الدخول بحساب المعلم لرصد الحضور والدرجات وإرسالها، ثم بحساب الإدارة لاعتمادها.',
      'created_at': ts(),
      'read': false,
    });
    await put('notification', {
      'id': uuid.v4(),
      'title': 'النسخة التجريبية جاهزة',
      'body': 'admin / teacher — ${isoDate(now)}',
      'kind': 'info',
      'created_at': ts(),
    });
    await db.setKv('school_info_$schoolId', jsonEncode({'id': schoolId, 'name': 'مدرسة تجريبية', 'is_demo': true}));
    await db.setKv('demo_seeded', '1');
  }
}
