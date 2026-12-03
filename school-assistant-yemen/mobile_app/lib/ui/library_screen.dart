import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/strings.dart';
import 'widgets.dart';

/// Curriculum library: catalog is synced; files are downloaded only on demand and then work offline.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final Map<String, double> _progress = {};
  int? _grade;

  Future<List<dynamic>> _load() async =>
      [await Repo.instance.library(), await Repo.instance.downloadedFiles(), await Repo.instance.filesSize()];

  Future<void> _download(Map<String, dynamic> item, Map<String, dynamic> f, VoidCallback reload) async {
    final id = f['id'] as String;
    setState(() => _progress[id] = 0);
    try {
      final dir = Directory(p.join((await getApplicationDocumentsDirectory()).path, 'library'));
      if (!await dir.exists()) await dir.create(recursive: true);
      final ext = p.extension((f['filename'] ?? '.pdf') as String);
      final target = File(p.join(dir.path, '$id${ext.isEmpty ? '.pdf' : ext}'));
      final file = await Api.instance.download('/api/schools/${Session.instance.schoolId}/library/files/$id', target,
          onProgress: (got, total) {
        if (mounted && total > 0) setState(() => _progress[id] = got / total);
      });
      await Repo.instance.registerFile(id, item['id'] as String, file.path, await file.length(), f['sha256'] as String?);
      if (mounted) toast(context, tr('downloaded'));
    } on ApiException catch (e) {
      if (mounted) toast(context, e.isNetwork ? tr('requires_internet') : e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _progress.remove(id));
      reload();
    }
  }

  Future<void> _delete(String fileId, String path, VoidCallback reload) async {
    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {}
    await Repo.instance.forgetFile(fileId);
    reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('curriculum')), actions: const [SyncChip()]),
      body: AsyncView<List<dynamic>>(
        load: _load,
        builder: (context, d, reload) {
          var items = d[0] as List<Map<String, dynamic>>;
          final local = d[1] as Map<String, String>;
          final used = d[2] as int;
          final grades = items.map((e) => e['grade_level']).whereType<int>().toSet().toList()..sort();
          if (_grade != null) items = items.where((e) => e['grade_level'] == _grade).toList();
          return Column(children: [
            ListTile(
              leading: const Icon(Icons.sd_storage),
              title: Text('${tr('storage_used')}: ${(used / 1048576).toStringAsFixed(1)} MB'),
              trailing: DropdownButton<int?>(
                value: _grade,
                hint: Text(tr('class')),
                items: [
                  DropdownMenuItem<int?>(value: null, child: Text(tr('total'))),
                  for (final g in grades) DropdownMenuItem<int?>(value: g, child: Text('$g')),
                ],
                onChanged: (v) => setState(() => _grade = v),
              ),
            ),
            if (used > 500 * 1048576)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text('⚠ ${tr('storage_used')} > 500 MB', style: const TextStyle(color: Colors.orange)),
              ),
            Expanded(
              child: items.isEmpty
                  ? const EmptyView(icon: Icons.local_library)
                  : ListView(padding: const EdgeInsets.all(10), children: [
                      for (final it in items)
                        Card(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            ListTile(
                              leading: const Icon(Icons.menu_book),
                              title: Text(it['title'] as String),
                              subtitle: Text([
                                if (it['grade_level'] != null) '${tr('class')} ${it['grade_level']}',
                                if (it['subject_name'] != null) it['subject_name'],
                                if (it['term'] != null) it['term'],
                                if (it['edition'] != null) it['edition'],
                                if (it['source'] != null) it['source'],
                              ].join(' • ')),
                              trailing: Text(tr(it['verification_status'] == 'verified' ? 'verified' : 'unverified'),
                                  style: TextStyle(
                                      fontSize: 11, color: it['verification_status'] == 'verified' ? Colors.green : Colors.orange)),
                            ),
                            for (final f in ((it['files'] as List?) ?? const []).cast<Map>())
                              _fileRow(it, Map<String, dynamic>.from(f), local, reload),
                          ]),
                        ),
                    ]),
            ),
          ]);
        },
      ),
    );
  }

  Widget _fileRow(Map<String, dynamic> item, Map<String, dynamic> f, Map<String, String> local, VoidCallback reload) {
    final id = f['id'] as String;
    final path = local[id];
    final prog = _progress[id];
    final size = ((f['size'] ?? 0) as num) / 1048576;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(children: [
        Expanded(child: Text('${f['filename']} (${size.toStringAsFixed(1)} MB)', style: const TextStyle(fontSize: 12))),
        if (prog != null)
          SizedBox(width: 120, child: LinearProgressIndicator(value: prog > 0 ? prog : null))
        else if (path != null) ...[
          FilledButton.tonalIcon(
            onPressed: () async {
              final r = await OpenFilex.open(path);
              if (r.type != ResultType.done && mounted) toast(context, r.message, error: true);
            },
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(tr('open')),
          ),
          IconButton(onPressed: () => _delete(id, path, reload), icon: const Icon(Icons.delete_outline), tooltip: tr('delete_file')),
        ] else
          OutlinedButton.icon(
            onPressed: () => _download(item, f, reload),
            icon: const Icon(Icons.download, size: 18),
            label: Text(tr('download')),
          ),
      ]),
    );
  }
}
