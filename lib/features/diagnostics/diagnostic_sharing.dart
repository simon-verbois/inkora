import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/release_information.dart';
import '../../core/diagnostics/diagnostic_log.dart';

/// Builds, copies and saves the diagnostic report. The report is formatted in
/// a worker isolate and passes the redactor again before it is returned.
final class DiagnosticSharing {
  const DiagnosticSharing(this._ref, this._log);

  final Ref _ref;
  final DiagnosticLog _log;

  Future<String> report(
    BuildContext context, {
    bool includeTitles = false,
    String? book,
  }) async {
    final language = Localizations.localeOf(context).toLanguageTag();
    String version;
    try {
      version = (await _ref.read(releaseInformationProvider.future)).version;
    } catch (_) {
      version = 'unknown';
    }
    return _log.export(
      appVersion: version,
      includeTitles: includeTitles,
      book: book,
      environment: {
        'Platform':
            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
        'Dart': Platform.version.split(' ').first,
        'Build': kReleaseMode
            ? 'release'
            : kProfileMode
            ? 'profile'
            : 'debug',
        'Interface language': language,
      },
    );
  }

  Future<void> copy(String text) =>
      Clipboard.setData(ClipboardData(text: text));

  /// Returns false when the user dismissed the file picker.
  Future<bool> save(String text, {String? book}) async {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-${two(now.hour)}${two(now.minute)}';
    final scope = book == null ? 'diagnostics' : 'download-$book';
    final saved = await FilePicker.saveFile(
      fileName: 'inkora-$scope-$stamp.txt',
      bytes: Uint8List.fromList(utf8.encode(text)),
      mimeType: 'text/plain',
    );
    return saved != null;
  }
}

final diagnosticLogProvider = Provider<DiagnosticLog>(
  (ref) => DiagnosticLog.shared,
);

final diagnosticSharingProvider = Provider<DiagnosticSharing>(
  (ref) => DiagnosticSharing(ref, ref.watch(diagnosticLogProvider)),
);
