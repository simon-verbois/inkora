import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/inkora_app.dart';
import 'app/licenses.dart';
import 'core/diagnostics/diagnostic_startup.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  startDiagnostics();
  registerInkoraLicenses();
  runApp(const ProviderScope(child: InkoraApp()));
}
