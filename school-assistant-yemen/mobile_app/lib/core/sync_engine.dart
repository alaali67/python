import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:sqflite/sqflite.dart';

import 'api.dart';
import 'local_db.dart';
import 'logic.dart';
import 'repo.dart';
import 'session.dart';
import 'updater.dart';

enum NetState { unknown, online, offline }

/// Bidirectional synchronization:
/// 1) verify the real server is reachable, 2) refresh authorization, 3) push queued operations
/// (idempotent op ids, version checks), 4) pull authorized incremental updates, 5) report the result.
class SyncEngine extends ChangeNotifier with WidgetsBindingObserver {
  SyncEngine._();
  static final SyncEngine instance = SyncEngine._();

  NetState net = NetState.unknown;
  bool syncing = false;
  bool lastFailed = false;
  String? lastError;
  DateTime? lastSuccess;
  int pending = 0;
  int problems = 0;
  Map<String, int> lastStats = {};
  Timer? _timer;
  Timer? _debounce;
  bool _started = false;

  /// Called when the server instructs this device to wipe data (lost device) or the session is gone.
  VoidCallback? onForcedLogout;

  LocalDb get _db => LocalDb.instance;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    // crash recovery: anything left "sending" is safely re-queued (server de-duplicates by op_id)
    await _db.db.update('pending_ops', {'status': 'pending'}, where: "status = 'sending'");
    final ls = await _db.getKv('last_sync');
    lastSuccess = ls == null ? null : DateTime.tryParse(ls);
    Repo.instance.onLocalChange = () {
      refreshCounts();
      _debounce?.cancel();
      _debounce = Timer(const Duration(seconds: 3), () => syncNow());
    };
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(minutes: 2), (_) => syncNow());
    await refreshCounts();
    unawaited(syncNow());
  }

  void stop() {
    _timer?.cancel();
    _debounce?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _started = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(syncNow());
    }
  }

  Future<void> refreshCounts() async {
    pending = await Repo.instance.pendingCount();
    problems = await Repo.instance.problemCount();
    notifyListeners();
  }

  Future<void> syncNow() async {
    final s = Session.instance;
    if (syncing || !s.isLoggedIn) return;
    unawaited(Updater.autoUpdate()); // app updates arrive with synchronization whenever online
    if (s.demo) {
      // test mode: everything stays on the phone, nothing to send
      net = NetState.online;
      lastSuccess = DateTime.now();
      lastFailed = false;
      await refreshCounts();
      return;
    }
    syncing = true;
    lastError = null;
    notifyListeners();
    try {
      final reachable = await Api.instance.serverReachable();
      net = reachable ? NetState.online : NetState.offline;
      notifyListeners();
      if (!reachable) return;
      if (s.accessToken == null) {
        final ok = await s.refresh();
        if (!ok) throw ApiException(401, 'يلزم تسجيل الدخول مجددًا');
      }
      final pushed = await _pushAll();
      for (final school in List<Map<String, dynamic>>.from(s.schools)) {
        await _pull(school['id'] as String);
      }
      lastStats = pushed;
      await s.touchOnline();
      lastSuccess = DateTime.now();
      lastFailed = false;
      await _db.setKv('last_sync', lastSuccess!.toIso8601String());
    } on ApiException catch (e) {
      lastFailed = true;
      lastError = e.toString();
      if (e.isNetwork) net = NetState.offline;
      if (e.deviceWipe) {
        await s.logoutAndWipe();
        onForcedLogout?.call();
      } else if (e.deviceRevoked || e.isAuth) {
        await s.clearTokens();
        onForcedLogout?.call();
      }
    } catch (e) {
      lastFailed = true;
      lastError = e.toString();
    } finally {
      syncing = false;
      await refreshCounts();
    }
  }

  Future<Map<String, int>> _pushAll() async {
    final stats = <String, int>{'accepted': 0, 'rejected': 0, 'conflicts': 0, 'duplicates': 0};
    while (true) {
      final now = DateTime.now().toIso8601String();
      final batch = List<Map<String, Object?>>.of(await _db.db.query('pending_ops',
          where: "status IN ('pending','failed') AND (next_attempt_at IS NULL OR next_attempt_at <= ?)",
          whereArgs: [now], orderBy: 'seq', limit: 100));
      if (batch.isEmpty) break;
      await _uploadAttachments(batch);
      final ids = batch.map((r) => r['op_id'] as String).toList();
      await _db.db.update('pending_ops', {'status': 'sending'},
          where: 'op_id IN (${List.filled(ids.length, '?').join(',')})', whereArgs: ids);
      notifyListeners();
      Map<String, dynamic> resp;
      try {
        resp = Map<String, dynamic>.from(await Api.instance.post('/api/sync/push', {
          'device_id': Session.instance.deviceId,
          'operations': batch
              .map((r) => {
                    'op_id': r['op_id'],
                    'entity': r['entity'],
                    'action': 'upsert',
                    'school_id': r['school_id'],
                    'record_id': r['record_id'],
                    'base_version': r['base_version'],
                    'data': jsonDecode(r['data'] as String),
                    'created_at': r['created_at'],
                  })
              .toList(),
        }) as Map);
      } catch (e) {
        // nothing acknowledged: put the batch back exactly as it was
        await _db.db.update('pending_ops', {'status': 'pending'},
            where: "op_id IN (${List.filled(ids.length, '?').join(',')}) AND status = 'sending'", whereArgs: ids);
        rethrow;
      }
      final byOp = {for (final r in batch) r['op_id'] as String: r};
      for (final res in (resp['results'] as List)) {
        final m = Map<String, dynamic>.from(res as Map);
        final op = byOp[m['op_id']];
        if (op == null) continue;
        await _applyResult(op, m, stats);
      }
      // anything still "sending" got no answer -> retry later
      await _db.db.update('pending_ops', {'status': 'pending'},
          where: "op_id IN (${List.filled(ids.length, '?').join(',')}) AND status = 'sending'", whereArgs: ids);
      if (batch.length < 100) break;
    }
    return stats;
  }

  /// Chat files travel separately: upload first, then the message carries only the file id.
  Future<void> _uploadAttachments(List<Map<String, Object?>> batch) async {
    for (var i = 0; i < batch.length; i++) {
      final op = batch[i];
      if (op['entity'] != 'message') continue;
      final data = Map<String, dynamic>.from(jsonDecode(op['data'] as String) as Map);
      final att = data['attachment'];
      if (att is! Map || att['file_id'] != null) continue;
      final path = att['path'] as String?;
      if (path == null || !File(path).existsSync()) continue;
      final kind = '${att['kind']}';
      final mime = kind == 'image' ? 'image/jpeg' : kind == 'audio' ? 'audio/mp4' : kind == 'video' ? 'video/mp4' : 'application/octet-stream';
      final fileId = await Api.instance.upload(op['school_id'] as String, data['recipient_id'] as String, File(path), '${att['name']}', mime);
      final newAtt = {...Map<String, dynamic>.from(att), 'file_id': fileId};
      data['attachment'] = newAtt;
      final enc = jsonEncode(data);
      await _db.db.update('pending_ops', {'data': enc}, where: 'op_id = ?', whereArgs: [op['op_id']]);
      batch[i] = {...op, 'data': enc};
    }
  }

  static const _localEntity = {
    'attendance': 'attendance',
    'mark': 'mark',
    'lesson_plan': 'lesson_plan',
    'submission': 'submission',
    'message': 'message',
    'exam': 'exam',
  };

  Future<void> _applyResult(Map<String, Object?> op, Map<String, dynamic> res, Map<String, int> stats) async {
    final status = res['status'] as String?;
    final opId = op['op_id'] as String;
    final entity = _localEntity[op['entity']] ?? op['entity'] as String;
    final recordId = op['record_id'] as String?;
    await _db.db.transaction((tx) async {
      if (status == 'accepted') {
        stats[res['duplicate'] == true ? 'duplicates' : 'accepted'] = (stats[res['duplicate'] == true ? 'duplicates' : 'accepted'] ?? 0) + 1;
        await tx.delete('pending_ops', where: 'op_id = ?', whereArgs: [opId]);
        final rec = res['record'];
        final serverVersion = res['server_version'];
        final others = await tx.query('pending_ops',
            where: "entity = ? AND record_id = ? AND status IN ('pending','failed')", whereArgs: [op['entity'], recordId]);
        if (others.isNotEmpty && serverVersion is int) {
          // newer local edits made while sending: rebase them on the new server version
          await tx.update('pending_ops', {'base_version': serverVersion},
              where: "entity = ? AND record_id = ? AND status IN ('pending','failed')", whereArgs: [op['entity'], recordId]);
        }
        if (rec is Map) {
          final m = Map<String, dynamic>.from(rec);
          if (recordId != null && m['id'] != recordId) {
            await _db.deleteRecord(entity, recordId, tx: tx); // server merged into an existing record
          }
          if (others.isEmpty) {
            await _db.putRecord(entity, m, localStatus: 'synced', tx: tx);
          } else {
            final local = await tx.query('records', where: 'entity = ? AND id = ?', whereArgs: [entity, m['id']]);
            if (local.isNotEmpty) {
              await tx.update('records', {'version': serverVersion}, where: 'entity = ? AND id = ?', whereArgs: [entity, m['id']]);
            }
          }
        }
      } else if (status == 'conflict') {
        stats['conflicts'] = (stats['conflicts'] ?? 0) + 1;
        await tx.update('pending_ops', {'status': 'conflict', 'last_error': res['error']?.toString()},
            where: 'op_id = ?', whereArgs: [opId]);
        if (recordId != null) await _db.setLocalStatus(entity, recordId, 'conflict', tx: tx);
        await tx.insert('kv', {'key': 'conflict_server_$opId', 'value': jsonEncode(res['record'])},
            conflictAlgorithm: ConflictAlgorithm.replace);
      } else if (status == 'rejected') {
        stats['rejected'] = (stats['rejected'] ?? 0) + 1;
        // the local work is preserved (never deleted silently) but will not be resent automatically
        await tx.update('pending_ops', {'status': 'rejected', 'last_error': res['error']?.toString()},
            where: 'op_id = ?', whereArgs: [opId]);
        if (recordId != null) await _db.setLocalStatus(entity, recordId, 'rejected', tx: tx);
      } else {
        final retries = ((op['retry_count'] as int?) ?? 0) + 1;
        await tx.update(
            'pending_ops',
            {
              'status': 'failed',
              'retry_count': retries,
              'last_error': res['error']?.toString(),
              'next_attempt_at': DateTime.now().add(backoffFor(retries)).toIso8601String(),
            },
            where: 'op_id = ?',
            whereArgs: [opId]);
      }
    });
  }

  static const _pullMap = {
    'students': 'student',
    'enrollments': 'enrollment',
    'exams': 'exam',
    'marks': 'mark',
    'attendance': 'attendance',
    'plans': 'lesson_plan',
    'submissions': 'submission',
    'reviews': 'review',
    'announcements': 'announcement',
    'messages': 'message',
    'notifications': 'notification',
  };
  // small lists replaced completely on every pull (authorization changes take effect immediately)
  static const _fullMap = {
    'classes': 'class',
    'subjects': 'subject',
    'assignments': 'assignment',
    'timetable': 'timetable',
    'library': 'library',
    'staff': 'staff',
    'activity': 'activity',
    'years': 'year',
    'terms': 'term',
  };

  Future<void> _pull(String sid) async {
    final cursorKey = 'cursor_$sid';
    final since = await _db.getKv(cursorKey);
    final d = Map<String, dynamic>.from(await Api.instance.get('/api/sync/pull',
        query: {'school_id': sid, if (since != null) 'since': since}) as Map);
    await _db.db.transaction((tx) async {
      List<Map<String, dynamic>> withSchool(String key) => ((d[key] as List?) ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map)..putIfAbsent('school_id', () => sid))
          .map((e) => e..['school_id'] = e['school_id'] ?? sid)
          .toList();
      for (final e in _fullMap.entries) {
        final items = withSchool(e.key);
        await _db.pruneNotIn(e.value, sid, items.map((x) => x['id'] as String).toSet(), tx: tx);
        await _db.putServerRecords(e.value, items, tx: tx);
      }
      for (final e in _pullMap.entries) {
        await _db.putServerRecords(e.value, withSchool(e.key), tx: tx);
      }
      final classIds = withSchool('classes').map((c) => c['id'] as String).toSet();
      await _db.pruneNotIn('student', sid, ((d['visible_student_ids'] as List?) ?? const []).map((e) => e.toString()).toSet(), tx: tx);
      final examIds = ((d['visible_exam_ids'] as List?) ?? const []).map((e) => e.toString()).toSet();
      await _db.pruneNotIn('exam', sid, examIds, tx: tx);
      await _db.pruneNotIn('mark', sid, examIds, idField: 'exam_id', tx: tx);
      await _db.pruneNotIn('attendance', sid, classIds, idField: 'class_id', tx: tx);
      await _db.pruneNotIn('enrollment', sid, classIds, idField: 'class_id', tx: tx);
      final school = d['school'];
      if (school is Map) {
        await tx.insert('kv', {'key': 'school_info_$sid', 'value': jsonEncode(school)},
            conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await tx.insert('kv', {'key': cursorKey, 'value': d['server_time'] as String},
          conflictAlgorithm: ConflictAlgorithm.replace);
    });
    // presence: when each colleague was last active
    for (final st in ((d['staff'] as List?) ?? const [])) {
      final m = st as Map;
      if (m['last_seen'] != null) {
        final t = DateTime.tryParse('${m['last_seen']}Z');
        if (t != null) await _db.setKv('last_seen_${m['id']}', t.toIso8601String());
      }
    }
    // keep role/permissions current (e.g. changed by the principal)
    final school = d['school'];
    if (school is Map) {
      final s = Session.instance;
      for (final x in s.schools) {
        if (x['id'] == sid) {
          x['role'] = school['my_role'];
          x['permissions'] = school['my_permissions'];
          x['is_demo'] = school['is_demo'];
        }
      }
      await _db.setKv('schools', jsonEncode(s.schools));
    }
  }

  // --------------------------------------------------------------- sync center actions
  Future<void> retryFailed() async {
    await _db.db.update('pending_ops', {'status': 'pending', 'next_attempt_at': null}, where: "status = 'failed'");
    await syncNow();
  }

  /// Teacher chooses to keep the administration's version after a conflict.
  Future<void> acceptServerVersion(String opId) async {
    final ops = await _db.db.query('pending_ops', where: 'op_id = ?', whereArgs: [opId]);
    if (ops.isEmpty) return;
    final op = ops.first;
    final entity = _localEntity[op['entity']] ?? op['entity'] as String;
    final srv = await _db.getKv('conflict_server_$opId');
    await _db.db.transaction((tx) async {
      if (srv != null && srv != 'null') {
        await _db.putRecord(entity, Map<String, dynamic>.from(jsonDecode(srv) as Map), localStatus: 'synced', tx: tx);
      }
      await tx.delete('pending_ops', where: 'op_id = ?', whereArgs: [opId]);
      await tx.delete('kv', where: 'key = ?', whereArgs: ['conflict_server_$opId']);
    });
    await refreshCounts();
  }

  /// Removes a rejected operation from the device after the teacher has reviewed it.
  Future<void> discardOperation(String opId) async {
    final ops = await _db.db.query('pending_ops', where: 'op_id = ?', whereArgs: [opId]);
    if (ops.isEmpty) return;
    final op = ops.first;
    final entity = _localEntity[op['entity']] ?? op['entity'] as String;
    final recordId = op['record_id'] as String?;
    await _db.db.transaction((tx) async {
      await tx.delete('pending_ops', where: 'op_id = ?', whereArgs: [opId]);
      if (recordId != null) await _db.deleteRecord(entity, recordId, tx: tx);
      await tx.delete('kv', where: "key LIKE 'cursor_%'"); // force a full refresh of authorized data
    });
    await refreshCounts();
    unawaited(syncNow());
  }

  String statusKey() {
    if (syncing) return 'st_sending';
    if (net == NetState.offline) return pending > 0 ? 'st_pending' : 'st_offline';
    if (problems > 0) return 'st_review';
    if (lastFailed) return 'st_failed';
    if (pending > 0) return 'st_pending';
    if (lastSuccess != null) return 'st_synced';
    return 'st_online';
  }
}
