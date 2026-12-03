import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import 'local_db.dart';
import 'session.dart';

/// Offline-first data access for the screens. Every write is stored locally first and
/// queued in a durable operation queue; the sync engine sends it when a connection exists.
class Repo {
  Repo._();
  static final Repo instance = Repo._();
  static const _uuid = Uuid();
  void Function()? onLocalChange; // set by the sync engine to schedule a sync

  LocalDb get _db => LocalDb.instance;
  Session get _s => Session.instance;
  String get sid => _s.schoolId ?? '';

  // ---------------------------------------------------------------- reference data
  Future<List<Map<String, dynamic>>> assignments() => _db.records('assignment', schoolId: sid);
  Future<List<Map<String, dynamic>>> classes() => _db.records('class', schoolId: sid);
  Future<List<Map<String, dynamic>>> subjects() => _db.records('subject', schoolId: sid);
  Future<List<Map<String, dynamic>>> staff() => _db.records('staff', schoolId: sid);

  Future<Map<String, String>> classNames() async =>
      {for (final c in await classes()) c['id'] as String: (c['name'] ?? '') as String};
  Future<Map<String, String>> subjectNames() async =>
      {for (final c in await subjects()) c['id'] as String: (c['name'] ?? '') as String};

  Future<Map<String, dynamic>?> schoolInfo() async {
    final s = await _db.getKv('school_info_$sid');
    return s == null ? null : Map<String, dynamic>.from(jsonDecode(s) as Map);
  }

  /// Students currently enrolled in a class (active enrollments only), sorted by name.
  Future<List<Map<String, dynamic>>> studentsInClass(String classId) async {
    final enr = await _db.records('enrollment', schoolId: sid, classId: classId);
    final ids = enr.where((e) => e['status'] == 'active').map((e) => e['student_id'] as String).toSet();
    final all = await _db.records('student', schoolId: sid);
    final out = all.where((s) => ids.contains(s['id'])).toList();
    out.sort((a, b) => (a['full_name'] as String).compareTo(b['full_name'] as String));
    return out;
  }

  Future<List<Map<String, dynamic>>> allStudents() async {
    final all = await _db.records('student', schoolId: sid);
    all.sort((a, b) => (a['full_name'] as String).compareTo(b['full_name'] as String));
    return all;
  }

  Future<Map<String, String>> studentClass() async {
    final enr = await _db.records('enrollment', schoolId: sid);
    return {for (final e in enr.where((e) => e['status'] == 'active')) e['student_id'] as String: e['class_id'] as String};
  }

  // ---------------------------------------------------------------- operation queue
  /// Local state for a fresh save: test mode has no server, so it is final immediately.
  String get _ls => _s.demo ? 'synced' : 'pending';

  Future<void> _enqueue(Transaction tx, String entity, String recordId, int? baseVersion, Map<String, dynamic> data) async {
    if (_s.demo) return;
    final existing = await tx.query('pending_ops',
        where: "entity = ? AND record_id = ? AND status IN ('pending','failed')", whereArgs: [entity, recordId]);
    if (existing.isNotEmpty) {
      // coalesce: one queued operation per record, keeps the original base version
      await tx.update('pending_ops', {'data': jsonEncode(data), 'status': 'pending', 'next_attempt_at': null},
          where: 'op_id = ?', whereArgs: [existing.first['op_id']]);
      return;
    }
    final seq = Sqflite.firstIntValue(await tx.rawQuery('SELECT COALESCE(MAX(seq),0)+1 FROM pending_ops')) ?? 1;
    await tx.insert('pending_ops', {
      'op_id': _uuid.v4(),
      'entity': entity,
      'record_id': recordId,
      'school_id': sid,
      'user_id': _s.userId,
      'device_id': _s.deviceId,
      'created_at': DateTime.now().toIso8601String(),
      'base_version': baseVersion,
      'data': jsonEncode(data),
      'status': 'pending',
      'retry_count': 0,
      'seq': seq,
    });
  }

  Future<int> pendingCount() async =>
      Sqflite.firstIntValue(await _db.db.rawQuery("SELECT COUNT(*) FROM pending_ops WHERE status IN ('pending','sending','failed')")) ?? 0;

  Future<int> problemCount() async =>
      Sqflite.firstIntValue(await _db.db.rawQuery("SELECT COUNT(*) FROM pending_ops WHERE status IN ('conflict','rejected')")) ?? 0;

  Future<List<Map<String, dynamic>>> operations() async {
    final rows = await _db.db.query('pending_ops', orderBy: 'seq');
    return rows.map((r) => Map<String, dynamic>.from(r)).toList();
  }

  void _changed() => onLocalChange?.call();

