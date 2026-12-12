import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User interface preferences: language, theme (light/dark/auto), font size and server URL.
class AppSettings extends ChangeNotifier {
  AppSettings._();
  static final AppSettings instance = AppSettings._();

  /// Change this default (or pass --dart-define=API_URL=...) when the central server is deployed.
  static const String defaultServer =
      String.fromEnvironment('API_URL', defaultValue: 'https://xjvwekiiftudynwxgakw.supabase.co/functions/v1/api');

  SharedPreferences? _prefs;
  String language = 'ar';
  ThemeMode themeMode = ThemeMode.system;
  double fontScale = 1.0;
  String serverUrl = defaultServer;
  bool languageChosen = false;

  bool get isArabic => language == 'ar';
  Locale get locale => Locale(language);

  Future<void> load() async {
    _prefs = await SharedPreferences.getInstance();
    language = _prefs!.getString('language') ?? 'ar';
    languageChosen = _prefs!.getBool('language_chosen') ?? false;
    final t = _prefs!.getString('theme') ?? 'auto';
    themeMode = t == 'light' ? ThemeMode.light : (t == 'dark' ? ThemeMode.dark : ThemeMode.system);
    fontScale = _prefs!.getDouble('font_scale') ?? 1.0;
    final saved = _prefs!.getString('server_url');
    serverUrl = (saved == null || !saved.contains('.')) ? defaultServer : saved;
  }

  Future<void> setLanguage(String lang) async {
    language = lang;
    languageChosen = true;
    await _prefs?.setString('language', lang);
    await _prefs?.setBool('language_chosen', true);
    notifyListeners();
  }

  Future<void> setTheme(ThemeMode mode) async {
    themeMode = mode;
    await _prefs?.setString('theme', mode == ThemeMode.light ? 'light' : (mode == ThemeMode.dark ? 'dark' : 'auto'));
    notifyListeners();
  }

  Future<void> setFontScale(double v) async {
    fontScale = v;
    await _prefs?.setDouble('font_scale', v);
    notifyListeners();
  }

  Future<void> setServerUrl(String url) async {
    var u = url.trim();
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    serverUrl = u;
    await _prefs?.setString('server_url', u);
    notifyListeners();
  }
}
