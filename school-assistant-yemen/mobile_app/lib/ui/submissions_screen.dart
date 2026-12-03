import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// "إرسالياتي": every submission with its workflow state and the administration's comments.
/// Sync status (received by server) and approval status are shown separately.
class SubmissionsScreen extends StatelessWidget {
  const SubmissionsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('my_submissions')), actions: const [SyncChip()]),
      body: AsyncView<List<Map<String, dynamic>>>(
        load: Repo.instance.submissions,
        builder: (context, list, _) => list.isEmpty
            ? const EmptyView(icon: Icons.outbox)
            : ListView(padding: const EdgeInsets.all(10), children: [
                for (final s in list)
                  Card(
                    child: ExpansionTile(
                      leading: Icon(s['kind'] == 'grades' ? Icons.grading : Icons.edit_note),
                      title: Text(s['title'] as String),
                      subtitle: Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(spacing: 6, runSpacing: 4, children: [
                          // 1) delivery to the server
                          StatusPill(s['_local_status'] == 'pending' ? 'pending' : (s['_local_status'] == 'synced' ? 'synced' : s['_local_status'] as String)),
                          // 2) administrative decision
                          if (s['_local_status'] == 'synced') StatusPill(s['status'] as String),
                        ]),
                      ),
                      children: [_Reviews(submissionId: s['id'] as String, note: s['note'] as String?)],
                    ),
                  ),
              ]),
      ),
    );
  }
}

class _Reviews extends StatelessWidget {
  final String submissionId;
  final String? note;
  const _Reviews({required this.submissionId, this.note});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: Repo.instance.reviews(submissionId),
      builder: (context, snap) {
        final rows = snap.data ?? const [];
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if ((note ?? '').isNotEmpty) Text('${tr('notes')}: $note'),
            for (final r in rows)
              ListTile(
                dense: true,
                leading: Icon(r['action'] == 'approve' ? Icons.check_circle : (r['action'] == 'return' ? Icons.undo : Icons.info_outline),
                    color: r['action'] == 'approve' ? Colors.green : (r['action'] == 'return' ? Colors.red : null)),
                title: Text((r['comment'] ?? '') as String),
                subtitle: Text(((r['created_at'] ?? '') as String).replaceFirst('T', ' ').split('.').first),
              ),
          ]),
        );
      },
    );
  }
}
