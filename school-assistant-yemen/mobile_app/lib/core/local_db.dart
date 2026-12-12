import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Persistent on-device storage (SQLite in the app's private storage).
/// Data survives app restarts, phone restarts, airplane mode and crashes: every
/// save is committed to disk before the UI reports "محفوظ على الجهاز".
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Database? _db;

  Database get db => _db!;

  Future<void> open() async {
    if (_db != null) return;
    final dir = await getDatabasesPath();
    _db = await openDatabase(
      p.join(dir, 'school_assistant.db'),
      version: 1,
      onConfigure: (d) async {
        // WAL keeps writes durable and readers fast; ignore if unsupported.
        try {
          await d.rawQuery('PRAGMA journal_mode=WAL');
        } catch (_) {}
      },
      onCreate: (d, v) async {
        await d.execute('''
          CREATE TABLE records(
            entity TEXT NOT NULL, id TEXT NOT NULL, school_id TEXT, class_id TEXT, ref_id TEXT, day TEXT,
            data TEXT NOT NULL, version INTEGER, local_status TEXT NOT NULL DEFAULT 'synced', updated_at TEXT,
            PRIMARY KEY(entity, id))''');
        await d.execute('CREATE INDEX ix_rec_lookup ON records(entity, school_id, class_id, ref_id, day)');
        await d.execute('''
          CREATE TABLE pending_ops(
            op_id TEXT PRIMARY KEY, entity TEXT NOT NULL, record_id TEXT, school_id TEXT NOT NULL,
            user_id TEXT NOT NULL, device_id TEXT NOT NULL, created_at TEXT NOT NULL, base_version INTEGER,
            data TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', retry_count INTEGER NOT NULL DEFAULT 0,
            last_error TEXT, next_attempt_at TEXT, seq INTEGER)''');
        await d.execute('CREATE INDEX ix_ops_status ON pending_ops(status, seq)');
        await d.execute('CREATE TABLE kv(key TEXT PRIMARY KEY, value TEXT)');
        await d.execute('''
          CREATE TABLE files(file_id TEXT PRIMARY KEY, item_id TEXT, path TEXT, size INTEGER, sha256 TEXT,
            downloaded_at TEXT)''');
      },
    );
  }

  // ----------------------------------------------------------- key/value
  Future<String?> getKv(String key) async {
    final r = await db.query('kv', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setKv(String key, String? value) async {
    if (value == null) {
      await db.delete('kv', where: 'key = ?', whereArgs: [key]);
    } else {
      await db.insert('kv', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  // ----------------------------------------------------------- records
  static Map<String, Object?> _row(String entity, Map<String, dynamic> m, String localStatus) {
    String? refId;
    String? day;
    switch (entity) {
      case 'attendance':
        refId = m['subject_id'] as String?;
        day = m['day'] as String?;
        break;
      case 'mark':
        refId = m['exam_id'] as String?;
        break;
      case 'exam':
        refId = m['subject_id'] as String?;
        day = m['exam_date'] as String?;
        break;
      case 'enrollment':
        refId = m['student_id'] as String?;
        break;
      case 'lesson_plan':
        refId = m['plan_type'] as String?;
        day = m['plan_date'] as String?;
        break;
      case 'submission':
        refId = m['ref_id'] as String?;
        break;
      case 'assignment':
        refId = m['subject_id'] as String?;
        break;
      case 'review':
        refId = m['submission_id'] as String?;
        break;
      default:
        refId = null;
    }
    return {
      'entity': entity,
      'id': m['id'] as String,
      'school_id': m['school_id'] as String?,
      'class_id': m['class_id'] as String?,
      'ref_id': refId,
      'day': day,
      'data': jsonEncode(m),
      'version': m['version'] is int ? m['version'] as int : null,
      'local_status': localStatus,
      'updated_at': (m['updated_at'] ?? m['created_at'] ?? DateTime.now().toIso8601String()).toString(),
    };
  }

  Future<void> putRecord(String entity, Map<String, dynamic> m, {String localStatus = 'synced', DatabaseExecutor? tx}) async {
    final ex = tx ?? db;
    if (entity == 'message') m = await _keepLocalFile(ex, m);
    await ex.insert('records', _row(entity, m, localStatus), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// The server copy of a chat message never carries this phone's file path: keep it.
  Future<Map<String, dynamic>> _keepLocalFile(DatabaseExecutor ex, Map<String, dynamic> m) async {
    final att = m['attachment'];
    if (att is! Map || att['path'] != null) return m;
    final old = await ex.query('records', columns: ['data'], where: "entity = 'message' AND id = ?", whereArgs: [m['id']]);
    if (old.isEmpty) return m;
    final oldAtt = (jsonDecode(old.first['data'] as String) as Map)['attachment'];
    if (oldAtt is Map && oldAtt['path'] != null) {
      return {...m, 'attachment': {...Map<String, dynamic>.from(att), 'path': oldAtt['path']}};
    }
    return m;
  }

  /// Server data never overwrites a record that still has unsent local changes.
  Future<void> putServerRecords(String entity, List<dynamic> items, {DatabaseExecutor? tx}) async {
    final ex = tx ?? db;
    for (final it in items) {
      final m = Map<String, dynamic>.from(it as Map);
      final existing = await ex.query('records',
          columns: ['local_status'], where: 'entity = ? AND id = ?', whereArgs: [entity, m['id']]);
      if (existing.isNotEmpty) {
        final ls = existing.first['local_status'] as String?;
        if (ls == 'pending' || ls == 'rejected' || ls == 'conflict') continue;
      }
      await putRecord(entity, m, tx: ex);
    }
  }

  Future<List<Map<String, dynamic>>> records(String entity,
      {String? schoolId, String? classId, String? refId, String? day, String? orderBy}) async {
    final where = <String>['entity = ?'];
    final args = <Object?>[entity];
    if (schoolId != null) {
      where.add('school_id = ?');
      args.add(schoolId);
    }
    if (classId != null) {
      where.add('class_id = ?');
      args.add(classId);
    }
    if (refId != null) {
      where.add('ref_id = ?');
      args.add(refId);
    }
    if (day != null) {
      where.add('day = ?');
      args.add(day);
    }
    final rows = await db.query('records', where: where.join(' AND '), whereArgs: args, orderBy: orderBy);
    return rows.map((r) {
      final m = Map<String, dynamic>.from(jsonDecode(r['data'] as String) as Map);
      m['_local_status'] = r['local_status'];
      return m;
    }).toList();
  }

  Future<Map<String, dynamic>?> record(String entity, String id) async {
    final r = await db.query('records', where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
    if (r.isEmpty) return null;
    final m = Map<String, dynamic>.from(jsonDecode(r.first['data'] as String) as Map);
    m['_local_status'] = r.first['local_status'];
    return m;
  }

  Future<void> setLocalStatus(String entity, String id, String status, {DatabaseExecutor? tx}) async {
    await (tx ?? db).update('records', {'local_status': status}, where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
  }

  Future<void> deleteRecord(String entity, String id, {DatabaseExecutor? tx}) async {
    await (tx ?? db).delete('records', where: 'entity = ? AND id = ?', whereArgs: [entity, id]);
  }

  /// Removes synced records the user is no longer authorized to keep (e.g. after a revoked assignment).
  Future<void> pruneNotIn(String entity, String schoolId, Set<String> keepIds, {String idField = 'id', DatabaseExecutor? tx}) async {
    final ex = tx ?? db;
    final rows = await ex.query('records',
        columns: ['id', 'data'], where: "entity = ? AND school_id = ? AND local_status = 'synced'", whereArgs: [entity, schoolId]);
    for (final r in rows) {
      final m = jsonDecode(r['data'] as String) as Map;
      final key = idField == 'id' ? r['id'] as String : m[idField] as String?;
      if (key == null || !keepIds.contains(key)) {
        await ex.delete('records', where: 'entity = ? AND id = ?', whereArgs: [entity, r['id']]);
      }
    }
  }

  Future<void> wipeAll() async {
    await db.delete('records');
    await db.delete('pending_ops');
    await db.delete('kv');
    await db.delete('files');
  }
}
