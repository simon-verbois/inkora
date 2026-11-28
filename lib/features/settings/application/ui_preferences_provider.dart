import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/app_database.dart';
import '../../connection/application/session_controller.dart';
import '../data/ui_preferences_store.dart';
import '../domain/ui_preferences.dart';

// Observe the existing database future before a settings route needs it.
final settingsDatabaseProvider = FutureProvider<AppDatabase>(
  (ref) => ref.watch(databaseProvider),
  retry: (_, _) => null,
);

final uiPreferencesStoreProvider = Provider<Future<UiPreferencesStore>>((
  ref,
) async {
  return UiPreferencesStore(await ref.watch(databaseProvider));
});

final uiPreferencesProvider = StreamProvider<UiPreferences>((ref) async* {
  final store = await ref.watch(uiPreferencesStoreProvider);
  yield* store.watch();
}, retry: (_, _) => null);
