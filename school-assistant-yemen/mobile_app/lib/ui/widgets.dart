import 'package:flutter/material.dart';

import '../core/logic.dart';
import '../core/session.dart';
import '../core/settings.dart';
import '../core/updater.dart';
import '../core/strings.dart';
import '../core/sync_engine.dart';
import 'sync_center_screen.dart';

/// Always-visible connection / synchronization status (tap to open the sync center).
class SyncChip extends StatelessWidget {
  const SyncChip({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: SyncEngine.instance,
      builder: (context, _) {
        final e = SyncEngine.instance;
        final key = e.statusKey();
        final color = switch (key) {
          'st_synced' || 'st_online' => Colors.green,
          'st_sending' => Colors.blue,
          'st_pending' => Colors.orange,
          'st_offline' => Colors.grey,
          _ => Colors.red,
        };
        final icon = switch (key) {
          'st_sending' => Icons.sync,
          'st_offline' => Icons.cloud_off,
          'st_pending' => Icons.cloud_upload_outlined,
          'st_synced' || 'st_online' => Icons.cloud_done,
          _ => Icons.error_outline,
        };
        return Padding(
          padding: const EdgeInsetsDirectional.only(end: 8),
          child: ActionChip(
            avatar: Icon(icon, size: 18, color: color),
            label: Text(e.pending > 0 ? '${tr(key)} (${e.pending})' : tr(key), style: const TextStyle(fontSize: 12)),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SyncCenterScreen())),
          ),
        );
      },
    );
  }
}

class EmptyView extends StatelessWidget {
  final String? text;
  final IconData icon;
  const EmptyView({super.key, this.text, this.icon = Icons.inbox_outlined});
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: Theme.of(context).disabledColor),
            const SizedBox(height: 12),
            Text(text ?? tr('empty'), textAlign: TextAlign.center),
          ]),
        ),
      );
}

/// Colored pill for workflow / sync states.
class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final label = switch (status) {
      'pending' => tr('st_pending'),
      'synced' => tr('st_synced'),
      'conflict' => tr('st_review'),
      'rejected' => tr('st_rejected'),
      'local' => tr('st_saved_local'),
      _ => tr(workflowKey(status)),
    };
    final color = switch (status) {
      'approved' || 'synced' => Colors.green,
      'returned' || 'rejected' => Colors.red,
      'conflict' || 'under_review' => Colors.orange,
      'pending' || 'local' || 'draft' => Colors.blueGrey,
      _ => Colors.blue,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
      child: Text(label, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class DemoBanner extends StatelessWidget {
  const DemoBanner({super.key});
  @override
  Widget build(BuildContext context) {
    if (!Session.instance.isDemo) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      color: const Color(0xFFC9A227),
      padding: const EdgeInsets.all(6),
      child: Text(tr('demo_banner'), textAlign: TextAlign.center, style: const TextStyle(color: Colors.black87)),
    );
  }
}

void toast(BuildContext context, String msg, {bool error = false}) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    content: Text(msg),
    backgroundColor: error ? Colors.red.shade700 : null,
  ));
}

Future<bool> confirmDialog(BuildContext context, String msg) async {
  final r = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(msg),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(tr('ok'))),
      ],
    ),
  );
  return r ?? false;
}

/// Loads data asynchronously and rebuilds when sync finishes.
class AsyncView<T> extends StatefulWidget {
  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data, VoidCallback reload) builder;
  const AsyncView({super.key, required this.load, required this.builder});
  @override
  State<AsyncView<T>> createState() => _AsyncViewState<T>();
}

class _AsyncViewState<T> extends State<AsyncView<T>> {
  late Future<T> _f;
  bool _wasSyncing = false;

  @override
  void initState() {
    super.initState();
    _f = widget.load();
    SyncEngine.instance.addListener(_onSync);
  }

  void _onSync() {
    final s = SyncEngine.instance.syncing;
    if (_wasSyncing && !s && mounted) reload();
    _wasSyncing = s;
  }

  @override
  void dispose() {
    SyncEngine.instance.removeListener(_onSync);
    super.dispose();
  }

