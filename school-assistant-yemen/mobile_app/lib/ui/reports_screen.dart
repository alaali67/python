import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// Read-only report viewer for administrators on the phone. Printing / A4 PDF is done from the desktop dashboard.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  static const _reports = {
    'students': 'كشف أسماء الطلاب / Students',
    'teachers': 'كشف المعلمين والأنصبة / Teachers',
    'submissions': 'متابعة الإرساليات / Submissions',
  };
  String _r = 'students';
  Future<dynamic>? _f;

  void _load() => setState(() => _f = Session.instance.demo ? _demo() : Api.instance.get('/api/schools/${Session.instance.schoolId}/reports/$_r'));

  Future<Map<String, dynamic>> _demo() async {
    final r = Repo.instance;
    if (_r == 'students') {
      final cn = await r.classNames();
      final sc = await r.studentClass();
      return {
        'columns': [
          {'key': 'student_no', 'label': 'الرقم المدرسي'},
          {'key': 'full_name', 'label': 'اسم الطالب'},
          {'key': 'class', 'label': 'الصف'},
        ],
        'rows': [for (final s in await r.allStudents()) {...s, 'class': cn[sc[s['id']]] ?? ''}],
      };
    }
    if (_r == 'submissions') {
      return {
        'columns': [
          {'key': 'teacher_name', 'label': 'المعلم'},
          {'key': 'title', 'label': 'العنوان'},
          {'key': 'status', 'label': 'الحالة'},
        ],
        'rows': await r.submissions(),
      };
    }
    return {
      'columns': [
        {'key': 'full_name', 'label': 'الاسم'},
        {'key': 'role', 'label': 'الدور'},
      ],
      'rows': await r.staff(),
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('reports'))),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: DropdownButtonFormField<String>(
            value: _r,
            isExpanded: true,
            items: [for (final e in _reports.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) {
              _r = v ?? 'students';
              _load();
            },
          ),
        ),
        Expanded(
          child: FutureBuilder<dynamic>(
            future: _f,
            builder: (context, snap) {
              if (snap.hasError) return EmptyView(text: '${tr('requires_internet')}\n${snap.error}', icon: Icons.cloud_off);
              if (!snap.hasData) return const Center(child: CircularProgressIndicator());
              final d = Map<String, dynamic>.from(snap.data as Map);
              final cols = (d['columns'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
              final rows = (d['rows'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
              if (rows.isEmpty) return const EmptyView();
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SingleChildScrollView(
                  child: DataTable(
                    columns: [const DataColumn(label: Text('#')), for (final c in cols) DataColumn(label: Text(c['label'] as String))],
                    rows: [
                      for (var i = 0; i < rows.length; i++)
                        DataRow(cells: [
                          DataCell(Text('${i + 1}')),
                          for (final c in cols) DataCell(Text('${rows[i][c['key']] ?? ''}')),
                        ]),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ]),
    );
  }
}
