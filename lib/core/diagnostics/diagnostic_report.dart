import 'dart:io';

import 'diagnostic_entry.dart';
import 'diagnostic_redactor.dart';

/// Plain, sendable inputs of a report (they cross into a worker isolate).
final class DiagnosticReportOptions {
  const DiagnosticReportOptions({
    required this.appVersion,
    this.includeTitles = false,
    this.book,
    this.environment = const {},
    this.secrets = const {},
  });

  final String appVersion;
  final bool includeTitles;

  /// Restrict the events to one book (a per-download export).
  final String? book;
  final Map<String, String> environment;

  /// [DiagnosticRedactor.snapshot], so the final pass knows learned secrets.
  final Map<String, String> secrets;
}

/// Formats recorded events as a readable text file and summarises downloads
/// that failed, so the likely cause is visible before the raw timeline.
abstract final class DiagnosticReport {
  /// Entries from rotated files given oldest first; damaged lines are skipped.
  static List<DiagnosticEntry> readFiles(List<String> paths) {
    final entries = <DiagnosticEntry>[];
    for (final path in paths) {
      final file = File(path);
      if (!file.existsSync()) continue;
      for (final line in file.readAsLinesSync()) {
        final entry = DiagnosticEntry.parse(line);
        if (entry != null) entries.add(entry);
      }
    }
    return entries;
  }

  static String render(
    List<DiagnosticEntry> entries,
    DiagnosticReportOptions options,
  ) {
    final redactor = DiagnosticRedactor(options.secrets);
    final scoped = options.book == null
        ? entries
        : [
            for (final entry in entries)
              if (entry.fields['book'] == options.book) entry,
          ];
    final out = StringBuffer()
      ..writeln('Inkora diagnostic report')
      ..writeln('========================')
      ..writeln(
        'Generated: ${_time(DateTime.now().toUtc().millisecondsSinceEpoch)}',
      )
      ..writeln('App version: ${options.appVersion}');
    for (final MapEntry(:key, :value) in options.environment.entries) {
      out.writeln('$key: $value');
    }
    if (options.book != null) out.writeln('Book: ${options.book}');
    out
      ..writeln(
        'Events: ${scoped.length}'
        '${scoped.isEmpty ? '' : ' (${_time(scoped.first.time)} to ${_time(scoped.last.time)})'}',
      )
      ..writeln(
        'Privacy: passwords, API keys, tokens, usernames, e-mail addresses, '
        'server addresses and IP addresses are removed. '
        'Book titles are ${options.includeTitles ? 'included' : 'left out'}.',
      )
      ..writeln();
    final summary = _failureSummary(scoped);
    if (summary.isNotEmpty) {
      out
        ..writeln('Downloads with failures')
        ..writeln('-----------------------')
        ..writeln(summary);
    }
    out
      ..writeln('Events (UTC)')
      ..writeln('------------');
    for (final entry in scoped) {
      out.writeln(_format(entry, options.includeTitles));
      final stack = entry.fields['stack'];
      if (stack is String) {
        for (final frame in stack.split('\n')) {
          out.writeln('      at $frame');
        }
      }
    }
    // Defence in depth: nothing leaves this function unredacted.
    return redactor.redact(out.toString());
  }

  /// One timeline line, without its stack frames.
  static String formatEntry(
    DiagnosticEntry entry, {
    bool includeTitles = false,
  }) => _format(entry, includeTitles);

  static String _format(DiagnosticEntry entry, bool includeTitles) {
    final fields = <String>[];
    for (final MapEntry(:key, :value) in entry.fields.entries) {
      if (key == 'stack' || (key == 'title' && !includeTitles)) continue;
      fields.add('$key=${_value(value)}');
    }
    return '${_time(entry.time)} ${entry.level.code} '
        '${entry.category}.${entry.event}'
        '${fields.isEmpty ? '' : ' ${fields.join(' ')}'}';
  }

  static String _value(Object value) {
    if (value is! String) return '$value';
    final flat = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    return RegExp(r'^[A-Za-z0-9_.:/<>{}\-]+$').hasMatch(flat)
        ? flat
        : '"${flat.replaceAll('"', "'")}"';
  }

  static String _time(int millis) => DateTime.fromMillisecondsSinceEpoch(
    millis,
    isUtc: true,
  ).toIso8601String();

  static String _failureSummary(List<DiagnosticEntry> entries) {
    final books = <String, _BookFailures>{};
    for (final entry in entries) {
      final book = entry.fields['book'];
      if (entry.category != 'download' || book is! String) continue;
      final failures = books.putIfAbsent(book, () => _BookFailures());
      switch (entry.event) {
        case 'page_failed':
          failures.pages++;
          failures.last = entry;
        case 'job_failed' || 'job_retry' || 'enqueue_failed':
          failures.jobs++;
          failures.last = entry;
        case 'job_completed':
          failures.completed = true;
          failures.last = null;
      }
    }
    final lines = <String>[];
    for (final MapEntry(:key, :value) in books.entries) {
      final last = value.last;
      if (value.completed && last == null) continue;
      if (value.pages == 0 && value.jobs == 0) continue;
      final f = last?.fields ?? const {};
      final detail = [
        for (final name in const [
          'stage',
          'status',
          'failure',
          'cause',
          'error_type',
          'os_code',
          'message',
        ])
          if (f[name] != null) '$name=${_value(f[name]!)}',
      ].join(' ');
      lines.add(
        '- book=$key failed_jobs=${value.jobs} failed_pages=${value.pages}'
        '${last == null ? '' : ' last=${_time(last.time)} $detail'}',
      );
    }
    return lines.join('\n');
  }
}

final class _BookFailures {
  int pages = 0, jobs = 0;
  bool completed = false;
  DiagnosticEntry? last;
}