  void reload() => setState(() => _f = widget.load());

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
        future: _f,
        builder: (context, snap) {
          if (snap.hasError) {
            return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${tr('error')}: ${snap.error}', textAlign: TextAlign.center),
              TextButton(onPressed: reload, child: Text(tr('retry'))),
            ]));
          }
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          return widget.builder(context, snap.data as T, reload);
        },
      );
}

/// Assignment = (class, subject) pair the teacher is responsible for.
class AssignmentPicker extends StatelessWidget {
  final List<Map<String, dynamic>> assignments;
  final Map<String, String> classNames;
  final Map<String, String> subjectNames;
  final Map<String, dynamic>? value;
  final ValueChanged<Map<String, dynamic>?> onChanged;
  const AssignmentPicker({
    super.key,
    required this.assignments,
    required this.classNames,
    required this.subjectNames,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return DropdownButtonFormField<String>(
      isExpanded: true,
      value: value?['id'] as String?,
      decoration: InputDecoration(labelText: tr('choose_assignment')),
      items: [
        for (final a in assignments)
          DropdownMenuItem(
            value: a['id'] as String,
            child: Text('${classNames[a['class_id']] ?? ''} — ${subjectNames[a['subject_id']] ?? ''}',
                overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (id) => onChanged(assignments.firstWhere((a) => a['id'] == id)),
    );
  }
}

/// Checks GitHub releases for a newer build and offers a one-tap update.
Future<void> checkForUpdate(BuildContext context, {bool manual = false}) async {
  final u = await Updater.check();
  if (!context.mounted) return;
  if (u == null) {
    if (manual) toast(context, AppSettings.instance.isArabic ? 'لديك أحدث إصدار' : 'You have the latest version');
    return;
  }
  final ar = AppSettings.instance.isArabic;
  final go = await confirmDialog(
      context,
      ar
          ? 'يتوفر تحديث جديد للتطبيق (إصدار ${u.build}، ${(u.size / 1048576).toStringAsFixed(0)} ميغابايت). هل تريد تنزيله وتثبيته الآن؟\nبياناتك المحفوظة على الجهاز لن تُحذف.'
          : 'A new version is available (build ${u.build}, ${(u.size / 1048576).toStringAsFixed(0)} MB). Download and install now?\nYour saved data stays on the device.');
  if (!go || !context.mounted) return;
  final progress = ValueNotifier<double>(0);
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (c) => AlertDialog(
      title: Text(ar ? 'جارٍ تنزيل التحديث…' : 'Downloading update…'),
      content: ValueListenableBuilder<double>(
        valueListenable: progress,
        builder: (_, v, __) => LinearProgressIndicator(value: v > 0 ? v : null),
      ),
    ),
  );
  final err = await Updater.downloadAndInstall(u, (v) => progress.value = v);
  if (context.mounted) {
    Navigator.of(context, rootNavigator: true).pop();
    if (err != null) toast(context, err, error: true);
  }
}

/// Shows a banner as soon as an update has been downloaded in the background.
class UpdateCheckOnce extends StatelessWidget {
  const UpdateCheckOnce({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ReadyUpdate?>(
      valueListenable: Updater.ready,
      builder: (context, r, _) {
        if (r == null) return const SizedBox.shrink();
        final ar = AppSettings.instance.isArabic;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          color: const Color(0xFF0F8F7E),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: ListTile(
            leading: const Icon(Icons.system_update_rounded, color: Colors.white),
            title: Text(ar ? 'تحديث جديد جاهز (${r.info.build})' : 'Update ready (${r.info.build})',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            subtitle: Text(ar ? 'تم تنزيله تلقائيًا. بياناتك لن تُحذف.' : 'Downloaded automatically. Your data is kept.',
                style: const TextStyle(color: Colors.white70)),
            trailing: FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF0F2547)),
              onPressed: () async {
                final err = await Updater.install(r);
                if (err != null && context.mounted) toast(context, err, error: true);
              },
              child: Text(ar ? 'تثبيت' : 'Install'),
            ),
          ),
        );
      },
    );
  }
}
