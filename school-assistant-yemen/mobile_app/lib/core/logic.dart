// Pure business rules (no Flutter / plugin dependencies) so they can be unit-tested.

/// Result of validating a mark typed by a teacher.
class MarkValidation {
  final bool ok;
  final double? value;
  final String? errorKey;
  const MarkValidation(this.ok, this.value, this.errorKey);
}

/// A blank field is "missing" (never zero). A typed value must be numeric and within 0..max.
MarkValidation validateMark(String raw, double maxMark) {
  final s = raw.trim().replaceAll('٫', '.').replaceAll(',', '.');
  if (s.isEmpty) return const MarkValidation(true, null, null);
  final v = double.tryParse(_toLatinDigits(s));
  if (v == null || v.isNaN) return const MarkValidation(false, null, 'invalid_mark');
  if (v < 0 || v > maxMark) return const MarkValidation(false, null, 'invalid_mark');
  return MarkValidation(true, v, null);
}

String _toLatinDigits(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩';
  final b = StringBuffer();
  for (final ch in s.split('')) {
    final i = ar.indexOf(ch);
    b.write(i >= 0 ? i.toString() : ch);
  }
  return b.toString();
}

/// Exponential backoff for a failed operation: 30s, 60s, 120s ... capped at 1 hour.
Duration backoffFor(int retryCount) {
  final secs = 30 * (1 << (retryCount.clamp(0, 7)));
  return Duration(seconds: secs > 3600 ? 3600 : secs);
}

/// Whether the device may still be used offline since the last successful online authentication.
bool offlineAllowed(DateTime? lastOnlineAuth, int graceDays, DateTime now) {
  if (lastOnlineAuth == null) return false;
  return now.difference(lastOnlineAuth).inDays < graceDays;
}

/// Attendance totals per status.
Map<String, int> countStatuses(Iterable<String> statuses) {
  final m = <String, int>{};
  for (final s in statuses) {
    m[s] = (m[s] ?? 0) + 1;
  }
  return m;
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Maps a server submission status to the label key shown to the teacher.
String workflowKey(String status) {
  switch (status) {
    case 'draft':
      return 'wf_draft';
    case 'local':
      return 'wf_local';
    case 'pending':
      return 'wf_pending';
    case 'submitted':
      return 'wf_submitted';
    case 'under_review':
      return 'wf_under_review';
    case 'returned':
      return 'wf_returned';
    case 'resubmitted':
      return 'wf_resubmitted';
    case 'approved':
      return 'wf_approved';
    case 'archived':
      return 'wf_archived';
    default:
      return status;
  }
}
