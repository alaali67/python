import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/sync_engine.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// Announcements (read offline once downloaded) and private messages with the administration.
class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: Text(tr('messages')),
          actions: const [SyncChip()],
          bottom: TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [Tab(text: tr('announcements')), Tab(text: tr('private_messages'))],
          ),
        ),
        body: const TabBarView(children: [_Announcements(), _Messages()]),
      ),
    );
  }
}

class _Announcements extends StatelessWidget {
  const _Announcements();

  Future<void> _compose(BuildContext context, VoidCallback reload) async {
    final title = TextEditingController();
    final body = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('announcements')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: title, decoration: InputDecoration(labelText: tr('title'))),
            const SizedBox(height: 10),
            TextField(controller: body, minLines: 4, maxLines: 10, decoration: InputDecoration(labelText: tr('message_body'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('send'))),
        ],
      ),
    );
    if (ok != true || title.text.trim().isEmpty) return;
    try {
      await Api.instance.post('/api/schools/${Session.instance.schoolId}/announcements',
          {'title': title.text.trim(), 'body': body.text.trim(), 'kind': 'announcement', 'audience': []});
      await SyncEngine.instance.syncNow();
      reload();
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.isNetwork ? tr('requires_internet') : e.toString(), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSend = Session.instance.can('announcements.send') && !Session.instance.demo;
    return AsyncView<List<Map<String, dynamic>>>(
      load: Repo.instance.announcements,
      builder: (context, list, reload) => Scaffold(
        floatingActionButton: canSend
            ? FloatingActionButton.extended(
                heroTag: 'ann',
                onPressed: () => _compose(context, reload),
                icon: const Icon(Icons.campaign),
                label: Text(tr('announcements')))
            : null,
        body: list.isEmpty
          ? const EmptyView(icon: Icons.campaign)
          : ListView(padding: const EdgeInsets.all(10), children: [
              for (final a in list)
                Card(
                  child: ExpansionTile(
                    leading: Icon(a['read'] == true ? Icons.drafts : Icons.mark_email_unread,
                        color: a['read'] == true ? null : Theme.of(context).colorScheme.primary),
                    title: Text(a['title'] as String),
                    subtitle: Text(((a['created_at'] ?? '') as String).split('T').first),
                    onExpansionChanged: (open) {
                      if (open && a['read'] != true) {
                        // read receipt: best effort, silently ignored while offline
                        Api.instance
                            .post('/api/schools/${Session.instance.schoolId}/announcements/${a['id']}/read', {})
                            .catchError((_) => null);
                      }
                    },
                    children: [
                      Padding(padding: const EdgeInsets.all(16), child: SelectableText(a['body'] as String)),
                    ],
                  ),
                ),
            ]),
      ),
    );
  }
}

class _Messages extends StatelessWidget {
  const _Messages();

  Future<void> _compose(BuildContext context, VoidCallback reload) async {
    final staff = await Repo.instance.staff();
    final me = Session.instance.userId;
    final options = staff.where((s) => s['id'] != me).toList();
    if (!context.mounted) return;
    if (options.isEmpty) {
      toast(context, tr('empty'));
      return;
    }
    String to = options.first['id'] as String;
    final subject = TextEditingController();
    final body = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: Text(tr('new_message')),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: to,
                decoration: InputDecoration(labelText: tr('to')),
                items: [for (final s in options) DropdownMenuItem(value: s['id'] as String, child: Text(s['full_name'] as String))],
                onChanged: (v) => set(() => to = v ?? to),
              ),
              const SizedBox(height: 10),
              TextField(controller: subject, decoration: InputDecoration(labelText: tr('message_subject'))),
              const SizedBox(height: 10),
              TextField(controller: body, minLines: 3, maxLines: 8, decoration: InputDecoration(labelText: tr('message_body'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('send'))),
          ],
        ),
      ),
    );
    if (ok == true && subject.text.trim().isNotEmpty && body.text.trim().isNotEmpty) {
      await Repo.instance.sendMessage(to, subject.text.trim(), body.text.trim());
      reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.instance.userId;
    return AsyncView<List<dynamic>>(
      load: () async => [await Repo.instance.messages(), await Repo.instance.staff()],
      builder: (context, d, reload) {
        final list = d[0] as List<Map<String, dynamic>>;
        final names = {for (final s in (d[1] as List<Map<String, dynamic>>)) s['id']: s['full_name']};
        return Scaffold(
          floatingActionButton: FloatingActionButton(
            heroTag: 'compose',
            onPressed: () => _compose(context, reload),
            child: const Icon(Icons.edit),
          ),
          body: list.isEmpty
              ? const EmptyView(icon: Icons.mail_outline)
              : ListView(padding: const EdgeInsets.fromLTRB(10, 10, 10, 80), children: [
                  for (final m in list)
                    Card(
                      child: ListTile(
                        leading: Icon(m['sender_id'] == me ? Icons.call_made : Icons.call_received),
                        title: Text(m['subject'] as String),
                        subtitle: Text('${m['sender_id'] == me ? '${tr('to')}: ${names[m['recipient_id']] ?? ''}' : (names[m['sender_id']] ?? '')}\n${m['body']}',
                            maxLines: 4, overflow: TextOverflow.ellipsis),
                        isThreeLine: true,
                        trailing: m['_local_status'] == 'pending' ? StatusPill('pending') : null,
                      ),
                    ),
                ]),
        );
      },
    );
  }
}
