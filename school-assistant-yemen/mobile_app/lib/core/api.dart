import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'settings.dart';

class ApiException implements Exception {
  final int status; // 0 = network failure
  final String message;
  ApiException(this.status, this.message);
  bool get isNetwork => status == 0;
  bool get isAuth => status == 401;
  bool get deviceWipe => message.contains('[DEVICE_WIPE]');
  bool get deviceRevoked => message.contains('[DEVICE_REVOKED]') || deviceWipe;
  @override
  String toString() => message.replaceAll('[DEVICE_WIPE]', '').replaceAll('[DEVICE_REVOKED]', '').trim();
}

typedef TokenProvider = String? Function();
typedef RefreshHandler = Future<bool> Function();

/// Small REST client. Tokens are attached automatically; one transparent refresh on 401.
class Api {
  Api._();
  static final Api instance = Api._();

  TokenProvider? accessToken;
  RefreshHandler? onRefresh;
  final http.Client _client = http.Client();

  String get base => AppSettings.instance.serverUrl;

  Uri _uri(String path, [Map<String, String>? q]) => Uri.parse(base + path).replace(queryParameters: q);

  Map<String, String> _headers({bool json = true}) {
    final h = <String, String>{'Accept': 'application/json'};
    if (json) h['Content-Type'] = 'application/json; charset=utf-8';
    final t = accessToken?.call();
    if (t != null) h['Authorization'] = 'Bearer $t';
    return h;
  }

  Future<dynamic> get(String path, {Map<String, String>? query, Duration timeout = const Duration(seconds: 40)}) =>
      _send(() => _client.get(_uri(path, query), headers: _headers()).timeout(timeout));

  Future<dynamic> post(String path, Object? body, {Duration timeout = const Duration(seconds: 60)}) =>
      _send(() => _client.post(_uri(path), headers: _headers(), body: jsonEncode(body)).timeout(timeout));

  Future<dynamic> delete(String path) =>
      _send(() => _client.delete(_uri(path), headers: _headers()).timeout(const Duration(seconds: 40)));

  Future<dynamic> _send(Future<http.Response> Function() call, {bool retried = false}) async {
    http.Response r;
    try {
      r = await call();
    } on TimeoutException {
      throw ApiException(0, 'انتهت مهلة الاتصال بالخادم');
    } on SocketException {
      throw ApiException(0, 'لا يوجد اتصال بالخادم');
    } on HandshakeException {
      throw ApiException(0, 'تعذر إنشاء اتصال آمن بالخادم');
    } on http.ClientException catch (e) {
      throw ApiException(0, 'تعذر الاتصال: ${e.message}');
    } on FormatException {
      throw ApiException(0, 'عنوان الخادم غير صالح');
    } on ArgumentError {
      throw ApiException(0, 'عنوان الخادم غير صالح');
    }
    if (r.statusCode == 401 && !retried && onRefresh != null) {
      final body = _decode(r);
      final detail = body is Map ? (body['detail']?.toString() ?? '') : '';
      if (!detail.contains('DEVICE_')) {
        final ok = await onRefresh!();
        if (ok) return _send(call, retried: true);
      }
    }
    final data = _decode(r);
    if (r.statusCode >= 200 && r.statusCode < 300) return data;
    String msg = 'خطأ من الخادم (${r.statusCode})';
    if (data is Map && data['detail'] != null) {
      msg = data['detail'] is String ? data['detail'] as String : jsonEncode(data['detail']);
    }
    throw ApiException(r.statusCode, msg);
  }

  dynamic _decode(http.Response r) {
    try {
      return jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  /// Uploads a chat attachment; returns the server file id.
  Future<String> upload(String schoolId, String recipientId, File file, String name, String mime) async {
    final uri = _uri('/api/schools/$schoolId/files', {'recipient_id': recipientId, 'name': name});
    final h = _headers(json: false)..['Content-Type'] = mime;
    final data = await _send(() async => _client.post(uri, headers: h, body: await file.readAsBytes()).timeout(const Duration(minutes: 5)));
    return (data as Map)['file_id'] as String;
  }

  /// True only if the real server answers (not just "Wi-Fi connected").
  Future<bool> serverReachable() async {
    try {
      final r = await _client.get(_uri('/api/health')).timeout(const Duration(seconds: 8));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Resumable download (HTTP Range). Returns the final file.
  Future<File> download(String path, File target, {void Function(int got, int total)? onProgress}) async {
    final partial = File('${target.path}.part');
    final have = await partial.exists() ? await partial.length() : 0;
    final req = http.Request('GET', _uri(path));
    req.headers.addAll(_headers(json: false));
    if (have > 0) req.headers['Range'] = 'bytes=$have-';
    http.StreamedResponse resp;
    try {
      resp = await _client.send(req).timeout(const Duration(seconds: 60));
    } catch (_) {
      throw ApiException(0, 'تعذر الاتصال بالخادم');
    }
    if (resp.statusCode != 200 && resp.statusCode != 206) {
      throw ApiException(resp.statusCode, 'تعذر التنزيل (${resp.statusCode})');
    }
    final append = resp.statusCode == 206;
    final total = (resp.contentLength ?? 0) + (append ? have : 0);
    final sink = partial.openWrite(mode: append ? FileMode.append : FileMode.write);
    var got = append ? have : 0;
    try {
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        got += chunk.length;
        onProgress?.call(got, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
    if (await target.exists()) await target.delete();
    return partial.rename(target.path);
  }
}
