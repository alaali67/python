import 'package:flutter/material.dart';

import '../core/logic.dart';
import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

const examTypes = ['monthly', 'participation', 'homework', 'semester', 'final', 'other'];

class GradesScreen extends StatelessWidget {
  const GradesScreen({super.key});

  Future<void> _newExam(BuildContext context, List<Map<String, dynamic>> asg, Map<String, String> cn, Map<String, String> sn, VoidCallback reload) async {
    if (asg.isEmpty) return;
    Map<String, dynamic>? a = asg.first;
    String type = 'monthly';
    final name = TextEditingController();
    final max = TextEditingController(text: '20');
    final key = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('new_exam')),
          content: Form(
            key: key,
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                AssignmentPicker(assignments: asg, classNames: cn, subjectNames: sn, value: a, onChanged: (v) => set(() => a = v)),
                const SizedBox(height: 10),
                TextFormField(
                  controller: name,
                  decoration: InputDecoration(labelText: tr('exam_name')),
                  validator: (v) => (v ?? '').trim().isEmpty ? tr('exam_name') : null,
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  value: type,
                  decoration: InputDecoration(labelText: tr('exam_type')),
                  items: [for (final t in examTypes) DropdownMenuItem(value: t, child: Text(tr(t)))],
                  onChanged: (v) => set(() => type = v ?? 'monthly'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: max,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('max_mark')),
                  validator: (v) {
                    final x = double.tryParse((v ?? '').trim());
                    return (x == null || x <= 0 || x > 1000) ? tr('invalid_mark') : null;
                  },
                ),
              ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
            FilledButton(
                onPressed: () {
                  if (key.currentState!.validate()) Navigator.pop(c, true);
                },
                child: Text(tr('save'))),
          ],
        ),
      ),
    );
    if (ok == true && a != null) {
      await Repo.instance.createExam(a!, name.text.trim(), type, double.parse(max.text.trim()));
      reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('grades')), actions: const [SyncChip()]),
      body: AsyncView<List<dynamic>>(
        load: () async {
          final r = Repo.instance;
          return [await r.exams(), await r.assignments(), await r.classNames(), await r.subjectNames()];
        },
        builder: (context, d, reload) {
          final exams = d[0] as List<Map<String, dynamic>>;
          final asg = d[1] as List<Map<String, dynamic>>;
          final cn = d[2] as Map<String, String>;
          final sn = d[3] as Map<String, String>;
          return Scaffold(
            floatingActionButton: asg.isEmpty
                ? null
                : FloatingActionButton.extended(
                    onPressed: () => _newExam(context, asg, cn, sn, reload),
                    icon: const Icon(Icons.add),
                    label: Text(tr('new_exam'))),
            body: exams.isEmpty
                ? const EmptyView()
                : ListView(
                    padding: const EdgeInsets.fromLTRB(10, 10, 10, 90),
                    children: [
                      for (final e in exams)
                        Card(
                          child: ListTile(
                            leading: Icon(e['status'] == 'approved' ? Icons.lock : Icons.assignment,
                                color: e['status'] == 'approved' ? Colors.green : null),
                            title: Text(e['name'] as String),
                            subtitle: Text('${cn[e['class_id']] ?? ''} — ${sn[e['subject_id']] ?? ''}\n'
                                '${tr((e['exam_type'] ?? 'other') as String)} — ${tr('max_mark')}: ${e['max_mark']}'),
                            isThreeLine: true,
                            trailing: e['_local_status'] != 'synced'
                                ? StatusPill(e['_local_status'] as String)
                                : (e['status'] == 'approved' ? StatusPill('approved') : null),
                            onTap: () async {
                              await Navigator.push(context, MaterialPageRoute(builder: (_) => MarksScreen(exam: e, title: '${e['name']} — ${cn[e['class_id']] ?? ''}')));
                              reload();
                            },
                          ),
                        ),
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class MarksScreen extends StatefulWidget {
  final Map<String, dynamic> exam;
  final String title;
  const MarksScreen({super.key, required this.exam, required this.title});
  @override
  State<MarksScreen> createState() => _MarksScreenState();
}

class _MarksScreenState extends State<MarksScreen> {
  List<Map<String, dynamic>> _students = [];
  Map<String, Map<String, dynamic>> _saved = {};
  final Map<String, TextEditingController> _ctl = {};
  final Map<String, String> _st = {};
  final Map<String, String?> _err = {};
  Map<String, dynamic>? _submission;
  bool _loading = true;

  double get _max => (widget.exam['max_mark'] as num).toDouble();
  bool get _examLocked => widget.exam['status'] == 'approved';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _ctl.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final r = Repo.instance;
    _students = await r.studentsInClass(widget.exam['class_id'] as String);
    _saved = await r.marks(widget.exam['id'] as String);
    _submission = await r.submissionFor(widget.exam['id'] as String);
    for (final s in _students) {
      final id = s['id'] as String;
      final m = _saved[id];
      final mark = m?['mark'];
      _ctl.putIfAbsent(id, () => TextEditingController()).text = mark == null ? '' : _fmt((mark as num).toDouble());
      _st[id] = (m?['mark_status'] as String?) ?? 'entered';
    }
    if (mounted) setState(() => _loading = false);
  }

  String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Future<bool> _save({bool quiet = false}) async {
    final rows = <String, MapEntry<double?, String>>{};
    var valid = true;
    for (final s in _students) {
      final id = s['id'] as String;
      if (_saved[id]?['locked'] == true) continue;
      final status = _st[id] ?? 'entered';
      if (status != 'entered') {
        rows[id] = MapEntry(null, status);
        _err[id] = null;
        continue;
      }
      final v = validateMark(_ctl[id]!.text, _max);
      _err[id] = v.ok ? null : '${tr(v.errorKey!)} (0 - ${_fmt(_max)})';
      if (!v.ok) {
        valid = false;
        continue;
      }
      rows[id] = MapEntry(v.value, v.value == null ? 'missing' : 'entered');
    }
    setState(() {});
    if (!valid) {
      toast(context, tr('invalid_mark'), error: true);
      return false;
    }
    await Repo.instance.saveMarks(widget.exam['id'] as String, rows);
    if (!quiet && mounted) toast(context, '${tr('saved_locally')} — ${tr('st_pending')}');
    _saved = await Repo.instance.marks(widget.exam['id'] as String);
    if (mounted) setState(() {});
    return true;
  }

  Future<void> _submit() async {
    if (!await _save(quiet: true)) return;
    final missing = _students.where((s) => _st[s['id']] == 'entered' && _ctl[s['id']]!.text.trim().isEmpty).length;
    if (missing > 0 && mounted) {
      final go = await confirmDialog(context, '${tr('incomplete_sheet')}: $missing — ${tr('send_to_admin')}؟');
      if (!go) return;
    }
    await Repo.instance.submit('grades', widget.exam['id'] as String, widget.title);
    _submission = await Repo.instance.submissionFor(widget.exam['id'] as String);
    if (mounted) {
      setState(() {});
      toast(context, tr('submit_queued'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final sub = _submission;
    final canSubmit = !_examLocked && (sub == null || sub['status'] == 'returned');
    final missing = _students.where((s) => _st[s['id']] == 'entered' && (_ctl[s['id']]?.text.trim().isEmpty ?? true)).length;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title), actions: const [SyncChip()]),
      bottomNavigationBar: _examLocked
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.save), label: Text(tr('save')))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: canSubmit ? _submit : null,
                      icon: const Icon(Icons.send),
                      label: Text(sub?['status'] == 'returned' ? tr('resubmit') : tr('send_to_admin')),
                    ),
                  ),
                ]),
              ),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(10), children: [
              Card(
                child: ListTile(
                  title: Text('${tr('max_mark')}: ${_fmt(_max)}'),
                  subtitle: Text(missing > 0 ? '${tr('incomplete_sheet')}: $missing ${tr('mark_missing')}' : ''),
                  trailing: sub == null ? (_examLocked ? StatusPill('approved') : null) : StatusPill(sub['_local_status'] == 'pending' ? 'pending' : sub['status'] as String),
                ),
              ),
              if (_examLocked)
                Padding(padding: const EdgeInsets.all(8), child: Text(tr('locked'), style: const TextStyle(color: Colors.green))),
              for (var i = 0; i < _students.length; i++) _row(i, _students[i]),
            ]),
    );
  }

  Widget _row(int i, Map<String, dynamic> s) {
    final id = s['id'] as String;
    final locked = _examLocked || _saved[id]?['locked'] == true;
    final status = _st[id] ?? 'entered';
    final local = _saved[id]?['_local_status'] as String?;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(children: [
          SizedBox(width: 28, child: Text('${i + 1}')),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s['full_name'] as String),
              if (local != null && local != 'synced') StatusPill(local),
            ]),
          ),
          SizedBox(
            width: 80,
            child: TextField(
              controller: _ctl[id],
              enabled: !locked && status == 'entered',
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(hintText: '—', errorText: _err[id], errorMaxLines: 2),
            ),
          ),
          const SizedBox(width: 6),
          DropdownButton<String>(
            value: status,
            onChanged: locked ? null : (v) => setState(() => _st[id] = v ?? 'entered'),
            items: [
              DropdownMenuItem(value: 'entered', child: Text(tr('mark_entered'))),
              DropdownMenuItem(value: 'missing', child: Text(tr('mark_missing'))),
              DropdownMenuItem(value: 'absent', child: Text(tr('mark_absent'))),
              DropdownMenuItem(value: 'excused', child: Text(tr('mark_excused'))),
            ],
          ),
        ]),
      ),
    );
  }
}
