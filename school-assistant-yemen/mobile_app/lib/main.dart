import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'core/local_db.dart';
import 'core/session.dart';
import 'core/settings.dart';
import 'core/strings.dart';
import 'core/sync_engine.dart';
import 'ui/home_screen.dart';
import 'ui/lock_screen.dart';
import 'ui/login_screen.dart';

const navy = Color(0xFF0F2547);
const teal = Color(0xFF0F8F7E);
const gold = Color(0xFFC9A227);

/// Lets services return the UI to the root (e.g. after a forced logout).
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppSettings.instance.load();
  await LocalDb.instance.open();
  await Session.instance.load();
  runApp(const SchoolApp());
}

ThemeData buildTheme(Brightness b) {
  final scheme = ColorScheme.fromSeed(
    seedColor: teal,
    brightness: b,
    primary: b == Brightness.light ? teal : const Color(0xFF3CC3AE),
    secondary: gold,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: b == Brightness.light ? const Color(0xFFF4F6F9) : const Color(0xFF0D1420),
    appBarTheme: AppBarTheme(
      backgroundColor: b == Brightness.light ? navy : const Color(0xFF0A1730),
      foregroundColor: Colors.white,
      centerTitle: false,
    ),
    inputDecorationTheme: const InputDecorationTheme(border: OutlineInputBorder(), isDense: true),
  );
}

class SchoolApp extends StatelessWidget {
  const SchoolApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([AppSettings.instance, Session.instance]),
      builder: (context, _) {
        final st = AppSettings.instance;
        return MaterialApp(
          title: tr('app_name'),
          debugShowCheckedModeBanner: false,
          navigatorKey: navigatorKey,
          locale: st.locale,
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildTheme(Brightness.light),
          darkTheme: buildTheme(Brightness.dark),
          themeMode: st.themeMode,
          builder: (context, child) {
            final mq = MediaQuery.of(context);
            return MediaQuery(
              data: mq.copyWith(textScaler: TextScaler.linear(st.fontScale)),
              child: child ?? const SizedBox.shrink(),
            );
          },
          home: const RootGate(),
        );
      },
    );
  }
}

/// Splash → login/activation → (optional PIN) → role dashboard.
class RootGate extends StatefulWidget {
  const RootGate({super.key});
  @override
  State<RootGate> createState() => _RootGateState();
}

class _RootGateState extends State<RootGate> with WidgetsBindingObserver {
  bool _splash = true;
  DateTime? _pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    SyncEngine.instance.onForcedLogout = () {
      navigatorKey.currentState?.popUntil((r) => r.isFirst);
      if (mounted) setState(() {});
    };
    Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _splash = false);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) _pausedAt = DateTime.now();
    if (state == AppLifecycleState.resumed && _pausedAt != null) {
      if (DateTime.now().difference(_pausedAt!).inMinutes >= 5) Session.instance.lock();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_splash) return const SplashScreen();
    return ListenableBuilder(listenable: Session.instance, builder: (context, _) => _gate());
  }

  Widget _gate() {
    final s = Session.instance;
    if (!s.isLoggedIn || !s.offlineValid) {
      SyncEngine.instance.stop();
      return LoginScreen(expired: s.isLoggedIn && !s.offlineValid);
    }
    if (s.locked) return const LockScreen();
    SyncEngine.instance.start();
    return const HomeScreen();
  }
}

class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: navy,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(color: teal, borderRadius: BorderRadius.circular(24)),
            child: const Icon(Icons.school_rounded, color: Colors.white, size: 60),
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(tr('app_name'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
          ),
          const SizedBox(height: 8),
          Container(width: 60, height: 3, color: gold),
        ]),
      ),
    );
  }
}
