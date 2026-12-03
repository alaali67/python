import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/demo.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/strings.dart';

/// Arabic-first entrance with language choice (العربية / English) and theme (light/dark/auto).
class LoginScreen extends StatefulWidget {
  final bool expired;
  const LoginScreen({super.key, this.expired = false});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  bool _activate = false;
  bool _busy = false;
  bool _hide = true;
  String? _error;
  final _user = TextEditingController();
  final _pw = TextEditingController();
  final _code = TextEditingController();
  final _server = TextEditingController(text: AppSettings.instance.serverUrl);
  final _form = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    final u = Session.instance.user;
    if (u != null) _user.text = (u['username'] ?? '') as String;
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppSettings.instance.setServerUrl(_server.text);
      if (_activate) {
        await Session.instance.activate(_user.text, _code.text, _pw.text);
      } else {
        await Session.instance.login(_user.text, _pw.text);
      }
    } on ApiException catch (e) {
      setState(() => _error = e.toString());
    } catch (e) {
      setState(() => _error = '${tr('error')}: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final st = AppSettings.instance;
    final insecure = _server.text.trim().startsWith('http://');
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          image: DecorationImage(
            image: const AssetImage('assets/bg.jpg'),
            fit: BoxFit.cover,
            alignment: Alignment.centerLeft,
            colorFilter: dark ? ColorFilter.mode(Colors.black.withValues(alpha: 0.55), BlendMode.darken) : null,
          ),
        ),
        child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                elevation: 8,
                shadowColor: Colors.black26,
                color: dark ? const Color(0xEE151F2E) : const Color(0xF2FFFFFF),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
                child: Padding(
                padding: const EdgeInsets.all(20),
                child: Form(
                key: _form,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // language choice is the very first thing on the entrance screen
                  SegmentedButton<String>(
                    segments: [
                      ButtonSegment(value: 'ar', label: Text(tr('arabic'))),
                      ButtonSegment(value: 'en', label: Text(tr('english'))),
                    ],
                    selected: {st.language},
                    onSelectionChanged: (v) => st.setLanguage(v.first),
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<ThemeMode>(
                    segments: [
                      ButtonSegment(value: ThemeMode.light, icon: const Icon(Icons.light_mode), label: Text(tr('theme_light'))),
                      ButtonSegment(value: ThemeMode.dark, icon: const Icon(Icons.dark_mode), label: Text(tr('theme_dark'))),
                      ButtonSegment(value: ThemeMode.system, icon: const Icon(Icons.brightness_auto), label: Text(tr('theme_auto').split(' ').first)),
                    ],
                    selected: {st.themeMode},
                    onSelectionChanged: (v) => st.setTheme(v.first),
                  ),
                  const SizedBox(height: 28),
                  Icon(Icons.school_rounded, size: 72, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 8),
                  Text(tr('app_name'), textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 24),
                  if (Demo.enabled && !_activate)
                    Card(
                      color: const Color(0xFFFFF4D6),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          AppSettings.instance.isArabic
                              ? 'وضع التجربة (بدون خادم):\nالإدارة: admin   •   المعلم: teacher\nكلمة المرور: ${Demo.password}'
                              : 'Test mode (no server needed):\nAdministration: admin   •   Teacher: teacher\nPassword: ${Demo.password}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.black87),
                        ),
                      ),
                    ),
                  if (widget.expired)
                    Card(
                      color: Colors.orange.shade100,
                      child: Padding(padding: const EdgeInsets.all(12), child: Text(tr('session_expired'), style: const TextStyle(color: Colors.black87))),
                    ),
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, icon: const Icon(Icons.login), label: Text(tr('login'))),
                      ButtonSegment(value: true, icon: const Icon(Icons.key), label: Text(tr('activate'))),
                    ],
                    selected: {_activate},
                    onSelectionChanged: (v) => setState(() => _activate = v.first),
                  ),
                  const SizedBox(height: 16),
                  if (_activate) Text(tr('activation_help'), style: Theme.of(context).textTheme.bodySmall),
                  if (_activate) const SizedBox(height: 12),
                  TextFormField(
                    controller: _user,
                    decoration: InputDecoration(labelText: tr('username'), prefixIcon: const Icon(Icons.person)),
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v ?? '').trim().isEmpty ? tr('username') : null,
                  ),
                  const SizedBox(height: 12),
                  if (_activate) ...[
                    TextFormField(
                      controller: _code,
                      decoration: InputDecoration(labelText: tr('activation_code'), prefixIcon: const Icon(Icons.vpn_key)),
                      textCapitalization: TextCapitalization.characters,
                      validator: (v) => (v ?? '').trim().length < 6 ? tr('activation_code') : null,
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _pw,
                    obscureText: _hide,
                    decoration: InputDecoration(
                      labelText: _activate ? tr('new_password') : tr('password'),
                      prefixIcon: const Icon(Icons.lock),
                      suffixIcon: IconButton(
                          icon: Icon(_hide ? Icons.visibility : Icons.visibility_off),
                          onPressed: () => setState(() => _hide = !_hide)),
                    ),
                    validator: (v) => (v ?? '').isEmpty ? tr('password') : null,
                    onFieldSubmitted: (_) => _submit(),
                  ),
                  const SizedBox(height: 12),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(tr('server')),
                    initiallyExpanded: !Demo.enabled && !_server.text.contains('.'),
                    children: [
                      TextFormField(
                        controller: _server,
                        keyboardType: TextInputType.url,
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(hintText: tr('server_hint'), prefixIcon: const Icon(Icons.dns)),
                        onChanged: (_) => setState(() {}),
                        validator: (v) {
                          if (Demo.login(_user.text, _pw.text) != null) return null; // test mode needs no server
                          final u = Uri.tryParse((v ?? '').trim());
                          return (u == null || !(u.isScheme('https') || u.isScheme('http')) || u.host.isEmpty) ? tr('server_hint') : null;
                        },
                      ),
                      if (insecure)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(tr('insecure_server'), style: const TextStyle(color: Colors.orange)),
                        ),
                    ],
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _submit,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(_activate ? Icons.verified_user : Icons.login),
                    label: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_activate ? tr('activate') : tr('login')),
                    ),
                  ),
                ]),
              ),
              ),
              ),
            ),
          ),
        ),
      ),
      ),
    );
  }
}
