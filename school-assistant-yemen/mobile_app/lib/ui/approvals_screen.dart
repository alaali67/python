import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// Administrative review of teacher submissions (needs a connection: decisions are made on the server).
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});
  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  late Future<dynamic> _f;
  String get _base => '/api/schools/${Session.instance.schoolId}';

  Future<dynamic> _fetch() async {
    if (!Session.instance.demo) return Api.instance.get('$_base/submissions');
    final subs = await Repo.instance.submissions();
    return subs.where((x) => x['status'] != 'pending').toList();
  }

  @override
  void initState() {
    super.initState();
    _f = _fetch();
  }

  void _reload() => setState(() => _f = _fetch());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('approvals')), actions: const [SyncChip()]),
      body: FutureBuilder<dynamic>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) {
            return EmptyView(text: '${tr('requires_internet')}\n${snap.error}', icon: Icons.cloud_off);
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final list = (snap.data as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
          final open = list.where((s) => ['submitted', 'resubmitted', 'under_review'].contains(s['status'])).toList();
          final done = list.where((s) => !open.contains(s)).toList();
          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.all(10), children: [
              if (open.isEmpty) EmptyView(text: tr('empty'), icon: Icons.task_alt),
              for (final s in [...open, ...done])
                Card(
                  child: ListTile(
                    title: Text(s['title'] as String),
                    subtitle: Text('${s['teacher_name'] ?? ''}\n${((s['submitted_at'] ?? '') as String).replaceFirst('T', ' ').split('.').first}'),
                    isThreeLine: true,
                    trailing: StatusPill(s['status'] as String),
                    onTap: () async {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => _SubmissionDetail(id: s['id'] as String)));
                      _reload();
                    },
                  ),
                ),
            ]),
          );
        },
      ),
    );
  }
}

class _SubmissionDetail extends StatefulWidget {
  final String id;
  const _SubmissionDetail({required this.id});
  @override
  State<_SubmissionDetail> createState() => _SubmissionDetailState();
}

class _SubmissionDetailState extends State<_SubmissionDetail> {
  late Future<dynamic> _f;
  final _comment = TextEditingController();
  bool _busy = false;
  String get _path => '/api/schools/${Session.instance.schoolId}/submissions/${widget.id}';

  @override
  void initState() {
    super.initState();
    _f = Session.instance.demo ? _localDetail() : Api.instance.get(_path);
  }

  /// Test mode: same shape as the server's submission detail, built from data on the phone.
  Future<Map<String, dynamic>> _localDetail() async {
    final r = Repo.instance;
    final sub = (await r.submissions()).firstWhere((x) => x['id'] == widget.id);
    final out = Map<String, dynamic>.from(sub);
    out['reviews'] = await r.reviews(widget.id);
    final refId = sub['ref_id'] as String?;
    if (sub['kind'] == 'grades' && refId != null) {
      final exams = await r.exams();
      final exam = exams.firstWhere((e) => e['id'] == refId, orElse: () => <String, dynamic>{});
      if (exam.isNotEmpty) {
        final students = await r.studentsInClass(exam['class_id'] as String);
        final marks = await r.marks(refId);
        final rows = [
          for (final st in students)
            {
              'name': st['full_name'],
              'mark': marks[st['id']]?['mark'],
              'mark_status': marks[st['id']]?['mark_status'] ?? 'missing',
            }
        ];
        final missing = rows.where((x) => x['mark'] == null && x['mark_status'] == 'missing').length;
        out['content'] = {'exam': exam, 'rows': rows, 'incomplete': missing > 0, 'missing_count': missing};
      }
    } else if (sub['kind'] == 'lesson_plan' && refId != null) {
      for (final t in ['lesson', 'daily', 'weekly', 'monthly', 'semester', 'annual']) {
        for (final p in await r.plans(t)) {
          if (p['id'] == refId) out['content'] = p;
        }
      }
    }
    return out;
  }

  Future<void> _act(String action) async {
    if (action == 'return' && _comment.text.trim().isEmpty) {
      toast(context, tr('comment_required'), error: true);
      return;
    }
    if (action == 'approve' && !await confirmDialog(context, '${tr('approve')}?')) return;
    setState(() => _busy = true);
    try {
      final comment = _comment.text.trim().isEmpty ? null : _comment.text.trim();
      if (Session.instance.demo) {
        final sub = (await Repo.instance.submissions()).firstWhere((x) => x['id'] == widget.id);
        await Repo.instance.demoReview(sub, action, comment);
      } else {
        await Api.instance.post('$_path/review', {'action': action, 'comment': comment});
      }
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) toast(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('approvals'))),
      body: FutureBuilder<dynamic>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) return EmptyView(text: snap.error.toString(), icon: Icons.error_outline);
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final s = Map<String, dynamic>.from(snap.data as Map);
          final content = s['content'];
          final canAct = ['submitted', 'resubmitted', 'under_review'].contains(s['status']);
          return ListView(padding: const EdgeInsets.all(12), children: [
            ListTile(title: Text(s['title'] as String), trailing: StatusPill(s['status'] as String)),
            if ((s['note'] ?? '').toString().isNotEmpty) ListTile(title: Text(tr('notes')), subtitle: Text(s['note'].toString())),
            if (s['kind'] == 'grades' && content is Map) ..._grades(Map<String, dynamic>.from(content)),
            if (s['kind'] == 'lesson_plan' && content is Map) ..._plan(Map<String, dynamic>.from(content)),
            const Divider(),
            for (final r in (s['reviews'] as List? ?? const []))
              ListTile(dense: true, title: Text('${(r as Map)['action']}: ${r['comment'] ?? ''}')),
            if (canAct) ...[
              TextField(controller: _comment, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: tr('comment'))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: FilledButton.icon(
                        onPressed: _busy ? null : () => _act('approve'), icon: const Icon(Icons.check), label: Text(tr('approve')))),
                const SizedBox(width: 8),
                Expanded(
                    child: OutlinedButton.icon(
                        onPressed: _busy ? null : () => _act('return'), icon: const Icon(Icons.undo), label: Text(tr('return_for_fix')))),
              ]),
            ],
          ]);
        },
      ),
    );
  }

  List<Widget> _grades(Map<String, dynamic> c) {
    final exam = Map<String, dynamic>.from(c['exam'] as Map);
    final rows = (c['rows'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    return [
      ListTile(title: Text(exam['name'] as String), subtitle: Text('${tr('max_mark')}: ${exam['max_mark']}'
          '${c['incomplete'] == true ? '  — ${tr('incomplete_sheet')}: ${c['missing_count']}' : ''}')),
      for (var i = 0; i < rows.length; i++)
        ListTile(
          dense: true,
          leading: Text('${i + 1}'),
          title: Text(rows[i]['name'] as String),
          trailing: Text(rows[i]['mark'] == null ? tr('mark_${rows[i]['mark_status']}') : '${rows[i]['mark']}'),
        ),
    ];
  }

  List<Widget> _plan(Map<String, dynamic> p) {
    final content = Map<String, dynamic>.from((p['content'] as Map?) ?? {});
    return [
      ListTile(title: Text(p['title'] as String)),
      for (final e in content.entries) ListTile(title: Text(tr(e.key)), subtitle: Text('${e.value}')),
    ];
  }
}
