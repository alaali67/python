import 'package:flutter/material.dart';

import '../core/logic.dart';
import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

const attendanceStatuses = ['present', 'absent', 'late', 'permitted', 'excused', 'unexcused'];

Color attendanceColor(String s) => switch (s) {
      'present' => Colors.green,
      'absent' || 'unexcused' => Colors.red,
      'late' => Colors.orange,
      _ => Colors.blue,
    };

/// Fast attendance: "mark all present" then tap exceptions. Works fully offline.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});
  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  List<Map<String, dynamic>> _assignments = [];
  Map<String, String> _cn = {}, _sn = {};
  Map<String, dynamic>? _a;
  DateTime _day = DateTime.now();
  List<Map<String, dynamic>> _students = [];
  Map<String, Map<String, dynamic>> _saved = {};
  final Map<String, String> _status = {};
  bool _loading = true;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final r = Repo.instance;
    _assignments = await r.assignments();
    _cn = await r.classNames();
    _sn = await r.subjectNames();
    if (_assignments.isNotEmpty) _a = _assignments.first;
    await _loadSheet();
  }

  Future<void> _loadSheet() async {
    if (!mounted) return;
    setState(() => _loading = true);
    _status.clear();
    if (_a != null) {
      _students = await Repo.instance.studentsInClass(_a!['class_id'] as String);
      _saved = await Repo.instance.attendance(_a!['class_id'] as String, _a!['subject_id'] as String, isoDate(_day));
      for (final e in _saved.entries) {
        _status[e.key] = e.value['status'] as String;
      }
    }
    if (mounted) {
      setState(() {
        _loading = false;
        _dirty = false;
      });
    }
  }

  Future<void> _save() async {
    if (_a == null) return;
    await Repo.instance.saveAttendance(_a!['class_id'] as String, _a!['subject_id'] as String, isoDate(_day), Map.of(_status));
    if (!mounted) return;
    toast(context, '${tr('saved_locally')} — ${tr('st_pending')}');
    await _loadSheet();
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    return confirmDialog(context, tr('unsaved_changes'));
  }

  @override
  Widget build(BuildContext context) {
    final missing = _students.where((s) => !_status.containsKey(s['id'])).length;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(tr('attendance')), actions: const [SyncChip()]),
        floatingActionButton: _a == null
            ? null
            : FloatingActionButton.extended(
                onPressed: missing == 0 || _status.isNotEmpty ? _save : null,
                icon: const Icon(Icons.save),
                label: Text(tr('save')),
              ),
        body: _assignments.isEmpty && !_loading
            ? const EmptyView()
            : Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                  child: AssignmentPicker(
                    assignments: _assignments,
                    classNames: _cn,
                    subjectNames: _sn,
                    value: _a,
                    onChanged: (v) async {
                      if (!await _confirmLeave()) return;
                      _a = v;
                      await _loadSheet();
                    },
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Row(children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.event),
                      label: Text(isoDate(_day)),
                      onPressed: () async {
                        final d = await showDatePicker(
                            context: context,
                            initialDate: _day,
                            firstDate: DateTime.now().subtract(const Duration(days: 365)),
                            lastDate: DateTime.now().add(const Duration(days: 1)));
                        if (d != null && await _confirmLeave()) {
                          _day = d;
                          await _loadSheet();
                        }
                      },
                    ),
                    const Spacer(),
                    FilledButton.tonalIcon(
                      icon: const Icon(Icons.done_all),
                      label: Text(tr('mark_all_present')),
                      onPressed: () => setState(() {
                        for (final s in _students) {
                          _status.putIfAbsent(s['id'] as String, () => 'present');
                        }
                        _dirty = true;
                      }),
                    ),
                  ]),
                ),
                _summary(),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : _students.isEmpty
                          ? const EmptyView()
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 90),
                              itemCount: _students.length,
                              itemBuilder: (_, i) => _row(i, _students[i]),
                            ),
                ),
              ]),
      ),
    );
  }

  Widget _summary() {
    final c = countStatuses(_status.values);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(spacing: 6, children: [
        for (final s in attendanceStatuses)
          if ((c[s] ?? 0) > 0) Chip(label: Text('${tr(s)}: ${c[s]}'), visualDensity: VisualDensity.compact),
      ]),
    );
  }

  Widget _row(int i, Map<String, dynamic> st) {
    final id = st['id'] as String;
    final cur = _status[id];
    final local = _saved[id]?['_local_status'] as String?;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Text('${i + 1}. ', style: const TextStyle(fontWeight: FontWeight.bold)),
            Expanded(child: Text(st['full_name'] as String, style: const TextStyle(fontWeight: FontWeight.w600))),
            if (local != null && local != 'synced') StatusPill(local),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            for (final s in attendanceStatuses)
              ChoiceChip(
                label: Text(tr(s), style: const TextStyle(fontSize: 12)),
                selected: cur == s,
                selectedColor: attendanceColor(s).withValues(alpha: 0.25),
                visualDensity: VisualDensity.compact,
                onSelected: (_) => setState(() {
                  _status[id] = s;
                  _dirty = true;
                }),
              ),
          ]),
        ]),
      ),
    );
  }
}
