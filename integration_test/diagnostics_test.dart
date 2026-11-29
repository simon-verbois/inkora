import 'package:flutter_test/flutter_test.dart';

import 'support/ui_fixture_binding.dart';
import '../test/core/diagnostics/diagnostic_log_test.dart' as log;
import '../test/core/diagnostics/diagnostic_redactor_test.dart' as redactor;
import '../test/core/network/komga_diagnostics_test.dart' as client;
import '../test/features/diagnostics/diagnostics_panel_test.dart' as panel;
import '../test/offline/download_diagnostics_test.dart' as downloads;

/// Runs the diagnostic log suites on the Android runtime: real file I/O,
/// rotation, worker isolates and the Settings panel in all locales. Each
/// suite is a group so its setUp does not leak into the others.
void main() {
  UiFixtureIntegrationBinding();
  group('redactor', redactor.main);
  group('log', log.main);
  group('client', client.main);
  group('downloads', downloads.main);
  group('panel', panel.main);
}
