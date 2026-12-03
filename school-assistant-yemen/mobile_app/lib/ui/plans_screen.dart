import 'package:flutter/material.dart';

import '../core/logic.dart';
import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

const planTypes = ['lesson', 'daily', 'weekly', 'monthly', 'semester', 'annual'];
const planFields = ['objectives', 'methods', 'materials', 'introduction', 'explanation', 'activities', 'assessment', 'homework', 'notes'];

/// Teacher workspace: annual / semester / monthly / weekly / daily plans and lesson preparation.
class PlansScreen extends StatelessWidget {
  final String initialType;
  const PlansScreen({super.key, this.initialType = 'lesson'});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: planTypes.length,
      initialIndex: planTypes.indexOf(initialType).clamp(0, planTypes.length - 1),
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr(initialType == 'lesson' ? 'lessons' : 'plans')),
          actions: const [SyncChip()],
          bottom: TabBar(
            isScrollable: true,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [for (final t in planTypes) Tab(text: tr('plan_$t'))],
          ),
        ),
        body: TabBarView(children: [for (final t in planTypes) _PlanList(type: t)]),
      ),
    );
  }
}

class _PlanList extends StatelessWidget {
  final String type;
  const _PlanList({required this.type});

  @override
  Widget build(BuildContext context) {
    return AsyncView<List<dynamic>>(
      load: () async => [await Repo.instance.plans(type), await Repo.instance.subjectNames(), await Repo.instance.submissions()],
      builder: (context, d, reload) {
        final plans = d[0] as List<Map<String, dynamic>>;
        final sn = d[1] as Map<String, String>;
        final subs = d[2] as List<Map<String, dynamic>>;
        return Scaffold(
          floatingActionButton: FloatingActionButton.extended(
            heroTag: 'new_$type',
            icon: const Icon(Icons.add),
            label: Text(tr('new_plan')),
            onPressed: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => PlanEditor(plan: {'plan_type': type})));
              reload();
            },
          ),
          body: plans.isEmpty
              ? const EmptyView(icon: Icons.edit_note)
              : ListView(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 90),
                  children: [
                    for (final p in plans)
                      Card(
                        child: ListTile(
                          title: Text(p['title'] as String),
                          subtitle: Text('${sn[p['subject_id']] ?? ''} ${p['plan_date'] ?? ''}'),
                          trailing: StatusPill(_status(p, subs)),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => PlanEditor(plan: p)));
                            reload();
                          },
                        ),
                      ),
                  ],
                ),
        );
      },
    );
  }
}

String _status(Map<String, dynamic> p, List<Map<String, dynamic>> subs) {
  if (p['_local_status'] != null && p['_local_status'] != 'synced') return p['_local_status'] as String;
  for (final s in subs) {
    if (s['ref_id'] == p['id']) return s['_local_status'] == 'pending' ? 'pending' : s['status'] as String;
  }
  return (p['status'] as String?) ?? 'draft';
}

class PlanEditor extends StatefulWidget {
  final Map<String, dynamic> plan;
  const PlanEditor({super.key, required this.plan});
  @override
  State<PlanEditor> createState() => _PlanEditorState();
}

class _PlanEditorState extends State<PlanEditor> {
  final _title = TextEditingController();
  final Map<String, TextEditingController> _f = {for (final k in planFields) k: TextEditingController()};
  String? _subjectId, _classId, _id;
  DateTime? _date;
  List<Map<String, dynamic>> _asg = [];
  Map<String, String> _cn = {}, _sn = {};
  Map<String, dynamic>? _sub;
  bool _ready = false;

  bool get _locked => widget.plan['status'] == 'approved';

  @override
  void initState() {
    super.initState();
    final p = widget.plan;
    _id = p['id'] as String?;
    _title.text = (p['title'] ?? '') as String;
    _subjectId = p['subject_id'] as String?;
    _classId = p['class_id'] as String?;
    _date = p['plan_date'] == null ? DateTime.now() : DateTime.tryParse(p['plan_date'] as String);
    final content = (p['content'] as Map?) ?? {};
    for (final k in planFields) {
      _f[k]!.text = (content[k] ?? '').toString();
    }
    _init();
  }

  Future<void> _init() async {
    final r = Repo.instance;
    _asg = await r.assignments();
    _cn = await r.classNames();
    _sn = await r.subjectNames();
    if (_id != null) _sub = await r.submissionFor(_id!);
    if (_subjectId == null && _asg.isNotEmpty) {
      _subjectId = _asg.first['subject_id'] as String;
      _classId = _asg.first['class_id'] as String;
    }
    if (mounted) setState(() => _ready = true);
  }

