import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/sync_engine.dart';
import 'team_screen.dart' show ago;
import 'widgets.dart';

bool get _ar => AppSettings.instance.isArabic;
String get _base => '/api/schools/${Session.instance.schoolId}/admin';

/// إدارة المدرسة: teachers & accounts, classes & students, subjects, teaching assignments.
class AdminSetupScreen extends StatefulWidget {
  const AdminSetupScreen({super.key});
  @override
  State<AdminSetupScreen> createState() => _AdminSetupScreenState();
}

class _AdminSetupScreenState extends State<AdminSetupScreen> {
  late Future<dynamic> _f;

  @override
  void initState() {
    super.initState();
    _f = Api.instance.get('$_base/overview');
  }

  void _reload() {
    setState(() => _f = Api.instance.get('$_base/overview'));
    SyncEngine.instance.syncNow();
  }

  Future<void> _run(Future<dynamic> Function() action, {String? ok}) async {
    try {
      await action();
      if (ok != null && mounted) toast(context, ok);
      _reload();
    } on ApiException catch (e) {
      if (mounted) toast(context, e.isNetwork ? (_ar ? 'يحتاج اتصالًا بالإنترنت' : 'Needs internet') : e.toString(), error: true);
    }
  }

  Future<Map<String, String>?> _form(String title, List<(String, String, bool)> fields, {Map<String, List<(String, String)>>? choices}) {
    final ctl = {for (final f in fields) f.$1: TextEditingController()};
    final sel = <String, String>{for (final e in (choices ?? {}).entries) if (e.value.isNotEmpty) e.key: e.value.first.$1};
    return showDialog<Map<String, String>>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(title),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final e in (choices ?? {}).entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: sel[e.key],
                    decoration: InputDecoration(labelText: _labelFor(e.key)),
                    items: [for (final o in e.value) DropdownMenuItem(value: o.$1, child: Text(o.$2, overflow: TextOverflow.ellipsis))],
                    onChanged: (v) => set(() => sel[e.key] = v ?? ''),
                  ),
                ),
              for (final f in fields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: ctl[f.$1],
                    minLines: f.$3 ? 4 : 1,
                    maxLines: f.$3 ? 12 : 1,
                    textDirection: f.$1 == 'username' ? TextDirection.ltr : null,
                    decoration: InputDecoration(labelText: f.$2, alignLabelWithHint: true),
                  ),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: Text(_ar ? 'إلغاء' : 'Cancel')),
            FilledButton(
              onPressed: () => Navigator.pop(c, {...sel, for (final f in fields) f.$1: ctl[f.$1]!.text.trim()}),
              child: Text(_ar ? 'حفظ' : 'Save'),
            ),
          ],
        ),
      ),
    );
  }

  String _labelFor(String k) => switch (k) {
        'role' => _ar ? 'الدور' : 'Role',
        'level' => _ar ? 'المستوى' : 'Grade',
        'class_id' => _ar ? 'الصف' : 'Class',
        'subject_id' => _ar ? 'المادة' : 'Subject',
        'teacher_user_id' => _ar ? 'المعلم' : 'Teacher',
        _ => k,
      };

  void _showCode(String username, String code) {
    final text = _ar
        ? 'مرحبًا، هذا حسابك في تطبيق «مساعد الإدارة المدرسية والمعلم المتميز»:\nاسم المستخدم: $username\nرمز التفعيل: $code\nافتح التطبيق ← تفعيل الحساب ← أدخل البيانات واختر كلمة مرورك.'
        : 'Your School Assistant account:\nUsername: $username\nActivation code: $code\nOpen the app → Activate account.';
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(_ar ? 'رمز التفعيل' : 'Activation code'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(username, textDirection: TextDirection.ltr),
          const SizedBox(height: 8),
          SelectableText(code,
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontSize: 30, letterSpacing: 4, fontWeight: FontWeight.bold, color: Color(0xFF0F8F7E))),
          const SizedBox(height: 8),
          Text(_ar ? 'صالح لمدة 7 أيام ولمرة واحدة. لا يظهر مرة أخرى.' : 'Valid once, for 7 days.', textAlign: TextAlign.center),
        ]),
        actions: [
          TextButton.icon(
            icon: const Icon(Icons.copy),
            label: Text(_ar ? 'نسخ الرسالة' : 'Copy message'),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              toast(context, _ar ? 'تم النسخ — أرسلها للمعلم عبر واتساب' : 'Copied');
            },
          ),
          FilledButton(onPressed: () => Navigator.pop(c), child: Text(_ar ? 'تم' : 'Done')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_ar ? 'إدارة المدرسة' : 'School setup'),
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [
              Tab(text: _ar ? 'المعلمون والحسابات' : 'Staff'),
              Tab(text: _ar ? 'الصفوف والطلاب' : 'Classes & students'),
              Tab(text: _ar ? 'المواد' : 'Subjects'),
              Tab(text: _ar ? 'التكليفات' : 'Assignments'),
            ],
          ),
        ),
        body: FutureBuilder<dynamic>(
          future: _f,
          builder: (context, snap) {
            if (snap.hasError) {
              return EmptyView(icon: Icons.cloud_off, text: '${_ar ? 'يحتاج اتصالًا بالإنترنت' : 'Needs internet'}\n${snap.error}');
            }
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final d = Map<String, dynamic>.from(snap.data as Map);
            List<Map<String, dynamic>> L(String k) => ((d[k] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
            final users = L('users'), classes = L('classes'), subjects = L('subjects'), grades = L('grades'), asg = L('assignments');
            final teachers = users.where((u) => u['role'] == 'teacher').toList();
            String nameOf(List<Map<String, dynamic>> l, dynamic id, [String key = 'name']) =>
                '${l.firstWhere((x) => x['id'] == id, orElse: () => {key: '—'})[key]}';
            return TabBarView(children: [
              _tab(
                fab: () async {
                  final r = await _form(_ar ? 'حساب جديد' : 'New account', [
                    ('full_name', _ar ? 'الاسم الكامل' : 'Full name', false),
                    ('username', _ar ? 'اسم المستخدم (إنجليزي بدون مسافات)' : 'Username (no spaces)', false),
                  ], choices: {
                    'role': [
                      ('teacher', _ar ? 'معلم' : 'Teacher'),
                      ('deputy', _ar ? 'وكيل المدرسة' : 'Deputy'),
                      ('student_affairs', _ar ? 'شؤون الطلاب' : 'Student affairs'),
                      ('exam_officer', _ar ? 'مسؤول الاختبارات' : 'Exam officer'),
                      ('accountant', _ar ? 'المحاسب' : 'Accountant'),
                    ]
                  });
                  if (r == null) return;
                  try {
                    final res = Map<String, dynamic>.from(await Api.instance.post('$_base/staff', r) as Map);
                    _reload();
                    _showCode('${(res['user'] as Map)['username']}', '${res['activation_code']}');
                  } on ApiException catch (e) {
                    if (mounted) toast(context, e.toString(), error: true);
                  }
                },
                fabLabel: _ar ? 'إضافة معلم / موظف' : 'Add staff',
                children: [
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.school_rounded, color: Color(0xFF0F8F7E)),
                      title: Text('${(d['school'] as Map)['name']}'),
                      subtitle: Text(_ar ? 'اضغط لتغيير اسم المدرسة' : 'Tap to rename the school'),
                      trailing: const Icon(Icons.edit),
                      onTap: () async {
                        final r = await _form(_ar ? 'اسم المدرسة' : 'School name', [('name', _ar ? 'الاسم' : 'Name', false)]);
                        if (r != null && (r['name'] ?? '').isNotEmpty) {
                          await _run(() => Api.instance.post('$_base/school', r), ok: _ar ? 'تم الحفظ' : 'Saved');
                        }
                      },
                    ),
                  ),
                  for (final u in users)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: u['status'] == 'active' ? const Color(0xFF0F2547) : Colors.grey,
                          child: Text('${u['full_name'] ?? '?'}'.substring(0, 1), style: const TextStyle(color: Colors.white)),
                        ),
                        title: Text('${u['full_name']}'),
                        subtitle: Text('${u['username']} • ${_role(u['role'] as String?)} • ${_status(u)}'),
                        trailing: u['id'] == Session.instance.userId
                            ? null
                            : PopupMenuButton<String>(
                                onSelected: (v) async {
                                  if (v == 'reset') {
                                    try {
                                      final res = Map<String, dynamic>.from(await Api.instance.post('$_base/users/${u['id']}/reset', {}) as Map);
                                      _reload();
                                      _showCode('${res['username']}', '${res['activation_code']}');
                                    } on ApiException catch (e) {
                                      if (mounted) toast(context, e.toString(), error: true);
                                    }
                                  } else {
                                    await _run(() => Api.instance.post('$_base/users/${u['id']}/status', {'status': v}));
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(value: 'reset', child: Text(_ar ? 'رمز تفعيل جديد' : 'New activation code')),
                                  if (u['membership_status'] == 'active')
                                    PopupMenuItem(value: 'suspended', child: Text(_ar ? 'إيقاف الحساب' : 'Suspend'))
                                  else
                                    PopupMenuItem(value: 'active', child: Text(_ar ? 'تنشيط الحساب' : 'Activate')),
                                ],
                              ),
                      ),
                    ),
                ],
              ),
              _tab(
                fab: () async {
                  final r = await _form(_ar ? 'صف / شعبة جديدة' : 'New class', [('section', _ar ? 'الشعبة (مثل أ)' : 'Section', false)],
                      choices: {'level': [for (final g in grades) ('${g['level']}', '${g['name']}')]});
                  if (r != null) {
                    await _run(() => Api.instance.post('$_base/classes', {'level': int.tryParse(r['level'] ?? '') ?? 1, 'section': r['section']}),
                        ok: _ar ? 'تمت إضافة الصف' : 'Class added');
                  }
                },
                fabLabel: _ar ? 'إضافة صف' : 'Add class',
                children: [
                  if (classes.isEmpty) EmptyView(icon: Icons.class_, text: _ar ? 'أضف أول صف من الزر بالأسفل' : 'Add your first class'),
                  for (final c in classes)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.class_rounded, color: Color(0xFF0F8F7E)),
                        title: Text('${c['name']}'),
                        subtitle: Text('${_ar ? 'عدد الطلاب' : 'Students'}: ${c['students']}'),
                        trailing: TextButton.icon(
                          icon: const Icon(Icons.person_add_alt_1),
                          label: Text(_ar ? 'إضافة طلاب' : 'Add students'),
                          onPressed: () async {
                            final r = await _form(_ar ? 'طلاب ${c['name']}' : 'Students of ${c['name']}',
                                [('names', _ar ? 'أسماء الطلاب (كل اسم في سطر)' : 'Student names (one per line)', true)]);
                            if (r != null && (r['names'] ?? '').isNotEmpty) {
                              await _run(() => Api.instance.post('$_base/students', {'class_id': c['id'], 'names': r['names']}),
                                  ok: _ar ? 'تمت إضافة الطلاب' : 'Students added');
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
              _tab(
                fab: () async {
                  final r = await _form(_ar ? 'مادة جديدة' : 'New subject', [('name', _ar ? 'اسم المادة' : 'Subject name', false)]);
                  if (r != null && (r['name'] ?? '').isNotEmpty) {
                    await _run(() => Api.instance.post('$_base/subjects', r), ok: _ar ? 'تمت الإضافة' : 'Added');
                  }
                },
                fabLabel: _ar ? 'إضافة مادة' : 'Add subject',
                children: [
                  for (final s in subjects) Card(child: ListTile(leading: const Icon(Icons.menu_book_rounded), title: Text('${s['name']}'))),
                ],
              ),
              _tab(
                fab: () async {
                  if (teachers.isEmpty || classes.isEmpty) {
                    toast(context, _ar ? 'أضف معلمًا وصفًا أولًا' : 'Add a teacher and a class first', error: true);
                    return;
                  }
                  final r = await _form(_ar ? 'تكليف معلم' : 'Assign teacher', [], choices: {
                    'teacher_user_id': [for (final t in teachers) ('${t['id']}', '${t['full_name']}')],
                    'class_id': [for (final c in classes) ('${c['id']}', '${c['name']}')],
                    'subject_id': [for (final s in subjects) ('${s['id']}', '${s['name']}')],
                  });
                  if (r != null) await _run(() => Api.instance.post('$_base/assignments', r), ok: _ar ? 'تم التكليف' : 'Assigned');
                },
                fabLabel: _ar ? 'تكليف معلم بصف ومادة' : 'Assign',
                children: [
                  if (asg.isEmpty)
                    EmptyView(icon: Icons.assignment_ind, text: _ar ? 'المعلم يرى فقط الصفوف والمواد المكلف بها' : 'Teachers only see what they are assigned'),
                  for (final a in asg)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.assignment_ind_rounded, color: Color(0xFF2563EB)),
                        title: Text(nameOf(users, a['teacher_user_id'], 'full_name')),
                        subtitle: Text('${nameOf(classes, a['class_id'])} — ${nameOf(subjects, a['subject_id'])}'),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () async {
                            if (await confirmDialog(context, _ar ? 'سحب هذا التكليف؟' : 'Remove assignment?')) {
                              await _run(() => _delete('$_base/assignments/${a['id']}'));
                            }
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ]);
          },
        ),
      ),
    );
  }

  Future<dynamic> _delete(String path) => Api.instance.delete(path);

  Widget _tab({required List<Widget> children, required VoidCallback fab, required String fabLabel}) => Scaffold(
        floatingActionButton: FloatingActionButton.extended(
            heroTag: fabLabel, onPressed: fab, icon: const Icon(Icons.add), label: Text(fabLabel)),
        body: RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.fromLTRB(10, 10, 10, 90), children: children),
        ),
      );

  static String _role(String? r) => switch (r) {
        'principal' => _ar ? 'مدير المدرسة' : 'Principal',
        'teacher' => _ar ? 'معلم' : 'Teacher',
        'deputy' => _ar ? 'وكيل' : 'Deputy',
        'student_affairs' => _ar ? 'شؤون الطلاب' : 'Student affairs',
        'exam_officer' => _ar ? 'الاختبارات' : 'Exams',
        'accountant' => _ar ? 'المحاسب' : 'Accountant',
        _ => r ?? '',
      };

  static String _status(Map<String, dynamic> u) {
    if (u['membership_status'] == 'suspended') return _ar ? 'موقوف' : 'suspended';
    if (u['status'] == 'pending') return _ar ? 'بانتظار التفعيل' : 'awaiting activation';
    final ls = u['last_seen'];
    return ls == null ? (_ar ? 'لم يدخل بعد' : 'never') : '${_ar ? 'آخر نشاط' : 'seen'} ${ago('${ls}Z')}';
  }
}
