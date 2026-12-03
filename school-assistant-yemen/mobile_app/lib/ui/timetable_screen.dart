import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/strings.dart';
import 'widgets.dart';

const _daysAr = ['السبت', 'الأحد', 'الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة'];
const _daysEn = ['Sat', 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri'];

class TimetableScreen extends StatefulWidget {
  const TimetableScreen({super.key});
  @override
  State<TimetableScreen> createState() => _TimetableScreenState();
}

class _TimetableScreenState extends State<TimetableScreen> {
  bool _mine = true;

  @override
  Widget build(BuildContext context) {
    final days = AppSettings.instance.isArabic ? _daysAr : _daysEn;
    return Scaffold(
      appBar: AppBar(title: Text(tr('timetable')), actions: const [SyncChip()]),
      body: AsyncView<List<dynamic>>(
        load: () async {
          final r = Repo.instance;
          return [await r.timetable(), await r.classNames(), await r.subjectNames(), await r.staff()];
        },
        builder: (context, d, _) {
          var rows = d[0] as List<Map<String, dynamic>>;
          final cn = d[1] as Map<String, String>;
          final sn = d[2] as Map<String, String>;
          if (_mine) rows = rows.where((r) => r['teacher_user_id'] == Session.instance.userId).toList();
          if (rows.isEmpty && !_mine) return const EmptyView(icon: Icons.table_chart);
          var maxP = 7;
          for (final r in rows) {
            final p = (r['period'] as num).toInt();
            if (p > maxP) maxP = p;
          }
          final usedDays = <int>{0, 1, 2, 3, 4, ...rows.map((r) => (r['weekday'] as num).toInt())}.toList()..sort();
          return Column(children: [
            if (Session.instance.isTeacher)
              SwitchListTile(
                title: Text(tr('my_classes')),
                subtitle: Text(_mine ? tr('timetable') : tr('total')),
                value: _mine,
                onChanged: (v) => setState(() => _mine = v),
              ),
            Expanded(
              child: rows.isEmpty
                  ? const EmptyView(icon: Icons.table_chart)
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SingleChildScrollView(
                        child: DataTable(
                          columnSpacing: 14,
                          dataRowMinHeight: 56,
                          dataRowMaxHeight: 72,
                          columns: [
                            const DataColumn(label: Text('')),
                            for (var p = 1; p <= maxP; p++) DataColumn(label: Text('$p')),
                          ],
                          rows: [
                            for (final day in usedDays)
                              DataRow(cells: [
                                DataCell(Text(days[day.clamp(0, 6)], style: const TextStyle(fontWeight: FontWeight.bold))),
                                for (var p = 1; p <= maxP; p++)
                                  DataCell(_cell(rows.where((r) => r['weekday'] == day && r['period'] == p).toList(), cn, sn)),
                              ]),
                          ],
                        ),
                      ),
                    ),
            ),
          ]);
        },
      ),
    );
  }

  Widget _cell(List<Map<String, dynamic>> items, Map<String, String> cn, Map<String, String> sn) {
    if (items.isEmpty) return const Text('—');
    final r = items.first;
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(sn[r['subject_id']] ?? '', style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
      Text(cn[r['class_id']] ?? '', style: const TextStyle(fontSize: 11)),
    ]);
  }
}
