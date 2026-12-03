import 'package:flutter/material.dart';

import '../core/repo.dart';
import '../core/strings.dart';
import 'widgets.dart';

class NotificationsScreen extends StatelessWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('notifications')), actions: const [SyncChip()]),
      body: AsyncView<List<Map<String, dynamic>>>(
        load: Repo.instance.notifications,
        builder: (context, list, _) => list.isEmpty
            ? const EmptyView(icon: Icons.notifications_none)
            : ListView.separated(
                itemCount: list.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) {
                  final n = list[i];
                  final icon = switch (n['kind']) {
                    'review' => Icons.task_alt,
                    'submission' => Icons.outbox,
                    'message' => Icons.mail,
                    'announcement' => Icons.campaign,
                    _ => Icons.notifications,
                  };
                  return ListTile(
                    leading: Icon(icon, color: n['read_at'] == null ? Theme.of(context).colorScheme.primary : null),
                    title: Text(n['title'] as String),
                    subtitle: Text('${n['body'] ?? ''}\n${((n['created_at'] ?? '') as String).replaceFirst('T', ' ').split('.').first}'),
                    isThreeLine: true,
                  );
                },
              ),
      ),
    );
  }
}
