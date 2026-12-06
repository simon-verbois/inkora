import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/onboarding_visuals.dart';
import '../library/series_detail_widget_test.dart' show openSeries;

void main() {
  setUpAll(loadOnboardingFonts);
  for (final locale in AppStrings.supportedLocales) {
    testWidgets(
      'accessibility offers no preferred-hand setting at 320dp/200%/$locale',
      (tester) async {
        final harness = await openSeries(
          tester,
          size: const Size(320, 640),
          textScale: 2,
          locale: locale.languageCode,
        );
        // The synopsis has no disclosure control to center any more.
        expect(find.byKey(const Key('detail-summary-toggle')), findsNothing);
        final router = harness.container.read(routerProvider);
        router.go('/settings/accessibility');
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('reader-choice-preferred-hand-left')),
          findsNothing,
        );
        expect(
          find.byKey(const Key('reader-choice-preferred-hand-right')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }
}
