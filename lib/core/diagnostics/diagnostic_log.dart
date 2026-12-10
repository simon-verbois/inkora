import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import 'diagnostic_entry.dart';
import 'diagnostic_errors.dart';
import 'diagnostic_redactor.dart';
import 'diagnostic_report.dart';

/// Local, bounded, redacted event log for troubleshooting.
///
/// Recording is synchronous and cheap: it sanitises a small field map into a
/// JSON line and queues it. Disk writes are serialised asynchronous appends of
/// whatever accumulated meanwhile, so no timer runs while the app is idle and
/// no file I/O blocks the UI isolate. Files rotate by size (three files of
/// [maximumFileBytes]). Reading, counting and rendering run in a worker
/// isolate. Nothing leaves the device unless the user exports it.
final class DiagnosticLog {
  DiagnosticLog({
    DiagnosticRedactor? redactor,
    this.maximumFileBytes = 256 * 1024,
    int Function()? clock,
  }) : redactor = redactor ?? DiagnosticRedactor.shared,
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Production instance. Tests assign an isolated one.
  static DiagnosticLog shared = DiagnosticLog();

  static const fileCount = 3;
  static const _memoryEntries = 500;
  static const _maximumFieldLength = 400;
  static const _maximumPerSecond = 200;
  static const _choiceFile = 'recording';
  static const _legacyDisabledMarker = 'disabled';

  final DiagnosticRedactor redactor;
  final int maximumFileBytes;
  final int Function() _clock;

  final _memory = ListQueue<DiagnosticEntry>();
  final _pending = <String>[];
  Directory? _directory;
  bool _enabled = true, _writing = false;
  int _bytes = 0;
  Future<void> _tail = Future.value();
  int _windowStart = 0, _windowCount = 0, _dropped = 0;

  /// In-memory entries, for tests.
  @visibleForTesting
  List<DiagnosticEntry> get recentForTest => _memory.toList();

  bool get enabled => _enabled;

  File _file(int index) => File('${_directory!.path}/log.$index.jsonl');

  /// Start persisting to [directory]; earlier entries are written first.
  ///
  /// The user's last choice (kept in [_choiceFile]) decides whether recording
  /// is on; without one, [recordByDefault] does. Production keeps the log off
  /// until the user turns it on in Settings > Diagnostics.
  Future<void> attach(
    Directory directory, {
    bool recordByDefault = true,
  }) async {
    try {
      await directory.create(recursive: true);
      _enabled = await _storedChoice(directory) ?? recordByDefault;
      if (!_enabled) {
        // Startup events buffered before the choice was known stay unrecorded.
        _memory.clear();
        _pending.clear();
      }
      _directory = directory;
      final current = _file(0);
      _bytes = await current.exists() ? await current.length() : 0;
      // A crash can leave a half-written last line; start the next on a new one.
      if (_bytes > 0 && !await _endsWithNewline(current)) {
        await current.writeAsString('\n', mode: FileMode.append);
        _bytes++;
      }
    } on FileSystemException {
      _directory = null;
      return;
    }
    _scheduleWrite();
  }

  static Future<bool?> _storedChoice(Directory directory) async {
    final choice = File('${directory.path}/$_choiceFile');
    if (await choice.exists()) return (await choice.readAsString()) == 'on';
    if (await File('${directory.path}/$_legacyDisabledMarker').exists()) {
      return false;
    }
    return null;
  }

  static Future<bool> _endsWithNewline(File file) async {
    final handle = await file.open();
    try {
      await handle.setPosition(await handle.length() - 1);
      return await handle.readByte() == 0x0a;
    } finally {
      await handle.close();
    }
  }

  void debug(String category, String event, {Map<String, Object?>? fields}) =>
      log(LogLevel.debug, category, event, fields: fields);

  void info(String category, String event, {Map<String, Object?>? fields}) =>
      log(LogLevel.info, category, event, fields: fields);

