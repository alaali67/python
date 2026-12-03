import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import 'widgets.dart';

const _icons = {
  'attendance': Icons.fact_check_rounded,
  'marks': Icons.grading_rounded,
  'exam': Icons.assignment_rounded,
  'submission': Icons.outbox_rounded,
  'plan': Icons.edit_note_rounded,
  'message': Icons.mail_rounded,
  'approved': Icons.check_circle_rounded,
  'returned': Icons.undo_rounded,
};

String _actionLabel(String a) {
  final ar = AppSettings.instance.isArabic;
  const mAr = {
    'attendance': 'رصد الحضور',
    'marks': 'رصد الدرجات',
    'exam': 'إنشاء اختبار',
    'submission': 'إرسال للإدارة',
    'plan': 'حفظ خطة / تحضير',
    'message': 'إرسال رسالة',
    'approved': 'اعتماد إرسالية',
    'returned': 'إعادة إرسالية للتعديل',
  };
  return ar ? (mAr[a] ?? a) : a;
}

String ago(String? iso) {
  final t = iso == null ? null : DateTime.tryParse(iso);
  if (t == null) return '—';
  final d = DateTime.now().difference(t.toLocal());
  final ar = AppSettings.instance.isArabic;
  if (d.inMinutes < 2) return ar ? 'الآن' : 'now';
  if (d.inMinutes < 60) return ar ? 'منذ ${d.inMinutes} دقيقة' : '${d.inMinutes} min ago';
  if (d.inHours < 24) return ar ? 'منذ ${d.inHours} ساعة' : '${d.inHours} h ago';
  return ar ? 'منذ ${d.inDays} يوم' : '${d.inDays} d ago';
}

/// Administration: every staff member with status and what they did. Teacher: own activity only.
class TeamScreen extends StatelessWidget {
  const TeamScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final s = Session.instance;
    final ar = AppSettings.instance.isArabic;
    final admin = !s.isTeacher;
    return Scaffold(
      appBar: AppBar(title: Text(admin ? (ar ? 'فريق المدرسة والنشاط' : 'Team & activity') : (ar ? 'نشاطي' : 'My activity'))),
      body: AsyncView<List<dynamic>>(
        load: () async {
          final r = Repo.instance;
          final staff = admin ? await r.staff() : <Map<String, dynamic>>[];
          final seen = <String, DateTime?>{for (final m in staff) m['id'] as String: await r.lastSeen(m['id'] as String)};
          return [staff, seen, await r.activity(userId: admin ? null : s.userId)];
        },
        builder: (context, d, reload) {
          final staff = d[0] as List<Map<String, dynamic>>;
          final seen = d[1] as Map<String, DateTime?>;
          final acts = d[2] as List<Map<String, dynamic>>;
          return RefreshIndicator(
            onRefresh: () async => reload(),
            child: ListView(padding: const EdgeInsets.all(12), children: [
              if (admin) ...[
                Text(ar ? 'الأعضاء' : 'Members', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                for (final m in staff)
                  Card(
                    child: ListTile(
                      leading: Stack(children: [
                        CircleAvatar(child: Text(((m['full_name'] ?? '?') as String).substring(0, 1))),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: _online(seen[m['id']]) ? Colors.green : Colors.grey,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 2),
                            ),
                          ),
                        ),
                      ]),
                      title: Text((m['full_name'] ?? '') as String),
                      subtitle: Text('${_role(m['role'] as String?)} • ${_online(seen[m['id']]) ? (ar ? 'نشط الآن' : 'active now') : '${ar ? 'آخر نشاط' : 'last seen'}: ${ago(seen[m['id']]?.toIso8601String())}'}'),
                      trailing: Text('${acts.where((a) => a['user_id'] == m['id']).length}'),
                      onTap: () => _showUser(context, m, acts.where((a) => a['user_id'] == m['id']).toList()),
                    ),
                  ),
                const SizedBox(height: 12),
              ],
              Text(ar ? 'آخر النشاطات' : 'Recent activity', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              if (acts.isEmpty) const EmptyView(icon: Icons.bolt_rounded),
              for (final a in acts.take(100)) _ActivityTile(a: a, showUser: admin),
            ]),
          );
        },
      ),
    );
  }

  static bool _online(DateTime? t) => t != null && DateTime.now().difference(t).inMinutes < 10;

  static String _role(String? r) {
    final ar = AppSettings.instance.isArabic;
    if (r == 'teacher') return ar ? 'معلم' : 'Teacher';
    if (r == 'principal') return ar ? 'مدير المدرسة' : 'Principal';
    return r ?? '';
  }

  void _showUser(BuildContext context, Map<String, dynamic> m, List<Map<String, dynamic>> acts) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (_, ctl) => ListView(controller: ctl, padding: const EdgeInsets.all(12), children: [
          Text((m['full_name'] ?? '') as String, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (acts.isEmpty) const EmptyView(icon: Icons.bolt_rounded),
          for (final a in acts) _ActivityTile(a: a, showUser: false),
        ]),
      ),
    );
  }
}

class _ActivityTile extends StatelessWidget {
  final Map<String, dynamic> a;
  final bool showUser;
  const _ActivityTile({required this.a, required this.showUser});

  @override
  Widget build(BuildContext context) {
    final action = (a['action'] ?? '') as String;
    return Card(
      elevation: 0,
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: Theme.of(context).colorScheme.primary.withValues(alpha: 0.12),
          child: Icon(_icons[action] ?? Icons.bolt_rounded, color: Theme.of(context).colorScheme.primary),
        ),
        title: Text(showUser ? '${a['user_name'] ?? ''} — ${_actionLabel(action)}' : _actionLabel(action)),
        subtitle: Text('${a['detail'] ?? ''}'),
        trailing: Text(ago(a['created_at'] as String?), style: const TextStyle(fontSize: 11)),
      ),
    );
  }
}
