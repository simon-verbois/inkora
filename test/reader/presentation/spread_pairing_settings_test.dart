import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_settings_sheet.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/localized_app.dart';
import '../../support/reader_fakes.dart';
import '../../support/reader_preferences.dart';

void main() {
  for (final locale in AppStrings.supportedLocales) {
    for (final size in [const Size(320, 640), const Size(1024, 768)]) {
      testWidgets('pairing modes persist and fit $locale / $size / 200%', (
        tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final database = AppDatabase(NativeDatabase.memory());
        final store = ReaderStore(database, 'reader-account');
        final manifest = readerManifest();
        addTearDown(() async {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.runAsync(database.close);
        });
        await tester.runAsync(() async {
          await store.saveOverrides(
            SettingsScope.global,
            '',
            const ReadingOverrides(mode: ReadingMode.manga),
          );
          await store.saveSpreadAnalysis(
            manifest,
            SpreadPairingAnalysis(
              revision: manifest.revision,
              rightToLeft: true,
              shifted: false,
            ),
          );
        });
        await tester.pumpWidget(
          localizedApp(
            theme: InkoraTheme.ocean(),
            locale: locale,
            textScale: 2,
            home: Scaffold(
              body: ReaderSettingsSheet(store: store, manifest: manifest),
            ),
          ),
        );
        Future<void> settle() async {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 30)),
          );
          await tester.pumpAndSettle();
        }

        await settle();
        for (final mode in [
          SpreadPairing.shifted,
          SpreadPairing.unshifted,
          SpreadPairing.automatic,
        ]) {
          await chooseReaderPreference(
            tester,
            'reader-choice-spreadPairing-${mode.name}',
          );
          expect(selectedReaderPreference(tester, 'spreadPairing'), mode.name);
          final settings = await tester.runAsync(
            () => store.settings(manifest).first,
          );
          expect(settings!.spreadPairing, mode);
          expect(settings.spreadOffset, mode == SpreadPairing.shifted);
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}
