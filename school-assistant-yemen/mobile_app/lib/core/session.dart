import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'demo.dart';
import 'local_db.dart';
import 'logic.dart';

/// Authenticated user, their schools/roles and secure token storage.
/// Tokens and the PIN hash live in Android Keystore-backed secure storage, never in plain prefs.
class Session extends ChangeNotifier {
  Session._();
  static final Session instance = Session._();

  final FlutterSecureStorage _secure = const FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  String? accessToken;
  String? refreshToken;
  Map<String, dynamic>? user;
  List<Map<String, dynamic>> schools = [];
  String? schoolId;
  String deviceId = '';
  DateTime? lastOnlineAuth;
  int offlineGraceDays = 21;
  bool locked = false;
  String? pinHash;

  bool get isLoggedIn => user != null && refreshToken != null;
  bool get hasLocalUser => user != null;
  bool get demo => accessToken == 'demo' && refreshToken == 'demo';
  Map<String, dynamic>? get school {
    for (final s in schools) {
      if (s['id'] == schoolId) return s;
    }
    return schools.isNotEmpty ? schools.first : null;
  }

  String get role => (school?['role'] as String?) ?? '';
  bool get isTeacher => role == 'teacher';
  List<String> get permissions => ((school?['permissions'] as List?) ?? const []).map((e) => e.toString()).toList();
  bool can(String perm) => permissions.contains(perm);
  bool get isDemo => school?['is_demo'] == true;
  String get userId => (user?['id'] as String?) ?? '';

  DateTime? get offlineUntil => lastOnlineAuth?.add(Duration(days: offlineGraceDays));
  bool get offlineValid => offlineAllowed(lastOnlineAuth, offlineGraceDays, DateTime.now());

