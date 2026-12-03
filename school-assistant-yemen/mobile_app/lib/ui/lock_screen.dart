import 'package:flutter/material.dart';

import '../core/session.dart';
import '../core/strings.dart';

/// Optional local PIN lock (protects the device data if the phone is left unattended).
class LockScreen extends StatefulWidget {
  const LockScreen({super.key});
  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pin = TextEditingController();
  String? _err;

  void _try() {
    if (!Session.instance.unlock(_pin.text)) {
      setState(() => _err = tr('wrong_pin'));
      _pin.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_outline, size: 64),
            const SizedBox(height: 16),
            Text(tr('enter_pin'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            SizedBox(
              width: 220,
              child: TextField(
                controller: _pin,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                maxLength: 8,
                decoration: InputDecoration(errorText: _err),
                onSubmitted: (_) => _try(),
              ),
            ),
            FilledButton(onPressed: _try, child: Text(tr('ok'))),
          ]),
        ),
      ),
    );
  }
}
