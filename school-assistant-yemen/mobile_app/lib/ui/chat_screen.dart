import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/sync_engine.dart';
import 'team_screen.dart' show ago;
import 'widgets.dart';

bool _ar() => AppSettings.instance.isArabic;

/// الدردشة: the administration can chat with any teacher; a teacher chats only with the administration.
class ChatListScreen extends StatefulWidget {
  const ChatListScreen({super.key});
  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen> {
  Timer? _t;
  String _q = '';

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 15), (_) {
      SyncEngine.instance.syncNow();
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final r = Repo.instance;
    final s = Session.instance;
    final staff = (await r.staff()).where((m) => m['id'] != s.userId).where((m) {
      return s.isTeacher ? m['role'] != 'teacher' : true; // teacher → administration only
    }).toList();
    final msgs = await r.messages();
    final out = <Map<String, dynamic>>[];
    for (final m in staff) {
      final conv = msgs.where((x) => x['sender_id'] == m['id'] || x['recipient_id'] == m['id']).toList();
      conv.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
      out.add({
        ...m,
        'last': conv.isEmpty ? null : conv.first,
        'unread': conv.where((x) => x['sender_id'] == m['id'] && x['read_at'] == null).length,
        'seen': await r.lastSeen(m['id'] as String),
      });
    }
    out.sort((a, b) {
      final la = ((a['last'] as Map?)?['created_at'] ?? '') as String;
      final lb = ((b['last'] as Map?)?['created_at'] ?? '') as String;
      return lb.compareTo(la);
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_ar() ? 'الدردشة' : 'Chat'), actions: const [SyncChip()]),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: _load(),
        builder: (context, snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          var list = snap.data!;
          if (_q.isNotEmpty) list = list.where((m) => '${m['full_name']}'.contains(_q)).toList();
          return Column(children: [
            if (!Session.instance.isTeacher)
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: _ar() ? 'ابحث عن معلم' : 'Find a teacher'),
                  onChanged: (v) => setState(() => _q = v.trim()),
                ),
              ),
            Expanded(
              child: list.isEmpty
                  ? const EmptyView(icon: Icons.forum_outlined)
                  : ListView.separated(
                      itemCount: list.length,
                      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
                      itemBuilder: (_, i) {
                        final m = list[i];
                        final last = m['last'] as Map?;
                        final unread = m['unread'] as int;
                        final seen = m['seen'] as DateTime?;
                        final online = seen != null && DateTime.now().difference(seen).inMinutes < 5;
                        return ListTile(
                          leading: _Avatar(name: '${m['full_name']}', online: online),
                          title: Text('${m['full_name']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            last == null
                                ? (_ar() ? 'ابدأ المحادثة' : 'Start chatting')
                                : '${last['sender_id'] == Session.instance.userId ? (_ar() ? 'أنت: ' : 'You: ') : ''}${last['body']}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                            if (last != null) Text(ago(last['created_at'] as String?), style: const TextStyle(fontSize: 11)),
                            if (unread > 0)
                              Container(
                                margin: const EdgeInsets.only(top: 4),
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(color: const Color(0xFF0F8F7E), borderRadius: BorderRadius.circular(10)),
                                child: Text('$unread', style: const TextStyle(color: Colors.white, fontSize: 11)),
                              ),
                          ]),
                          onTap: () async {
                            await Navigator.push(context, MaterialPageRoute(builder: (_) => ChatScreen(peer: m)));
                            if (mounted) setState(() {});
                          },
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

class _Avatar extends StatelessWidget {
  final String name;
  final bool online;
  const _Avatar({required this.name, required this.online});
  @override
  Widget build(BuildContext context) => Stack(children: [
        CircleAvatar(
          radius: 24,
          backgroundColor: const Color(0xFF0F2547),
          child: Text(name.trim().isEmpty ? '?' : name.trim().substring(0, 1),
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
        ),
        Positioned(
          right: 0,
          bottom: 0,
          child: Container(
            width: 13,
            height: 13,
            decoration: BoxDecoration(
              color: online ? Colors.green : Colors.grey,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
          ),
        ),
      ]);
}

class ChatScreen extends StatefulWidget {
  final Map<String, dynamic> peer;
  const ChatScreen({super.key, required this.peer});
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _msgs = [];
  Timer? _t;
  String get _peerId => widget.peer['id'] as String;

  @override
  void initState() {
    super.initState();
    _refresh();
    _t = Timer.periodic(const Duration(seconds: 5), (_) async {
      await SyncEngine.instance.syncNow();
      _refresh();
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final read = await Repo.instance.markChatRead(_peerId);
    if (!Session.instance.demo) {
      for (final id in read) {
        Api.instance.post('/api/schools/${Session.instance.schoolId}/messages/$id/read', {}).catchError((_) => null);
      }
    }
    final msgs = await Repo.instance.chatWith(_peerId);
    if (!mounted) return;
    final grew = msgs.length != _msgs.length;
    setState(() => _msgs = msgs);
    if (grew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    _text.clear();
    await Repo.instance.sendMessage(_peerId, '', body);
    await _refresh();
    unawaited(SyncEngine.instance.syncNow());
  }

  Widget _ticks(Map<String, dynamic> m) {
    if (m['_local_status'] == 'pending') {
      return const Icon(Icons.schedule, size: 14, color: Colors.white70); // waiting for connection
    }
    if (m['read_at'] != null) return const Icon(Icons.done_all, size: 15, color: Color(0xFF7FD6FF)); // read
    return const Icon(Icons.done, size: 15, color: Colors.white70); // sent / delivered to server
  }

  String _time(String? iso) {
    final t = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
    if (t == null) return '';
    return '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final me = Session.instance.userId;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final seenFuture = Repo.instance.lastSeen(_peerId);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: FutureBuilder<DateTime?>(
          future: seenFuture,
          builder: (context, snap) {
            final seen = snap.data;
            final online = seen != null && DateTime.now().difference(seen).inMinutes < 5;
            return Row(children: [
              _Avatar(name: '${widget.peer['full_name']}', online: online),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${widget.peer['full_name']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16)),
                  Text(
                    online ? (_ar() ? 'متصل الآن' : 'online') : '${_ar() ? 'آخر ظهور' : 'last seen'} ${ago(seen?.toIso8601String())}',
                    style: const TextStyle(fontSize: 12, color: Colors.white70),
                  ),
                ]),
              ),
            ]);
          },
        ),
      ),
      body: Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: const AssetImage('assets/bg.jpg'),
            fit: BoxFit.cover,
            alignment: Alignment.centerLeft,
            colorFilter: ColorFilter.mode((dark ? Colors.black : Colors.white).withValues(alpha: dark ? 0.75 : 0.6),
                dark ? BlendMode.darken : BlendMode.lighten),
          ),
        ),
        child: Column(children: [
          Expanded(
            child: _msgs.isEmpty
                ? EmptyView(icon: Icons.chat_bubble_outline, text: _ar() ? 'لا توجد رسائل بعد. اكتب أول رسالة.' : 'No messages yet.')
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _msgs.length,
                    itemBuilder: (_, i) {
                      final m = _msgs[i];
                      final mine = m['sender_id'] == me;
                      return Align(
                        alignment: mine ? AlignmentDirectional.centerStart : AlignmentDirectional.centerEnd,
                        child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.75),
                          margin: const EdgeInsets.symmetric(vertical: 3),
                          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                          decoration: BoxDecoration(
                            color: mine ? const Color(0xFF0F8F7E) : (dark ? const Color(0xFF1E2A3B) : Colors.white),
                            borderRadius: BorderRadiusDirectional.only(
                              topStart: const Radius.circular(16),
                              topEnd: const Radius.circular(16),
                              bottomStart: Radius.circular(mine ? 4 : 16),
                              bottomEnd: Radius.circular(mine ? 16 : 4),
                            ),
                            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 3, offset: Offset(0, 1))],
                          ),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                            if ('${m['subject'] ?? ''}'.isNotEmpty)
                              Text('${m['subject']}', style: TextStyle(fontWeight: FontWeight.bold, color: mine ? Colors.white : null)),
                            Text('${m['body']}', style: TextStyle(color: mine ? Colors.white : null, fontSize: 15)),
                            const SizedBox(height: 2),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(_time(m['created_at'] as String?),
                                  style: TextStyle(fontSize: 10, color: mine ? Colors.white70 : Colors.grey)),
                              if (mine) ...[const SizedBox(width: 4), _ticks(m)],
                            ]),
                          ]),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
              child: Row(children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    minLines: 1,
                    maxLines: 5,
                    textInputAction: TextInputAction.newline,
                    decoration: InputDecoration(
                      hintText: _ar() ? 'اكتب رسالة…' : 'Type a message…',
                      filled: true,
                      fillColor: dark ? const Color(0xFF151F2E) : Colors.white,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(24), borderSide: BorderSide.none),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                FloatingActionButton.small(
                  heroTag: 'send',
                  backgroundColor: const Color(0xFF0F8F7E),
                  onPressed: _send,
                  child: const Icon(Icons.send_rounded, color: Colors.white),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
