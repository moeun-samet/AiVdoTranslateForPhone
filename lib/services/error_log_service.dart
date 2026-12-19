import 'package:flutter/foundation.dart';

class AppErrorLogEntry {
  final DateTime timestamp;
  final String source;
  final String message;

  const AppErrorLogEntry({
    required this.timestamp,
    required this.source,
    required this.message,
  });

  String get formattedTime {
    final h = timestamp.hour.toString().padLeft(2, '0');
    final m = timestamp.minute.toString().padLeft(2, '0');
    final s = timestamp.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String toLine() => '[$formattedTime] [$source] $message';
}

/// Lightweight in-memory ring buffer storing only the latest [maxEntries] error logs
/// so users/developers can quickly inspect & copy recent issues from Settings.
class ErrorLogService {
  ErrorLogService._();
  static final ErrorLogService instance = ErrorLogService._();

  static const int maxEntries = 40;
  final List<AppErrorLogEntry> _entries = [];
  final ValueNotifier<int> version = ValueNotifier<int>(0);

  List<AppErrorLogEntry> get entries => List.unmodifiable(_entries);
  int get count => _entries.length;
  bool get hasErrors => _entries.isNotEmpty;

  void record(String source, Object error) {
    final raw = error.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
    if (raw.isEmpty) return;
    final clipped = raw.length > 600 ? '${raw.substring(0, 600)}...' : raw;

    // Insert newest first and keep only the latest [maxEntries] logs.
    _entries.insert(
      0,
      AppErrorLogEntry(
        timestamp: DateTime.now(),
        source: source,
        message: clipped,
      ),
    );
    if (_entries.length > maxEntries) {
      _entries.removeRange(maxEntries, _entries.length);
    }
    version.value++;
  }

  void clear() {
    if (_entries.isEmpty) return;
    _entries.clear();
    version.value++;
  }

  String formatAll() {
    if (_entries.isEmpty) return 'No recent error logs.';
    final sb = StringBuffer('=== AI Video Translator Recent Logs (${_entries.length}) ===\n');
    for (final e in _entries) {
      sb.writeln(e.toLine());
    }
    return sb.toString().trimRight();
  }
}
