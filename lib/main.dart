import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/inkora_app.dart';
import 'app/licenses.dart';
import 'core/diagnostics/diagnostic_startup.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  startDiagnostics();
  registerInkoraLicenses();
  runApp(const ProviderScope(child: InkoraApp()));
}
