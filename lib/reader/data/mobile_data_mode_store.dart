import 'package:drift/drift.dart';

import '../../core/storage/app_database.dart';
import '../domain/mobile_data_mode.dart';

/// Device-wide choice kept in one `app_preferences` row.
final class MobileDataModeStore {
  MobileDataModeStore(this.database);
  final AppDatabase database;
  static const key = 'reader-mobile-data';

  Future<MobileDataMode> load() async => MobileDataMode.parse(
    (await (database.select(
      database.appPreferences,
    )..where((row) => row.key.equals(key))).getSingleOrNull())?.payload,
  );

  Stream<MobileDataMode> watch() =>
      (database.select(database.appPreferences)
            ..where((row) => row.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => MobileDataMode.parse(row?.payload))
          .distinct();

  Future<void> save(MobileDataMode mode) => database.customUpdate(
    '''INSERT INTO app_preferences(key,payload) VALUES (?,?)
    ON CONFLICT(key) DO UPDATE SET payload=excluded.payload
    WHERE app_preferences.payload<>excluded.payload''',
    variables: [Variable(key), Variable(mode.name)],
    updates: {database.appPreferences},
  );
}
