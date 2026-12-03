import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/sync_engine.dart';
import '../core/strings.dart';
import 'approvals_screen.dart';
import 'attendance_screen.dart';
import 'grades_screen.dart';
import 'library_screen.dart';
import 'messages_screen.dart';
import 'my_classes_screen.dart';
import 'notifications_screen.dart';
import 'plans_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'students_screen.dart';
import 'submissions_screen.dart';
import 'sync_center_screen.dart';
import 'timetable_screen.dart';
import 'widgets.dart';

class _Shortcut {
  final String key;
  final IconData icon;
  final Widget Function() page;
  const _Shortcut(this.key, this.icon, this.page);
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  List<_Shortcut> _shortcuts(Session s) {
    if (s.isTeacher) {
      return [
        _Shortcut('my_students', Icons.groups, () => const StudentsScreen()),
        _Shortcut('my_subjects', Icons.menu_book, () => const MyClassesScreen(bySubject: true)),
        _Shortcut('my_classes', Icons.class_, () => const MyClassesScreen(bySubject: false)),
        _Shortcut('attendance', Icons.fact_check, () => const AttendanceScreen()),
        _Shortcut('grades', Icons.grading, () => const GradesScreen()),
        _Shortcut('lessons', Icons.edit_note, () => const PlansScreen(initialType: 'lesson')),
        _Shortcut('plans', Icons.calendar_month, () => const PlansScreen(initialType: 'annual')),
        _Shortcut('timetable', Icons.table_chart, () => const TimetableScreen()),
        _Shortcut('curriculum', Icons.local_library, () => const LibraryScreen()),
        _Shortcut('messages', Icons.campaign, () => const MessagesScreen()),
        _Shortcut('my_submissions', Icons.outbox, () => const SubmissionsScreen()),
        _Shortcut('sync_center', Icons.sync, () => const SyncCenterScreen()),
      ];
    }
    return [
      if (s.can('submissions.review')) _Shortcut('approvals', Icons.task_alt, () => const ApprovalsScreen()),
      if (s.can('students.view')) _Shortcut('my_students', Icons.groups, () => const StudentsScreen()),
      _Shortcut('messages', Icons.campaign, () => const MessagesScreen()),
      _Shortcut('notifications', Icons.notifications, () => const NotificationsScreen()),
      if (s.can('reports.view')) _Shortcut('reports', Icons.summarize, () => const ReportsScreen()),
      _Shortcut('timetable', Icons.table_chart, () => const TimetableScreen()),
      _Shortcut('curriculum', Icons.local_library, () => const LibraryScreen()),
      _Shortcut('sync_center', Icons.sync, () => const SyncCenterScreen()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) {
        final s = Session.instance;
        final items = _shortcuts(s);
        return Scaffold(
          appBar: AppBar(
            title: Text(s.isTeacher ? tr('teacher_dashboard') : tr('admin_dashboard')),
            actions: [
              const SyncChip(),
              IconButton(
                icon: const Icon(Icons.notifications_none),
                tooltip: tr('notifications'),
                onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsScreen())),
              ),
            ],
          ),
          drawer: _drawer(context, s),
          body: RefreshIndicator(
            onRefresh: () => SyncEngine.instance.syncNow(),
            child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const DemoBanner(),
              const UpdateCheckOnce(),
              _header(context, s),
              if (!s.isTeacher) _AdminStats(key: ValueKey(s.schoolId)),
              if (s.isTeacher) _TeacherStats(key: ValueKey(s.schoolId)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: GridView.count(
                  crossAxisCount: MediaQuery.of(context).size.width > 700 ? 4 : 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.95,
                  children: [
                    for (final it in items)
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => it.page())),
                          child: Padding(
                            padding: const EdgeInsets.all(8),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Icon(it.icon, size: 34, color: Theme.of(context).colorScheme.primary),
                              const SizedBox(height: 8),
                              Text(tr(it.key), textAlign: TextAlign.center, maxLines: 2,
                                  style: const TextStyle(fontWeight: FontWeight.w600)),
                            ]),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (!s.isTeacher)
                Padding(padding: const EdgeInsets.all(16), child: Text(tr('not_teacher_note'), textAlign: TextAlign.center)),
            ]),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, Session s) {
    final school = s.school;
    return Card(
      margin: const EdgeInsets.all(12),
      child: ListTile(
        leading: CircleAvatar(child: Text(_initial((s.user?['full_name'] ?? '') as String))),
        title: Text('${tr('welcome')}، ${s.user?['full_name'] ?? ''}'),
        subtitle: Text('${school?['name'] ?? ''}\n${tr('role')}: ${AppSettings.instance.isArabic ? _roleName(s.role) : s.role}'),
        isThreeLine: true,
      ),
    );
  }

