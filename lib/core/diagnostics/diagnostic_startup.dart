import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'diagnostic_log.dart';

/// Install error capture and begin persisting, without delaying the first
/// frame: entries recorded before the directory resolves are queued and
/// written once it does.
void startDiagnostics({DiagnosticLog? log}) {
  final target = log ?? DiagnosticLog.shared;
  target.installGlobalHandlers();
  target.info(
    'app',
    'start',
    fields: {
      'platform': Platform.operatingSystem,
      'os_version': Platform.operatingSystemVersion,
      'dart': Platform.version.split(' ').first,
      'mode': kReleaseMode
          ? 'release'
          : kProfileMode
          ? 'profile'
          : 'debug',
      'system_locale': Platform.localeName,
      'processors': Platform.numberOfProcessors,
    },
  );
  unawaited(
    getApplicationSupportDirectory()
        .then(
          (directory) => target.attach(
            Directory('${directory.path}/diagnostics'),
            recordByDefault: false,
          ),
        )
        .catchError((Object _) {}),
  );
}