  void warning(
    String category,
    String event, {
    Map<String, Object?>? fields,
    Object? error,
  }) => log(LogLevel.warning, category, event, fields: fields, error: error);

  void error(
    String category,
    String event, {
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.error,
    category,
    event,
    fields: fields,
    error: error,
    stackTrace: stackTrace,
  );

  void log(
    LogLevel level,
    String category,
    String event, {
    Map<String, Object?>? fields,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!_enabled) return;
    final now = _clock();
    if (now - _windowStart >= 1000) {
      if (_dropped > 0) {
        _store(
          DiagnosticEntry(now, LogLevel.warning, 'log', 'overflow', {
            'dropped': _dropped,
          }),
        );
      }
      _windowStart = now;
      _windowCount = 0;
      _dropped = 0;
    }
    if (++_windowCount > _maximumPerSecond) {
      _dropped++;
      return;
    }
    final merged = <String, Object?>{
      ...?fields,
      if (error != null) ...describeError(error),
      if (stackTrace != null && level == LogLevel.error)
        'stack': describeStack(stackTrace),
    };
    _store(DiagnosticEntry(now, level, category, event, _sanitise(merged)));
  }

  void _store(DiagnosticEntry entry) {
    _memory.addLast(entry);
    if (_memory.length > _memoryEntries) _memory.removeFirst();
    if (_directory == null) {
      if (_pending.length >= _memoryEntries) _pending.removeAt(0);
      _pending.add(entry.line);
      return;
    }
    _pending.add(entry.line);
    _scheduleWrite();
  }

  Map<String, Object> _sanitise(Map<String, Object?> raw) {
    final out = <String, Object>{};
    for (final MapEntry(:key, :value) in raw.entries) {
      if (value == null || !_validKey.hasMatch(key)) continue;
      final clean = switch (value) {
        bool() || int() => value,
        double() => value.isFinite ? value : null,
        Duration() => value.inMilliseconds,
        Enum() => value.name,
        String() => _clip(redactor.redact(value)),
        _ => _clip(redactor.redact(value.toString())),
      };
      if (clean != null) out[key] = clean;
    }
    return out;
  }

  static final _validKey = RegExp(r'^[a-z][a-z0-9_]{0,31}$');

  static String _clip(String value) => value.length <= _maximumFieldLength
      ? value
      : '${value.substring(0, _maximumFieldLength)}…';

  void _scheduleWrite() {
    if (_writing || _pending.isEmpty || _directory == null) return;
    _writing = true;
    _tail = _tail.then((_) => _drain());
  }

  Future<void> _drain() async {
    try {
      while (_pending.isNotEmpty && _directory != null) {
        final lines = List<String>.of(_pending);
        _pending.clear();
        try {
          await _append(lines);
        } on FileSystemException {
          // Diagnostics must never disturb the app: drop the batch.
        }
      }
    } finally {
      _writing = false;
    }
  }

  /// Append [lines], rotating so no file exceeds [maximumFileBytes] (a single
  /// longer line still gets a file of its own).
  Future<void> _append(List<String> lines) async {
    final chunk = StringBuffer();
    var chunkLength = 0;
    Future<void> commit() async {
      if (chunkLength == 0) return;
      await _file(0).writeAsString(chunk.toString(), mode: FileMode.append);
      _bytes += chunkLength;
      chunk.clear();
      chunkLength = 0;
    }

    for (final line in lines) {
      final length = utf8.encode(line).length + 1;
      if (_bytes + chunkLength > 0 &&
          _bytes + chunkLength + length > maximumFileBytes) {
        await commit();
        await _rotate();
      }
      chunk.writeln(line);
      chunkLength += length;
    }
    await commit();
  }

  Future<void> _rotate() async {
    final oldest = _file(fileCount - 1);
    if (await oldest.exists()) await oldest.delete();
    for (var i = fileCount - 2; i >= 0; i--) {
      final file = _file(i);
      if (await file.exists()) await file.rename(_file(i + 1).path);
    }
    _bytes = 0;
  }

  /// Wait until every queued entry is on disk.
  Future<void> flush() async {
    _scheduleWrite();
    await _tail;
  }

  List<String> get _paths => [
    for (var i = fileCount - 1; i >= 0; i--) _file(i).path,
  ];

  /// Entries, oldest first, optionally limited to one book and the last
  /// [limit] events. Reads off the UI isolate.
  Future<List<DiagnosticEntry>> entries({String? book, int? limit}) async {
    if (_directory == null) {
      return [
        for (final entry in _memory)
          if (book == null || entry.fields['book'] == book) entry,
      ];
    }
    await flush();
    final paths = _paths;
    return Isolate.run(() {
      final all = DiagnosticReport.readFiles(paths);
      final filtered = book == null
          ? all
          : [
              for (final entry in all)
                if (entry.fields['book'] == book) entry,
            ];
      return limit == null || filtered.length <= limit
          ? filtered
          : filtered.sublist(filtered.length - limit);
    });
  }

  /// The formatted report. Redacts again as a last defence before export.
  Future<String> export({
    required String appVersion,
    bool includeTitles = false,
    String? book,
    Map<String, String> environment = const {},
  }) async {
    final options = DiagnosticReportOptions(
      appVersion: appVersion,
      includeTitles: includeTitles,
      book: book,
      environment: environment,
      secrets: redactor.snapshot(),
    );
    if (_directory == null) {
      return DiagnosticReport.render(_memory.toList(), options);
    }
    await flush();
    final paths = _paths;
    return Isolate.run(
      () => DiagnosticReport.render(DiagnosticReport.readFiles(paths), options),
    );
  }

  /// Event count, bytes on disk and the oldest recorded time.
  Future<({int entries, int bytes, int? since})> stats() async {
    if (_directory == null) {
      return (
        entries: _memory.length,
        bytes: 0,
        since: _memory.firstOrNull?.time,
      );
    }
    await flush();
    final paths = _paths;
    return Isolate.run(() {
      final all = DiagnosticReport.readFiles(paths);
      var bytes = 0;
      for (final path in paths) {
        final file = File(path);
        if (file.existsSync()) bytes += file.lengthSync();
      }
      return (entries: all.length, bytes: bytes, since: all.firstOrNull?.time);
    });
  }

  /// Delete every recorded event.
  Future<void> clear() async {
    _memory.clear();
    _pending.clear();
    if (_directory == null) return;
    await _tail;
    for (var i = 0; i < fileCount; i++) {
      final file = _file(i);
      if (await file.exists()) await file.delete();
    }
    _bytes = 0;
  }

  Future<void> setEnabled(bool value) async {
    if (value == _enabled) return;
    if (value) {
      _enabled = true;
      info('log', 'recording_enabled');
    } else {
      info('log', 'recording_disabled');
      _enabled = false;
    }
    final directory = _directory;
    if (directory == null) return;
    await flush();
    try {
      await File('${directory.path}/$_choiceFile')
          .writeAsString(value ? 'on' : 'off');
      final legacy = File('${directory.path}/$_legacyDisabledMarker');
      if (await legacy.exists()) await legacy.delete();
    } on FileSystemException {
      // The in-memory choice still applies for this run.
    }
  }

  /// Record uncaught framework and platform errors, then defer to the
  /// previously installed handlers so crash reporting and console output keep
  /// working. Safe to call once at startup.
  void installGlobalHandlers() {
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      error(
        'app',
        'flutter_error',
        fields: {
          'library': details.library,
          'context': details.context?.toDescription(),
          'silent': details.silent,
        },
        error: details.exception,
        stackTrace: details.stack,
      );
      (previousFlutter ?? FlutterError.presentError)(details);
    };
    final previousPlatform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (exception, stack) {
      error('app', 'uncaught_error', error: exception, stackTrace: stack);
      return previousPlatform?.call(exception, stack) ?? false;
    };
  }
}
