import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// "موادي" / "صفوفي": the teacher's assignments grouped by subject or by class.
class MyClassesScreen extends StatelessWidget {
  final bool bySubject;
  const MyClassesScreen({super.key, required this.bySubject});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr(bySubject ? 'my_subjects' : 'my_classes')), actions: const [SyncChip()]),
      body: AsyncView<List<dynamic>>(
        load: () async {
          final r = Repo.instance;
          final a = await r.assignments();
          final counts = <String, int>{};
          for (final c in a.map((x) => x['class_id'] as String).toSet()) {
            counts[c] = (await r.studentsInClass(c)).length;
          }
          return [a, await r.classNames(), await r.subjectNames(), counts];
        },
        builder: (context, d, _) {
          final a = d[0] as List<Map<String, dynamic>>;
          final cn = d[1] as Map<String, String>;
          final sn = d[2] as Map<String, String>;
          final counts = d[3] as Map<String, int>;
          if (a.isEmpty) return const EmptyView();
          final groups = <String, List<Map<String, dynamic>>>{};
          for (final x in a) {
            groups.putIfAbsent((bySubject ? x['subject_id'] : x['class_id']) as String, () => []).add(x);
          }
          return ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final g in groups.entries)
                Card(
                  child: ExpansionTile(
                    initiallyExpanded: true,
                    leading: Icon(bySubject ? Icons.menu_book : Icons.class_),
                    title: Text((bySubject ? sn[g.key] : cn[g.key]) ?? ''),
                    children: [
                      for (final x in g.value)
                        ListTile(
                          title: Text((bySubject ? cn[x['class_id']] : sn[x['subject_id']]) ?? ''),
                          trailing: Text('${tr('students_count')}: ${counts[x['class_id']] ?? 0}'),
                        ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
