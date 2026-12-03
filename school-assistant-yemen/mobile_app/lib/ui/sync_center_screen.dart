import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/session.dart';
import '../core/strings.dart';
import '../core/sync_engine.dart';
import 'widgets.dart';

const _entityKey = {
  'attendance': 'attendance',
  'mark': 'grades',
  'exam': 'new_exam',
  'lesson_plan': 'lessons',
  'submission': 'my_submissions',
  'message': 'private_messages',
};

/// مركز المزامنة: pending / failed / conflicting operations, last success, manual sync.
class SyncCenterScreen extends StatelessWidget {
  const SyncCenterScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('sync_center'))),
      body: ListenableBuilder(
        listenable: SyncEngine.instance,
        builder: (context, _) {
          final e = SyncEngine.instance;
          return FutureBuilder<List<Map<String, dynamic>>>(
            future: Repo.instance.operations(),
            builder: (context, snap) {
              final ops = snap.data ?? const <Map<String, dynamic>>[];
              final queued = ops.where((o) => ['pending', 'sending', 'failed'].contains(o['status'])).toList();
              final problems = ops.where((o) => ['conflict', 'rejected'].contains(o['status'])).toList();
              return ListView(padding: const EdgeInsets.all(12), children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Icon(e.net == NetState.offline ? Icons.cloud_off : Icons.cloud_done,
                            color: e.net == NetState.offline ? Colors.grey : Colors.green),
                        const SizedBox(width: 8),
                        Text(tr(e.net == NetState.offline ? 'st_offline' : 'st_online'),
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        const Spacer(),
                        StatusPill(e.syncing ? 'pending' : (e.lastFailed ? 'rejected' : 'synced')),
                      ]),
                      const SizedBox(height: 8),
                      Text('${tr('last_sync')}: ${e.lastSuccess == null ? tr('never') : _fmt(e.lastSuccess!)}'),
                      if (Session.instance.offlineUntil != null)
                        Text('${tr('offline_until')}: ${_fmt(Session.instance.offlineUntil!)}'),
                      if (e.lastError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text('${tr('st_failed')}: ${e.lastError}', style: const TextStyle(color: Colors.red)),
                        ),
                      if (e.lastStats.isNotEmpty)
                        Text('✓ ${e.lastStats['accepted'] ?? 0}   ⟳ ${e.lastStats['duplicates'] ?? 0}   ⚠ ${e.lastStats['conflicts'] ?? 0}   ✕ ${e.lastStats['rejected'] ?? 0}'),
                      const SizedBox(height: 12),
                      Row(children: [
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: e.syncing ? null : () => e.syncNow(),
                            icon: e.syncing
                                ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                : const Icon(Icons.sync),
                            label: Text(e.syncing ? tr('st_sending') : tr('sync_now')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(onPressed: e.syncing ? null : () => e.retryFailed(), child: Text(tr('retry_failed'))),
                      ]),
                    ]),
                  ),
                ),
                Padding(padding: const EdgeInsets.all(8), child: Text(tr('sync_note'), style: Theme.of(context).textTheme.bodySmall)),
                _header(context, '${tr('pending_ops')} (${queued.length})'),
                if (queued.isEmpty) Padding(padding: const EdgeInsets.all(8), child: Text(tr('st_synced'))),
                for (final o in queued)
                  Card(
                    child: ListTile(
                      leading: Icon(o['status'] == 'failed' ? Icons.error_outline : Icons.schedule,
                          color: o['status'] == 'failed' ? Colors.orange : null),
                      title: Text(tr(_entityKey[o['entity']] ?? o['entity'] as String)),
                      subtitle: Text('${_fmt(DateTime.tryParse(o['created_at'] as String) ?? DateTime.now())}'
                          '${o['last_error'] != null ? '\n${o['last_error']}' : ''}'
                          '${(o['retry_count'] as int? ?? 0) > 0 ? '  (${o['retry_count']})' : ''}'),
                      trailing: StatusPill(o['status'] == 'sending' ? 'pending' : (o['status'] == 'failed' ? 'rejected' : 'pending')),
                    ),
                  ),
                _header(context, '${tr('failed_ops')} (${problems.length})'),
                for (final o in problems)
                  Card(
                    color: Colors.red.withValues(alpha: 0.06),
                    child: Column(children: [
                      ListTile(
                        leading: Icon(o['status'] == 'conflict' ? Icons.call_split : Icons.block, color: Colors.red),
                        title: Text(tr(_entityKey[o['entity']] ?? o['entity'] as String)),
                        subtitle: Text('${tr(o['status'] == 'conflict' ? 'st_review' : 'st_rejected')}\n${o['last_error'] ?? ''}'),
                        isThreeLine: true,
                      ),
                      OverflowBar(children: [
                        if (o['status'] == 'conflict')
                          TextButton(
                            onPressed: () => e.acceptServerVersion(o['op_id'] as String),
                            child: Text(tr('keep_server')),
                          ),
                        TextButton(
                          onPressed: () async {
                            if (await confirmDialog(context, tr('discard_confirm'))) {
                              await e.discardOperation(o['op_id'] as String);
                            }
                          },
                          child: Text(tr('discard_local')),
                        ),
                      ]),
                    ]),
                  ),
              ]);
            },
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, String t) =>
      Padding(padding: const EdgeInsets.fromLTRB(8, 16, 8, 6), child: Text(t, style: Theme.of(context).textTheme.titleMedium));

  static String _fmt(DateTime d) {
    final l = d.toLocal();
    String two(int x) => x.toString().padLeft(2, '0');
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }
}
