import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/strings.dart';
import '../core/sync_engine.dart';
import 'admin_setup_screen.dart';
import 'approvals_screen.dart';
import 'attendance_screen.dart';
import 'chat_screen.dart';
import 'grades_screen.dart';
import 'library_screen.dart';
import 'messages_screen.dart';
import 'my_classes_screen.dart';
import 'notifications_screen.dart';
import 'quote_ticker.dart';
import 'plans_screen.dart';
import 'reports_screen.dart';
import 'settings_screen.dart';
import 'students_screen.dart';
import 'submissions_screen.dart';
import 'sync_center_screen.dart';
import 'team_screen.dart';
import 'timetable_screen.dart';
import 'widgets.dart';

const _navy = Color(0xFF0F2547);
const _teal = Color(0xFF0F8F7E);
const _gold = Color(0xFFC9A227);

class Shortcut {
  final String key;
  final IconData icon;
  final Color color;
  final Widget Function() page;
  const Shortcut(this.key, this.icon, this.color, this.page);
}

String teamLabel() => AppSettings.instance.isArabic ? 'فريق المدرسة والنشاط' : 'Team & activity';

List<Shortcut> shortcutsFor(Session s) {
  if (s.isTeacher) {
    return [
      Shortcut('attendance', Icons.fact_check_rounded, const Color(0xFF0F8F7E), () => const AttendanceScreen()),
      Shortcut('grades', Icons.grading_rounded, const Color(0xFF2563EB), () => const GradesScreen()),
      Shortcut('lessons', Icons.edit_note_rounded, const Color(0xFFB7791F), () => const PlansScreen(initialType: 'lesson')),
      Shortcut('my_students', Icons.groups_rounded, const Color(0xFF7C3AED), () => const StudentsScreen()),
      Shortcut('my_classes', Icons.class_rounded, const Color(0xFF0E7490), () => const MyClassesScreen(bySubject: false)),
      Shortcut('my_subjects', Icons.menu_book_rounded, const Color(0xFF15803D), () => const MyClassesScreen(bySubject: true)),
      Shortcut('plans', Icons.calendar_month_rounded, const Color(0xFFC2410C), () => const PlansScreen(initialType: 'annual')),
      Shortcut('timetable', Icons.table_chart_rounded, const Color(0xFF0F2547), () => const TimetableScreen()),
      Shortcut('curriculum', Icons.local_library_rounded, const Color(0xFF9D174D), () => const LibraryScreen()),
      Shortcut('chat', Icons.forum_rounded, const Color(0xFF0891B2), () => const ChatListScreen()),
      Shortcut('messages', Icons.campaign_rounded, const Color(0xFFDC2626), () => const MessagesScreen()),
      Shortcut('my_submissions', Icons.outbox_rounded, const Color(0xFF4F46E5), () => const SubmissionsScreen()),
      Shortcut('sync_center', Icons.sync_rounded, const Color(0xFF475569), () => const SyncCenterScreen()),
    ];
  }
  return [
    if (s.can('submissions.review'))
      Shortcut('approvals', Icons.task_alt_rounded, const Color(0xFF0F8F7E), () => const ApprovalsScreen()),
    if (s.can('users.manage') && !s.demo)
      Shortcut('setup', Icons.admin_panel_settings_rounded, const Color(0xFF0F2547), () => const AdminSetupScreen()),
    Shortcut('team', Icons.diversity_3_rounded, const Color(0xFF2563EB), () => const TeamScreen()),
    Shortcut('chat', Icons.forum_rounded, const Color(0xFF0891B2), () => const ChatListScreen()),
    if (s.can('students.view')) Shortcut('my_students', Icons.groups_rounded, const Color(0xFF7C3AED), () => const StudentsScreen()),
    Shortcut('messages', Icons.campaign_rounded, const Color(0xFFDC2626), () => const MessagesScreen()),
    if (s.can('reports.view')) Shortcut('reports', Icons.summarize_rounded, const Color(0xFFB7791F), () => const ReportsScreen()),
    Shortcut('timetable', Icons.table_chart_rounded, const Color(0xFF0F2547), () => const TimetableScreen()),
    Shortcut('curriculum', Icons.local_library_rounded, const Color(0xFF9D174D), () => const LibraryScreen()),
    Shortcut('notifications', Icons.notifications_rounded, const Color(0xFFC2410C), () => const NotificationsScreen()),
    Shortcut('sync_center', Icons.sync_rounded, const Color(0xFF475569), () => const SyncCenterScreen()),
  ];
}

String labelOf(String key) =>
    key == 'team'
        ? teamLabel()
        : key == 'chat'
            ? (AppSettings.instance.isArabic ? 'الدردشة' : 'Chat')
            : key == 'setup'
                ? (AppSettings.instance.isArabic ? 'إدارة المدرسة' : 'School setup')
                : tr(key);