  /// Records what a user did (shown to the administration in «فريق المدرسة والنشاط»).
  Future<void> logActivity(String action, String detail) async {
    await _db.putRecord('activity', {
      'id': _uuid.v4(),
      'school_id': sid,
      'user_id': _s.userId,
      'user_name': _s.user?['full_name'],
      'role': _s.role,
      'action': action,
      'detail': detail,
      'created_at': DateTime.now().toIso8601String(),
    });
    await _db.setKv('last_seen_${_s.userId}', DateTime.now().toIso8601String());
  }

  Future<List<Map<String, dynamic>>> activity({String? userId}) async {
    var rows = await _db.records('activity', schoolId: sid);
    if (userId != null) rows = rows.where((r) => r['user_id'] == userId).toList();
    rows.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
    return rows;
  }

  Future<DateTime?> lastSeen(String userId) async {
    final v = await _db.getKv('last_seen_$userId');
    return v == null ? null : DateTime.tryParse(v);
  }

  Future<void> touchPresence() async => _db.setKv('last_seen_${_s.userId}', DateTime.now().toIso8601String());

  // ---------------------------------------------------------------- attendance
  Future<Map<String, Map<String, dynamic>>> attendance(String classId, String subjectId, String day) async {
    final rows = await _db.records('attendance', schoolId: sid, classId: classId, refId: subjectId, day: day);
    return {for (final r in rows) r['student_id'] as String: r};
  }

  Future<void> saveAttendance(String classId, String subjectId, String day, Map<String, String> statuses,
      {Map<String, String>? notes}) async {
    final existing = await attendance(classId, subjectId, day);
    await _db.db.transaction((tx) async {
      for (final e in statuses.entries) {
        final old = existing[e.key];
        if (old != null && old['status'] == e.value && (old['note'] ?? '') == (notes?[e.key] ?? '')) continue;
        final id = (old?['id'] as String?) ?? _uuid.v4();
        final data = <String, dynamic>{
          'id': id,
          'school_id': sid,
          'class_id': classId,
          'subject_id': subjectId,
          'student_id': e.key,
          'day': day,
          'status': e.value,
          'note': notes?[e.key],
          'version': old?['version'],
          'updated_at': DateTime.now().toIso8601String(),
        };
        await _db.putRecord('attendance', data, localStatus: _ls, tx: tx);
        await _enqueue(tx, 'attendance', id, old?['version'] as int?, Map<String, dynamic>.from(data)..remove('version'));
      }
    });
    await logActivity('attendance', '${statuses.length} طالب — $day');
    _changed();
  }

  // ---------------------------------------------------------------- exams & marks
  Future<List<Map<String, dynamic>>> exams({String? classId}) async {
    final rows = await _db.records('exam', schoolId: sid, classId: classId);
    rows.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
    return rows;
  }

  Future<String> createExam(Map<String, dynamic> a, String name, String type, double maxMark) async {
    final id = _uuid.v4();
    final data = <String, dynamic>{
      'id': id,
      'school_id': sid,
      'class_id': a['class_id'],
      'subject_id': a['subject_id'],
      'name': name,
      'exam_type': type,
      'max_mark': maxMark,
      'status': 'open',
      'created_at': DateTime.now().toIso8601String(),
    };
    await _db.db.transaction((tx) async {
      await _db.putRecord('exam', data, localStatus: _ls, tx: tx);
      await _enqueue(tx, 'exam', id, null, data);
    });
    await logActivity('exam', name);
    _changed();
    return id;
  }

  Future<Map<String, Map<String, dynamic>>> marks(String examId) async {
    final rows = await _db.records('mark', schoolId: sid, refId: examId);
    return {for (final r in rows) r['student_id'] as String: r};
  }

  /// rows: studentId -> (mark or null, status). Blank stays "missing", never zero.
  Future<void> saveMarks(String examId, Map<String, MapEntry<double?, String>> rows) async {
    final existing = await marks(examId);
    await _db.db.transaction((tx) async {
      for (final e in rows.entries) {
        final old = existing[e.key];
        final mark = e.value.key;
        final status = e.value.value;
        if (old != null && old['locked'] == true) continue;
        if (old != null && old['mark'] == mark && old['mark_status'] == status) continue;
        if (old == null && mark == null && status == 'missing') continue;
        final id = (old?['id'] as String?) ?? _uuid.v4();
        final data = <String, dynamic>{
          'id': id,
          'school_id': sid,
          'exam_id': examId,
          'student_id': e.key,
          'mark': mark,
          'mark_status': status,
          'locked': false,
          'version': old?['version'],
          'updated_at': DateTime.now().toIso8601String(),
        };
        await _db.putRecord('mark', data, localStatus: _ls, tx: tx);
        await _enqueue(tx, 'mark', id, old?['version'] as int?, Map<String, dynamic>.from(data)..remove('version'));
      }
    });
    await logActivity('marks', '${rows.length} درجة');
    _changed();
  }

