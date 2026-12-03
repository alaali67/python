import 'dart:convert';
import 'dart:io';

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

  /// Downloads the APK and opens Android's installer.
  static Future<String?> downloadAndInstall(UpdateInfo u, void Function(double) onProgress) async {
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, 'update-${u.build}.apk'));
    final client = http.Client();
    try {
      final resp = await client.send(http.Request('GET', Uri.parse(u.url))).timeout(const Duration(seconds: 60));
      if (resp.statusCode != 200) return 'تعذر التنزيل (${resp.statusCode})';
      final total = resp.contentLength ?? u.size;
      final sink = file.openWrite();
      var got = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        if (total > 0) onProgress(got / total);
      }
      await sink.close();
    } catch (e) {
      return 'تعذر التنزيل: تحقق من الاتصال بالإنترنت';
    } finally {
      client.close();
    }
    final r = await OpenFilex.open(file.path, type: 'application/vnd.android.package-archive');
    return r.type == ResultType.done ? null : r.message;
  }
}

class UpdateInfo {
  final int build;
  final String url;
  final String name;
  final int size;
  UpdateInfo(this.build, this.url, this.name, this.size);
}