String roleName(String r) {
  if (!AppSettings.instance.isArabic) return r.replaceAll('_', ' ');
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

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    Repo.instance.touchPresence();
  }

  void _open(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Session.instance,
      builder: (context, _) {
        final s = Session.instance;
        final items = shortcutsFor(s);
        final wide = MediaQuery.of(context).size.width > 700;
        return Scaffold(
          extendBodyBehindAppBar: true,
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            elevation: 0,
            scrolledUnderElevation: 0,
            title: Text(s.isTeacher ? tr('teacher_dashboard') : tr('admin_dashboard'),
                style: const TextStyle(fontWeight: FontWeight.bold)),
            actions: [
              IconButton(
                icon: const Icon(Icons.forum_rounded),
                tooltip: labelOf('chat'),
                onPressed: () => _open(const ChatListScreen()),
              ),
              IconButton(
                icon: const Icon(Icons.notifications_none_rounded),
                tooltip: tr('notifications'),
                onPressed: () => _open(const NotificationsScreen()),
              ),
              PopupMenuButton<int>(
                icon: const Icon(Icons.more_vert_rounded),
                tooltip: AppSettings.instance.isArabic ? 'القائمة' : 'Menu',
                onSelected: (i) {
                  if (i == -1) {
                    _open(const SettingsScreen());
                  } else {
                    _open(items[i].page());
                  }
                },
                itemBuilder: (_) => [
                  for (var i = 0; i < items.length; i++)
                    PopupMenuItem<int>(
                      value: i,
                      child: Row(children: [
                        Icon(items[i].icon, color: items[i].color, size: 20),
                        const SizedBox(width: 12),
                        Text(labelOf(items[i].key)),
                      ]),
                    ),
                  const PopupMenuDivider(),
                  PopupMenuItem<int>(
                    value: -1,
                    child: Row(children: [
                      const Icon(Icons.settings_rounded, size: 20),
                      const SizedBox(width: 12),
                      Text(tr('settings')),
                    ]),
                  ),
                ],
              ),
            ],
          ),
          drawer: AppDrawer(onOpen: _open),
          bottomNavigationBar: const SafeArea(top: false, child: QuoteTicker()),
          body: RefreshIndicator(
            onRefresh: () => SyncEngine.instance.syncNow(),
            child: ListView(padding: EdgeInsets.zero, children: [
              _HeroHeader(session: s),
              const UpdateCheckOnce(),
              const DemoBanner(),
              const SizedBox(height: 10),
              if (s.isTeacher) _TeacherStats(key: ValueKey('t${s.schoolId}')) else _AdminStats(key: ValueKey('a${s.schoolId}')),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Text(AppSettings.instance.isArabic ? 'الخدمات' : 'Services',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: GridView.count(
                  crossAxisCount: wide ? 5 : 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.92,
                  children: [for (final it in items) _Tile(it: it, onTap: () => _open(it.page()))],
                ),
              ),
              if (!s.isTeacher)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(tr('not_teacher_note'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
                ),
              const SizedBox(height: 24),
            ]),
          ),
        );
      },
    );
  }
}

