import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// In-app updates: each new build is published as a GitHub release; the app compares
/// its build number with the newest release and offers to download and install it.
class Updater {
  static const int currentBuild = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
  static const String repo = String.fromEnvironment('UPDATE_REPO', defaultValue: 'alaali67/python');
  static const String tagPrefix = 'school-assistant-apk-';

  /// Set when a newer version has been downloaded in the background and is ready to install.
  static final ValueNotifier<ReadyUpdate?> ready = ValueNotifier<ReadyUpdate?>(null);
  static DateTime? _lastAuto;
  static bool _busy = false;

  /// Called after every successful sync: quietly checks (at most every 30 minutes) and,
  /// if a newer version exists, downloads it in the background so installing takes one tap.
  static Future<void> autoUpdate() async {
    if (_busy || ready.value != null) return;
    if (_lastAuto != null && DateTime.now().difference(_lastAuto!).inMinutes < 30) return;
    _busy = true;
    _lastAuto = DateTime.now();
    try {
      final u = await check();
      if (u == null) return;
      final f = await _download(u, (_) {});
      if (f != null) ready.value = ReadyUpdate(u, f);
    } finally {
      _busy = false;
    }
  }

  static Future<String?> install(ReadyUpdate r) async {
    final res = await OpenFilex.open(r.path, type: 'application/vnd.android.package-archive');
    return res.type == ResultType.done ? null : res.message;
  }

  static Future<String?> _download(UpdateInfo u, void Function(double) onProgress) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'update-${u.build}.apk'));
    if (await file.exists() && u.size > 0 && await file.length() == u.size) return file.path;
    final client = http.Client();
    try {
      final resp = await client.send(http.Request('GET', Uri.parse(u.url))).timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) return null;
      final total = resp.contentLength ?? u.size;
      final part = File('${file.path}.part');
      final sink = part.openWrite();
      var got = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
      if (await file.exists()) await file.delete();
      await part.rename(file.path);
      return file.path;
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }

  static Future<UpdateInfo?> check() async {
    try {
      final r = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases?per_page=20'),
              headers: {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      UpdateInfo? best;
      for (final rel in (jsonDecode(r.body) as List)) {
        final tag = (rel['tag_name'] ?? '') as String;
        if (!tag.startsWith(tagPrefix)) continue;
        final n = int.tryParse(tag.substring(tagPrefix.length)) ?? 0;
        final assets = (rel['assets'] as List?) ?? const [];
        final apk = assets.cast<Map>().where((a) => '${a['name']}'.endsWith('.apk')).toList();
        if (apk.isEmpty) continue;
        if (best == null || n > best.build) {
          best = UpdateInfo(n, apk.first['browser_download_url'] as String, (rel['name'] ?? tag) as String,
              ((apk.first['size'] ?? 0) as num).toInt());
        }
      }
      if (best != null && best.build > currentBuild) return best;
      return null;
    } catch (_) {
      return null; // no internet or GitHub unreachable: try again later
    }
  }

  /// Downloads the APK (with progress) and opens Android's installer.
  static Future<String?> downloadAndInstall(UpdateInfo u, void Function(double) onProgress) async {
    final path = await _download(u, onProgress);
    if (path == null) return 'تعذر التنزيل: تحقق من الاتصال بالإنترنت';
    return install(ReadyUpdate(u, path));
  }
}

class ReadyUpdate {
  final UpdateInfo info;
  final String path;
  ReadyUpdate(this.info, this.path);
}

class UpdateInfo {
  final int build;
  final String url;
  final String name;
  final int size;
  UpdateInfo(this.build, this.url, this.name, this.size);
}