  Future<void> load() async {
    final db = LocalDb.instance;
    deviceId = await db.getKv('device_id') ?? '';
    if (deviceId.isEmpty) {
      deviceId = const Uuid().v4();
      await db.setKv('device_id', deviceId);
    }
    accessToken = await _secure.read(key: 'access');
    refreshToken = await _secure.read(key: 'refresh');
    pinHash = await _secure.read(key: 'pin');
    final u = await db.getKv('user');
    if (u != null) user = Map<String, dynamic>.from(jsonDecode(u) as Map);
    final s = await db.getKv('schools');
    if (s != null) schools = (jsonDecode(s) as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    schoolId = await db.getKv('school_id');
    final l = await db.getKv('last_online_auth');
    lastOnlineAuth = l == null ? null : DateTime.tryParse(l);
    offlineGraceDays = int.tryParse(await db.getKv('offline_grace_days') ?? '') ?? 21;
    locked = pinHash != null;
    Api.instance.accessToken = () => accessToken;
    Api.instance.onRefresh = refresh;
  }

  Future<void> _apply(Map<String, dynamic> d) async {
    accessToken = d['access_token'] as String?;
    refreshToken = d['refresh_token'] as String?;
    user = Map<String, dynamic>.from(d['user'] as Map);
    schools = ((d['schools'] as List?) ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
    if (schools.every((s) => s['id'] != schoolId)) {
      schoolId = schools.isNotEmpty ? schools.first['id'] as String : null;
    }
    offlineGraceDays = (d['offline_grace_days'] as num?)?.toInt() ?? 21;
    lastOnlineAuth = DateTime.now();
    await _secure.write(key: 'access', value: accessToken);
    await _secure.write(key: 'refresh', value: refreshToken);
    final db = LocalDb.instance;
    await db.setKv('user', jsonEncode(user));
    await db.setKv('schools', jsonEncode(schools));
    await db.setKv('school_id', schoolId);
    await db.setKv('last_online_auth', lastOnlineAuth!.toIso8601String());
    await db.setKv('offline_grace_days', offlineGraceDays.toString());
    notifyListeners();
  }

  Future<void> login(String username, String password) async {
    final previousUser = await LocalDb.instance.getKv('user');
    final demoSession = Demo.login(username, password);
    if (demoSession != null) {
      await _guardUserSwitch(previousUser, demoSession);
      await Demo.seed();
      await _apply(demoSession);
      return;
    }
    final d = await Api.instance.post('/api/auth/login', {
      'username': username.trim(),
      'password': password,
      'device_id': deviceId,
      'device_name': 'Android',
    });
    await _guardUserSwitch(previousUser, d as Map);
    await _apply(Map<String, dynamic>.from(d));
  }

  Future<void> activate(String username, String code, String newPassword) async {
    final previousUser = await LocalDb.instance.getKv('user');
    final d = await Api.instance.post('/api/auth/activate', {
      'username': username.trim(),
      'activation_code': code.trim().toUpperCase(),
      'new_password': newPassword,
      'device_id': deviceId,
      'device_name': 'Android',
    });
    await _guardUserSwitch(previousUser, d as Map);
    await _apply(Map<String, dynamic>.from(d));
  }

  /// A different person signing in on this phone must never see the previous user's data.
  Future<void> _guardUserSwitch(String? previousUserJson, Map d) async {
    if (previousUserJson == null) return;
    final prev = jsonDecode(previousUserJson) as Map;
    final next = d['user'] as Map;
    final bothDemo = '${prev['id']}'.startsWith('demo-') && '${next['id']}'.startsWith('demo-');
    if (prev['id'] != next['id'] && !bothDemo) {
      final keepDevice = deviceId;
      await LocalDb.instance.wipeAll();
      await LocalDb.instance.setKv('device_id', keepDevice);
    }
  }

  Future<bool> refresh() async {
    if (refreshToken == null) return false;
    if (demo) return true;
    try {
      final d = await Api.instance.post('/api/auth/refresh', {'refresh_token': refreshToken});
      await _apply(Map<String, dynamic>.from(d as Map));
      return true;
    } on ApiException catch (e) {
      if (e.isAuth) {
        accessToken = null;
        await _secure.delete(key: 'access');
      }
      return false;
    }
  }

  Future<void> changePassword(String oldPw, String newPw) async {
    if (demo) throw ApiException(0, 'غير متاح في الوضع التجريبي');
    final d = await Api.instance.post('/api/auth/change-password', {'old_password': oldPw, 'new_password': newPw});
    await _apply(Map<String, dynamic>.from(d as Map));
  }

  Future<void> selectSchool(String id) async {
    schoolId = id;
    await LocalDb.instance.setKv('school_id', id);
    notifyListeners();
  }

  /// Requires a new online sign-in but keeps local (possibly unsynced) work on the device.
  Future<void> clearTokens() async {
    accessToken = null;
    refreshToken = null;
    await _secure.delete(key: 'access');
    await _secure.delete(key: 'refresh');
    notifyListeners();
  }

  /// A successful authenticated sync extends the offline-use window.
  Future<void> touchOnline() async {
    lastOnlineAuth = DateTime.now();
    await LocalDb.instance.setKv('last_online_auth', lastOnlineAuth!.toIso8601String());
  }

  /// Signs out and removes all local data (used for logout, lost/revoked device).
  Future<void> logoutAndWipe() async {
    final keepDevice = deviceId;
    await LocalDb.instance.wipeAll();
    await LocalDb.instance.setKv('device_id', keepDevice);
    await _secure.deleteAll();
    accessToken = null;
    refreshToken = null;
    user = null;
    schools = [];
    schoolId = null;
    pinHash = null;
    locked = false;
    lastOnlineAuth = null;
    notifyListeners();
  }

  // ------------------------------------------------------------ optional PIN lock
  String _hash(String pin) => sha256.convert(utf8.encode('pin:$deviceId:$pin')).toString();

  Future<void> setPin(String? pin) async {
    if (pin == null || pin.isEmpty) {
      pinHash = null;
      await _secure.delete(key: 'pin');
    } else {
      pinHash = _hash(pin);
      await _secure.write(key: 'pin', value: pinHash);
    }
    notifyListeners();
  }

  bool unlock(String pin) {
    if (pinHash == null || _hash(pin) == pinHash) {
      locked = false;
      notifyListeners();
      return true;
    }
    return false;
  }

  void lock() {
    if (pinHash != null) {
      locked = true;
      notifyListeners();
    }
  }
}
