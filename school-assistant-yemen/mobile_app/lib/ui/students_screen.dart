import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// "طلابي": students of the teacher's assigned classes only (downloaded, available offline).
class StudentsScreen extends StatefulWidget {
  const StudentsScreen({super.key});
  @override
  State<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends State<StudentsScreen> {
  String _q = '';
  String? _classId;

  Future<Map<String, dynamic>> _load() async {
    final r = Repo.instance;
    return {'students': await r.allStudents(), 'classOf': await r.studentClass(), 'classes': await r.classNames()};
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('my_students')), actions: const [SyncChip()]),
      body: AsyncView<Map<String, dynamic>>(
        load: _load,
        builder: (context, d, _) {
          final classes = d['classes'] as Map<String, String>;
          final classOf = d['classOf'] as Map<String, String>;
          var list = (d['students'] as List<Map<String, dynamic>>);
          if (_classId != null) list = list.where((s) => classOf[s['id']] == _classId).toList();
          if (_q.isNotEmpty) {
            list = list
                .where((s) => (s['full_name'] as String).contains(_q) || (s['student_no'] ?? '').toString().contains(_q))
                .toList();
          }
          return Column(children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr('search')),
                    onChanged: (v) => setState(() => _q = v.trim()),
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<String?>(
                  value: _classId,
                  hint: Text(tr('class')),
                  items: [
                    DropdownMenuItem<String?>(value: null, child: Text(tr('total'))),
                    for (final e in classes.entries) DropdownMenuItem<String?>(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _classId = v),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(alignment: AlignmentDirectional.centerStart, child: Text('${tr('total')}: ${list.length}')),
            ),
            Expanded(
              child: list.isEmpty
                  ? const EmptyView()
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final s = list[i];
                        return ListTile(
                          leading: CircleAvatar(child: Text('${i + 1}')),
                          title: Text(s['full_name'] as String),
                          subtitle: Text('${s['student_no'] ?? ''} — ${classes[classOf[s['id']]] ?? ''}'),
                          trailing: Text((s['gender'] ?? '') as String),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}