  @override
  void dispose() {
    _title.dispose();
    for (final c in _f.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _collect({bool copy = false}) => {
        if (!copy && _id != null) 'id': _id,
        'plan_type': widget.plan['plan_type'],
        'title': copy ? '${_title.text.trim()} (${tr('duplicate')})' : _title.text.trim(),
        'subject_id': _subjectId,
        'class_id': _classId,
        'plan_date': _date == null ? null : isoDate(_date!),
        'content': {for (final k in planFields) if (_f[k]!.text.trim().isNotEmpty) k: _f[k]!.text.trim()},
      };

  Future<String?> _save() async {
    if (_title.text.trim().isEmpty) {
      toast(context, tr('title'), error: true);
      return null;
    }
    _id = await Repo.instance.savePlan(_collect());
    if (mounted) toast(context, tr('saved_locally'));
    return _id;
  }

  Future<void> _submit() async {
    final id = await _save();
    if (id == null) return;
    await Repo.instance.submit('lesson_plan', id, _title.text.trim());
    _sub = await Repo.instance.submissionFor(id);
    if (mounted) {
      setState(() {});
      toast(context, tr('submit_queued'));
    }
  }

  Future<void> _duplicate() async {
    await Repo.instance.savePlan(_collect(copy: true));
    if (mounted) {
      toast(context, tr('duplicate'));
      Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.plan['plan_type'] as String;
    final subjectIds = {for (final a in _asg) a['subject_id'] as String};
    final classIds = {for (final a in _asg) a['class_id'] as String};
    final canSubmit = !_locked && (_sub == null || _sub!['status'] == 'returned');
    return Scaffold(
      appBar: AppBar(title: Text(tr('plan_$type')), actions: [
        if (_id != null) IconButton(onPressed: _duplicate, icon: const Icon(Icons.copy), tooltip: tr('duplicate')),
      ]),
      bottomNavigationBar: _locked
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
                      label: Text(_sub?['status'] == 'returned' ? tr('resubmit') : tr('send_to_admin')),
                    ),
                  ),
                ]),
              ),
            ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(12), children: [
              if (_locked) Card(child: ListTile(leading: const Icon(Icons.lock, color: Colors.green), title: Text(tr('plan_locked')))),
              if (_sub != null)
                Card(child: ListTile(title: Text(tr('my_submissions')), trailing: StatusPill(_sub!['_local_status'] == 'pending' ? 'pending' : _sub!['status'] as String))),
              if ((widget.plan['admin_feedback'] ?? '').toString().isNotEmpty)
                Card(
                  color: Colors.amber.withValues(alpha: 0.15),
                  child: ListTile(title: Text(tr('admin_feedback')), subtitle: Text(widget.plan['admin_feedback'].toString())),
                ),
              TextField(controller: _title, readOnly: _locked, decoration: InputDecoration(labelText: tr('title'))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: subjectIds.contains(_subjectId) ? _subjectId : null,
                    decoration: InputDecoration(labelText: tr('subject')),
                    items: [for (final s in subjectIds) DropdownMenuItem(value: s, child: Text(_sn[s] ?? ''))],
                    onChanged: _locked ? null : (v) => setState(() => _subjectId = v),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    isExpanded: true,
                    value: classIds.contains(_classId) ? _classId : null,
                    decoration: InputDecoration(labelText: tr('class')),
                    items: [for (final c in classIds) DropdownMenuItem(value: c, child: Text(_cn[c] ?? ''))],
                    onChanged: _locked ? null : (v) => setState(() => _classId = v),
                  ),
                ),
              ]),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text('${tr('date')}: ${_date == null ? '—' : isoDate(_date!)}'),
                onPressed: _locked
                    ? null
                    : () async {
                        final d = await showDatePicker(
                            context: context,
                            initialDate: _date ?? DateTime.now(),
                            firstDate: DateTime(DateTime.now().year - 2),
                            lastDate: DateTime(DateTime.now().year + 2));
                        if (d != null) setState(() => _date = d);
                      },
              ),
              const SizedBox(height: 10),
              for (final k in planFields)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: _f[k],
                    readOnly: _locked,
                    minLines: 2,
                    maxLines: 8,
                    decoration: InputDecoration(labelText: tr(k), alignLabelWithHint: true),
                  ),
                ),
            ]),
    );
  }
}