  static String _initial(String name) => name.trim().isEmpty ? '?' : name.trim().substring(0, 1);

  static String _roleName(String r) {
    const ar = {
      'principal': 'مدير المدرسة',
      'deputy': 'وكيل المدرسة',
      'student_affairs': 'مسؤول شؤون الطلاب',
      'teacher': 'المعلم',
      'exam_officer': 'مسؤول الاختبارات',
      'accountant': 'المحاسب',
    };
    return ar[r] ?? r;
  }

  Drawer _drawer(BuildContext context, Session s) {
    return Drawer(
      child: ListView(children: [
        DrawerHeader(
          decoration: BoxDecoration(color: Theme.of(context).appBarTheme.backgroundColor),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.end, children: [
            Text(s.user?['full_name'] ?? '', style: const TextStyle(color: Colors.white, fontSize: 18)),
            Text(s.user?['username'] ?? '', style: const TextStyle(color: Colors.white70)),
          ]),
        ),
        if (s.schools.length > 1)
          for (final sc in s.schools)
            RadioListTile<String>(
              value: sc['id'] as String,
              groupValue: s.schoolId,
              title: Text(sc['name'] as String),
              onChanged: (v) {
                if (v != null) s.selectSchool(v);
                Navigator.pop(context);
              },
            ),
        ListTile(
          leading: const Icon(Icons.settings),
          title: Text(tr('settings')),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SettingsScreen())),
        ),
        ListTile(
          leading: const Icon(Icons.sync),
          title: Text(tr('sync_center')),
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SyncCenterScreen())),
        ),
      ]),
    );
  }
}

class _TeacherStats extends StatelessWidget {
  const _TeacherStats({super.key});
  @override
  Widget build(BuildContext context) {
    return AsyncView<List<int>>(
      load: () async {
        final r = Repo.instance;
        final a = await r.assignments();
        final st = await r.allStudents();
        final subs = await r.submissions();
        return [a.map((x) => x['class_id']).toSet().length, st.length, subs.where((x) => x['status'] == 'returned').length];
      },
      builder: (context, d, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(children: [
          _stat(context, d[0], tr('my_classes')),
          _stat(context, d[1], tr('my_students')),
          _stat(context, d[2], tr('wf_returned'), warn: d[2] > 0),
        ]),
      ),
    );
  }
}

Widget _stat(BuildContext context, int n, String label, {bool warn = false}) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            Text('$n', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: warn ? Colors.red : null)),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      ),
    );

Future<Map<String, dynamic>> _demoDashboard() async {
  final r = Repo.instance;
  final subs = await r.submissions();
  return {
    'students': (await r.allStudents()).length,
    'teachers': 1,
    'pending_submissions': subs.where((x) => ['submitted', 'resubmitted', 'under_review'].contains(x['status'])).length,
    'attendance_today': <String, int>{},
    'open_conflicts': 0,
  };
}

/// Real figures from the server (only shown when online); never invented.
class _AdminStats extends StatelessWidget {
  const _AdminStats({super.key});
  @override
  Widget build(BuildContext context) {
    final sid = Session.instance.schoolId;
    return FutureBuilder<dynamic>(
      future: Session.instance.demo ? _demoDashboard() : Api.instance.get('/api/schools/$sid/dashboard'),
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(padding: const EdgeInsets.all(12), child: Text(tr('requires_internet'), textAlign: TextAlign.center));
        }
        if (!snap.hasData) return const LinearProgressIndicator();
        final d = snap.data as Map;
        final att = (d['attendance_today'] as Map?) ?? {};
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(children: [
            Row(children: [
              _stat(context, (d['students'] ?? 0) as int, tr('students_count')),
              _stat(context, (d['teachers'] ?? 0) as int, AppSettings.instance.isArabic ? 'المعلمون' : 'Teachers'),
              _stat(context, (d['pending_submissions'] ?? 0) as int, tr('approvals'), warn: ((d['pending_submissions'] ?? 0) as int) > 0),
            ]),
            Row(children: [
              _stat(context, (att['present'] ?? 0) as int, tr('present')),
              _stat(context, (att['absent'] ?? 0) as int, tr('absent')),
              _stat(context, (d['open_conflicts'] ?? 0) as int, tr('st_review')),
            ]),
          ]),
        );
      },
    );
  }
}