  // ---------------------------------------------------------------- submissions
  Future<List<Map<String, dynamic>>> submissions() async {
    final rows = await _db.records('submission', schoolId: sid);
    rows.sort((a, b) => ((b['submitted_at'] ?? '') as String).compareTo((a['submitted_at'] ?? '') as String));
    return rows;
  }

  Future<Map<String, dynamic>?> submissionFor(String refId) async {
    final rows = await _db.records('submission', schoolId: sid, refId: refId);
    if (rows.isEmpty) return null;
    rows.sort((a, b) => ((b['submitted_at'] ?? '') as String).compareTo((a['submitted_at'] ?? '') as String));
    return rows.first;
  }

  Future<List<Map<String, dynamic>>> reviews(String submissionId) => _db.records('review', schoolId: sid, refId: submissionId);

  /// Creates a submission or resubmits a returned one. Server receipt != approval.
  Future<void> submit(String kind, String refId, String title, {String? note}) async {
    final prev = await submissionFor(refId);
    final reuse = prev != null && prev['status'] == 'returned';
    if (prev != null && !reuse && prev['status'] != 'approved' && prev['status'] != 'archived') {
      return; // already submitted / waiting
    }
    final id = reuse ? prev!['id'] as String : _uuid.v4();
    final data = <String, dynamic>{
      'id': id,
      'school_id': sid,
      'kind': kind,
      'ref_id': refId,
      'title': title,
      'note': note,
      'status': _s.demo ? (reuse ? 'resubmitted' : 'submitted') : 'pending',
      'teacher_user_id': _s.userId,
      'teacher_name': _s.user?['full_name'],
      'submitted_at': DateTime.now().toIso8601String(),
    };
    final demoPlan = _s.demo && kind == 'lesson_plan' ? await _db.record('lesson_plan', refId) : null;
    await _db.db.transaction((tx) async {
      await _db.putRecord('submission', data, localStatus: _ls, tx: tx);
      if (demoPlan != null) {
        final p = demoPlan;
        {
          p.remove('_local_status');
          await _db.putRecord('lesson_plan', {...p, 'status': 'submitted'}, tx: tx);
        }
      }
      await _enqueue(tx, 'submission', id, null, {'kind': kind, 'ref_id': refId, 'title': title, 'note': note});
    });
    await logActivity('submission', title);
    _changed();
  }

  // ---------------------------------------------------------------- plans
  Future<List<Map<String, dynamic>>> plans(String type) async {
    final rows = await _db.records('lesson_plan', schoolId: sid, refId: type);
    rows.sort((a, b) => ((b['updated_at'] ?? '') as String).compareTo((a['updated_at'] ?? '') as String));
    return rows;
  }

  Future<String> savePlan(Map<String, dynamic> plan) async {
    final id = (plan['id'] as String?) ?? _uuid.v4();
    final old = await _db.record('lesson_plan', id);
    final data = <String, dynamic>{
      ...plan,
      'id': id,
      'school_id': sid,
      'teacher_user_id': _s.userId,
      'status': old?['status'] ?? 'draft',
      'admin_feedback': old?['admin_feedback'],
      'version': old?['version'],
      'updated_at': DateTime.now().toIso8601String(),
    };
    data.remove('_local_status');
    await _db.db.transaction((tx) async {
      await _db.putRecord('lesson_plan', data, localStatus: _ls, tx: tx);
      await _enqueue(tx, 'lesson_plan', id, old?['version'] as int?, {
        'plan_type': data['plan_type'],
        'title': data['title'],
        'subject_id': data['subject_id'],
        'class_id': data['class_id'],
        'plan_date': data['plan_date'],
        'content': data['content'],
      });
    });
    await logActivity('plan', '${plan['title'] ?? ''}');
    _changed();
    return id;
  }

  // ---------------------------------------------------------------- communication
  Future<List<Map<String, dynamic>>> announcements() async {
    final rows = await _db.records('announcement', schoolId: sid);
    rows.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
    return rows;
  }

  Future<List<Map<String, dynamic>>> messages() async {
    final rows = await _db.records('message', schoolId: sid);
    rows.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
    return rows;
  }

  Future<void> sendMessage(String recipientId, String subject, String body, {Map<String, dynamic>? attachment}) async {
    final id = _uuid.v4();
    final data = <String, dynamic>{
      'id': id,
      'school_id': sid,
      'sender_id': _s.userId,
      'recipient_id': recipientId,
      'subject': subject,
      'body': body,
      if (attachment != null) 'attachment': attachment,
      'created_at': DateTime.now().toIso8601String(),
    };
    await _db.db.transaction((tx) async {
      await _db.putRecord('message', data, localStatus: _ls, tx: tx);
      await _enqueue(tx, 'message', id, null,
          {'recipient_id': recipientId, 'subject': subject, 'body': body, if (attachment != null) 'attachment': attachment});
    });
    await logActivity('message', subject);
    _changed();
  }