/// Banner with the school background artwork, greeting and live sync status.
class _HeroHeader extends StatelessWidget {
  final Session session;
  const _HeroHeader({required this.session});

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final name = (session.user?['full_name'] ?? '') as String;
    return Container(
      height: 210 + top,
      decoration: const BoxDecoration(
        image: DecorationImage(image: AssetImage('assets/bg.jpg'), fit: BoxFit.cover, alignment: Alignment.centerLeft),
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [_navy.withValues(alpha: 0.92), _navy.withValues(alpha: 0.55), _teal.withValues(alpha: 0.35)],
          ),
        ),
        padding: EdgeInsets.fromLTRB(20, top + 60, 20, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            CircleAvatar(
              radius: 26,
              backgroundColor: _gold,
              child: Text(name.trim().isEmpty ? '?' : name.trim().substring(0, 1),
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${tr('welcome')}، $name',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold)),
                Text('${roleName(session.role)} • ${session.school?['name'] ?? ''}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70)),
              ]),
            ),
          ]),
          const Spacer(),
          const SyncChip(),
        ]),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final Shortcut it;
  final VoidCallback onTap;
  const _Tile({required this.it, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF151F2E) : Colors.white,
      borderRadius: BorderRadius.circular(18),
      elevation: dark ? 0 : 1.5,
      shadowColor: Colors.black12,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: it.color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(it.icon, size: 28, color: dark ? it.color.withValues(alpha: 0.95) : it.color),
            ),
            const SizedBox(height: 8),
            Text(labelOf(it.key),
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

/// The "three lines" menu: profile, every section, team, settings and sign-out.
class AppDrawer extends StatelessWidget {
  final void Function(Widget page) onOpen;
  const AppDrawer({super.key, required this.onOpen});

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final name = (s.user?['full_name'] ?? '') as String;
    void go(Widget page) {
      Navigator.pop(context);
      onOpen(page);
    }

    return Drawer(
      child: Column(children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            image: DecorationImage(image: AssetImage('assets/bg.jpg'), fit: BoxFit.cover, alignment: Alignment.centerLeft),
          ),
          child: Container(
            color: _navy.withValues(alpha: 0.72),
            padding: EdgeInsets.fromLTRB(18, MediaQuery.of(context).padding.top + 18, 18, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: _gold,
                child: Text(name.trim().isEmpty ? '?' : name.trim().substring(0, 1),
                    style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 10),
              Text(name, style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
              Text(roleName(s.role), style: const TextStyle(color: Colors.white70)),
              const SizedBox(height: 6),
              Row(children: [
                Container(width: 9, height: 9, decoration: const BoxDecoration(color: Colors.greenAccent, shape: BoxShape.circle)),
                const SizedBox(width: 6),
                Text(AppSettings.instance.isArabic ? 'متصل الآن' : 'Active now', style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ]),
          ),
        ),
        Expanded(
          child: ListView(padding: EdgeInsets.zero, children: [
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
              leading: const Icon(Icons.dashboard_rounded, color: _teal),
              title: Text(s.isTeacher ? tr('teacher_dashboard') : tr('admin_dashboard')),
              onTap: () => Navigator.pop(context),
            ),
            for (final it in shortcutsFor(s))
              ListTile(leading: Icon(it.icon, color: it.color), title: Text(labelOf(it.key)), onTap: () => go(it.page())),
            if (s.isTeacher)
              ListTile(
                leading: const Icon(Icons.diversity_3_rounded, color: Color(0xFF2563EB)),
                title: Text(AppSettings.instance.isArabic ? 'نشاطي' : 'My activity'),
                onTap: () => go(const TeamScreen()),
              ),
            const Divider(),
            ListTile(leading: const Icon(Icons.settings_rounded), title: Text(tr('settings')), onTap: () => go(const SettingsScreen())),
            ListTile(
              leading: const Icon(Icons.logout_rounded, color: Colors.red),
              title: Text(tr('logout'), style: const TextStyle(color: Colors.red)),
              onTap: () async {
                final ok = await confirmDialog(context, tr('logout_confirm_clean'));
                if (!ok) return;
                if (context.mounted) Navigator.pop(context);
                await Session.instance.logoutAndWipe();
              },
            ),
          ]),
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
          _stat(context, d[0], tr('my_classes'), Icons.class_rounded, _teal),
          _stat(context, d[1], tr('my_students'), Icons.groups_rounded, const Color(0xFF7C3AED)),
          _stat(context, d[2], tr('wf_returned'), Icons.undo_rounded, d[2] > 0 ? Colors.red : Colors.grey),
        ]),
      ),
    );
  }
}

Widget _stat(BuildContext context, int n, String label, IconData icon, Color color) => Expanded(
      child: Card(
        elevation: 0,
        color: color.withValues(alpha: 0.10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Column(children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(height: 4),
            Text('$n', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color)),
            Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          ]),
        ),
      ),
    );

Future<Map<String, dynamic>> _demoDashboard() async {
  final r = Repo.instance;
  final subs = await r.submissions();
  final staff = await r.staff();
  return {
    'students': (await r.allStudents()).length,
    'teachers': staff.where((x) => x['role'] == 'teacher').length,
    'pending_submissions': subs.where((x) => ['submitted', 'resubmitted', 'under_review'].contains(x['status'])).length,
    'activity_today': (await r.activity())
        .where((a) => ((a['created_at'] ?? '') as String).startsWith(DateTime.now().toIso8601String().substring(0, 10)))
        .length,
  };
}

/// Real figures (server, or the phone in test mode); never invented.
class _AdminStats extends StatelessWidget {
  const _AdminStats({super.key});
  @override
  Widget build(BuildContext context) {
    final sid = Session.instance.schoolId;
    final ar = AppSettings.instance.isArabic;
    return FutureBuilder<dynamic>(
      future: Session.instance.demo ? _demoDashboard() : Api.instance.get('/api/schools/$sid/dashboard'),
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(padding: const EdgeInsets.all(12), child: Text(tr('requires_internet'), textAlign: TextAlign.center));
        }
        if (!snap.hasData) return const LinearProgressIndicator();
        final d = snap.data as Map;
        final pending = (d['pending_submissions'] ?? 0) as int;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(children: [
            _stat(context, (d['students'] ?? 0) as int, tr('students_count'), Icons.groups_rounded, const Color(0xFF7C3AED)),
            _stat(context, (d['teachers'] ?? 0) as int, ar ? 'المعلمون' : 'Teachers', Icons.person_rounded, _teal),
            _stat(context, pending, tr('approvals'), Icons.task_alt_rounded, pending > 0 ? Colors.red : Colors.grey),
            _stat(context, (d['activity_today'] ?? (d['recent_activity'] as List?)?.length ?? 0) as int,
                ar ? 'نشاط اليوم' : 'Today', Icons.bolt_rounded, _gold),
          ]),
        );
      },
    );
  }
}
