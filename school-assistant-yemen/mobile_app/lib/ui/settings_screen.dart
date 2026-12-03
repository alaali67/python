import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/repo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/strings.dart';
import '../core/sync_engine.dart';
import '../core/updater.dart';
import 'widgets.dart';

/// Profile & settings: language (Arabic/English), theme (light/dark/auto), font size, PIN lock,
/// password change, server address, sign-out with local data removal.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _changePassword(BuildContext context) async {
    final oldPw = TextEditingController();
    final newPw = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('change_password')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: oldPw, obscureText: true, decoration: InputDecoration(labelText: tr('old_password'))),
          const SizedBox(height: 10),
          TextField(controller: newPw, obscureText: true, decoration: InputDecoration(labelText: tr('new_password'))),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await Session.instance.changePassword(oldPw.text, newPw.text);
      if (context.mounted) toast(context, tr('save'));
    } on ApiException catch (e) {
      if (context.mounted) toast(context, e.isNetwork ? tr('requires_internet') : e.toString(), error: true);
    }
  }

  Future<void> _setPin(BuildContext context) async {
    final pin = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('set_pin')),
        content: TextField(controller: pin, obscureText: true, keyboardType: TextInputType.number, maxLength: 8),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('save'))),
        ],
      ),
    );
    if (ok == true && pin.text.length >= 4) await Session.instance.setPin(pin.text);
  }

  Future<void> _logout(BuildContext context) async {
    final pending = await Repo.instance.pendingCount() + await Repo.instance.problemCount();
    if (!context.mounted) return;
    final go = await confirmDialog(context, pending > 0 ? '${tr('logout_confirm')} ($pending)' : tr('logout_confirm_clean'));
    if (!go) return;
    if (pending > 0) {
      await SyncEngine.instance.syncNow(); // last attempt to deliver pending work
    }
    if (context.mounted) Navigator.of(context).popUntil((r) => r.isFirst);
    await Session.instance.logoutAndWipe();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.instance, Session.instance]),
      builder: (context, _) {
        final st = AppSettings.instance;
        final s = Session.instance;
        return Scaffold(
          appBar: AppBar(title: Text(tr('settings'))),
          body: ListView(children: [
            ListTile(
              leading: const Icon(Icons.person),
              title: Text((s.user?['full_name'] ?? '') as String),
              subtitle: Text('${s.user?['username'] ?? ''}\n${tr('school')}: ${s.school?['name'] ?? ''}'),
              isThreeLine: true,
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.language),
              title: Text(tr('language')),
              trailing: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'ar', label: Text(tr('arabic'))),
                  ButtonSegment(value: 'en', label: Text(tr('english'))),
                ],
                selected: {st.language},
                onSelectionChanged: (v) => st.setLanguage(v.first),
              ),
            ),
            ListTile(leading: const Icon(Icons.palette), title: Text(tr('theme'))),
            RadioListTile<ThemeMode>(
                value: ThemeMode.light, groupValue: st.themeMode, title: Text(tr('theme_light')), onChanged: (v) => st.setTheme(v!)),
            RadioListTile<ThemeMode>(
                value: ThemeMode.dark, groupValue: st.themeMode, title: Text(tr('theme_dark')), onChanged: (v) => st.setTheme(v!)),
            RadioListTile<ThemeMode>(
                value: ThemeMode.system, groupValue: st.themeMode, title: Text(tr('theme_auto')), onChanged: (v) => st.setTheme(v!)),
            ListTile(
              leading: const Icon(Icons.format_size),
              title: Text('${tr('font_size')}: ${(st.fontScale * 100).round()}%'),
              subtitle: Slider(
                value: st.fontScale,
                min: 0.85,
                max: 1.5,
                divisions: 13,
                onChanged: (v) => st.setFontScale(v),
              ),
            ),
            const Divider(),
            SwitchListTile(
              secondary: const Icon(Icons.pin),
              title: Text(tr('app_lock')),
              value: s.pinHash != null,
              onChanged: (v) => v ? _setPin(context) : s.setPin(null),
            ),
            ListTile(leading: const Icon(Icons.password), title: Text(tr('change_password')), onTap: () => _changePassword(context)),
            ListTile(
              leading: const Icon(Icons.dns),
              title: Text(tr('server')),
              subtitle: Text(st.serverUrl, textDirection: TextDirection.ltr),
            ),
            if (s.offlineUntil != null)
              ListTile(
                leading: const Icon(Icons.timer_outlined),
                title: Text(tr('offline_until')),
                subtitle: Text(s.offlineUntil!.toLocal().toString().split('.').first),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: Text(tr('logout'), style: const TextStyle(color: Colors.red)),
              onTap: () => _logout(context),
            ),
            ListTile(
              leading: const Icon(Icons.system_update),
              title: Text(st.isArabic ? 'التحقق من وجود تحديث' : 'Check for updates'),
              subtitle: Text('${st.isArabic ? 'الإصدار الحالي' : 'Current build'}: ${Updater.currentBuild}'),
              onTap: () => checkForUpdate(context, manual: true),
            ),
            AboutListTile(
              icon: const Icon(Icons.info_outline),
              applicationName: tr('app_name'),
              applicationVersion: '1.0.${Updater.currentBuild}',
              applicationLegalese: 'يوسف أحمد صغير محمد الحوري',
              child: Text(tr('about')),
            ),
          ]),
        );
      },
    );
  }
}