  /// Conversation with one person, oldest first.
  Future<List<Map<String, dynamic>>> chatWith(String peerId) async {
    final me = _s.userId;
    final rows = (await messages())
        .where((m) => (m['sender_id'] == me && m['recipient_id'] == peerId) || (m['sender_id'] == peerId && m['recipient_id'] == me))
        .toList();
    rows.sort((a, b) => ((a['created_at'] ?? '') as String).compareTo((b['created_at'] ?? '') as String));
    return rows;
  }

  /// Marks the peer's messages to me as read (locally at once; on the server when online).
  Future<List<String>> markChatRead(String peerId) async {
    final me = _s.userId;
    final ids = <String>[];
    for (final m in await messages()) {
      if (m['sender_id'] == peerId && m['recipient_id'] == me && m['read_at'] == null) {
        final ls = m.remove('_local_status') as String? ?? 'synced';
        await _db.putRecord('message', {...m, 'read_at': DateTime.now().toIso8601String()}, localStatus: ls);
        ids.add(m['id'] as String);
      }
    }
    return ids;
  }

  Future<List<Map<String, dynamic>>> notifications() async {
    final rows = await _db.records('notification', schoolId: sid);
    rows.sort((a, b) => ((b['created_at'] ?? '') as String).compareTo((a['created_at'] ?? '') as String));
    return rows;
  }

  Future<List<Map<String, dynamic>>> timetable() => _db.records('timetable', schoolId: sid);
  Future<List<Map<String, dynamic>>> library() => _db.records('library', schoolId: sid);

  Future<Map<String, String>> downloadedFiles() async {
    final rows = await _db.db.query('files');
    return {for (final r in rows) r['file_id'] as String: r['path'] as String};
  }

  Future<void> registerFile(String fileId, String itemId, String path, int size, String? sha) async {
    await _db.db.insert('files', {
      'file_id': fileId,
      'item_id': itemId,
      'path': path,
      'size': size,
      'sha256': sha,
      'downloaded_at': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> forgetFile(String fileId) async {
    await _db.db.delete('files', where: 'file_id = ?', whereArgs: [fileId]);
  }

  Future<int> filesSize() async =>
      Sqflite.firstIntValue(await _db.db.rawQuery('SELECT COALESCE(SUM(size),0) FROM files')) ?? 0;
}

/// Test-mode review on the phone (in real use the decision is made on the server).
extension DemoReview on Repo {
  Future<void> demoReview(Map<String, dynamic> sub, String action, String? comment) async {
    final db = LocalDb.instance;
    final status = action == 'approve' ? 'approved' : 'returned';
    final s = Map<String, dynamic>.from(sub)..remove('_local_status');
    final refId = s['ref_id'] as String?;
    // read everything first: sqflite must not be queried outside the transaction while it is open
    final plan = refId != null && s['kind'] == 'lesson_plan' ? await db.record('lesson_plan', refId) : null;
    final exam = refId != null && s['kind'] == 'grades' ? await db.record('exam', refId) : null;
    final marks = refId != null && s['kind'] == 'grades' ? await db.records('mark', refId: refId) : <Map<String, dynamic>>[];
    await db.db.transaction((tx) async {
      await db.putRecord('submission', {...s, 'status': status}, tx: tx);
      await db.putRecord('review', {
        'id': const Uuid().v4(),
        'school_id': s['school_id'],
        'submission_id': s['id'],
        'action': action,
        'comment': comment,
        'created_at': DateTime.now().toIso8601String(),
      }, tx: tx);
      if (plan != null) {
        final p = plan;
        {
          p.remove('_local_status');
          await db.putRecord('lesson_plan', {...p, 'status': status, if (comment != null) 'admin_feedback': comment}, tx: tx);
        }
      }
      if (action == 'approve') {
        final e = exam;
        if (e != null) {
          e.remove('_local_status');
          await db.putRecord('exam', {...e, 'status': 'approved'}, tx: tx);
        }
        for (final m in marks) {
          m.remove('_local_status');
          await db.putRecord('mark', {...m, 'locked': true}, tx: tx);
        }
      }
      await db.putRecord('notification', {
        'id': const Uuid().v4(),
        'school_id': s['school_id'],
        'title': action == 'approve' ? 'تم اعتماد إرساليتك' : 'أعيدت إرساليتك للتعديل',
        'body': '${s['title']}${comment == null ? '' : ' — $comment'}',
        'kind': 'review',
        'ref_id': s['id'],
        'created_at': DateTime.now().toIso8601String(),
      }, tx: tx);
    });
    await logActivity(action == 'approve' ? 'approved' : 'returned', '${s['title']}');
  }
}
