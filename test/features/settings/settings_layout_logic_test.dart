import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/l10n/messages.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/preference_labels.dart';
import 'package:inkora/features/settings/presentation/settings_adaptive_layout.dart';
import 'package:inkora/features/settings/presentation/settings_navigation.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/localized_app.dart';

Future<T> withMedia<T>(
  WidgetTester tester,
  Size size,
  double scale,
  T Function(BuildContext) read,
) async {
  late T value;
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
      child: Builder(
        builder: (context) {
          value = read(context);
          return const SizedBox();
        },
      ),
    ),
  );
  return value;
}

Widget localized(Widget child) => localizedApp(home: Scaffold(body: child));

void main() {
  testWidgets('wide settings need a 1000px landscape window and modest text', (
    tester,
  ) async {
    Future<bool> wide(double width, Size size, [double scale = 1]) =>
        withMedia(tester, size, scale, (c) => useWideSettings(c, width));
    expect(await wide(1200, const Size(1200, 800)), isTrue);
    expect(await wide(1000, const Size(1000, 800)), isTrue);
    expect(await wide(999, const Size(1200, 800)), isFalse);
    expect(
      await wide(1200, const Size(800, 1200)),
      isFalse,
      reason: 'portrait',
    );
    expect(await wide(1200, const Size(1200, 800), 1.3), isTrue);
    expect(await wide(1200, const Size(1200, 800), 1.4), isFalse);
  });

  for (final (width, split) in [(800.0, true), (720.0, true), (700.0, false)]) {
    testWidgets('settings columns split=$split at $width px', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const SettingsColumns(
                first: SizedBox(key: Key('first'), height: 40),
                second: SizedBox(key: Key('second'), height: 40),
              ),
            ),
          ),
        ),
      );
      final first = tester.getRect(find.byKey(const Key('first')));
      final second = tester.getRect(find.byKey(const Key('second')));
      if (split) {
        expect(first.top, second.top);
        expect(first.width, (width - 24) / 2);
        expect(second.left, first.right + 24);
      } else {
        expect(first.width, width);
        expect(second.top, first.bottom + 20);
      }
    });
  }

  testWidgets('settings search lists matches with their location', (
    tester,
  ) async {
    final selected = <String>[];
    Future<void> search(String query) async {
      await tester.pumpWidget(
        localized(
          Builder(
            builder: (context) => settingsSearchResults(
              context,
              query: query,
              onSelected: (section) => selected.add(section.id),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await search('gest');
    expect(find.text('Reading › Gestures'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-result-gestures')));
    expect(selected, ['gestures']);
    // Rows edited on the Settings page itself are found like any page.
    await search('reduce motion');
    expect(
      find.text('Appearance and language › Accessibility'),
      findsOneWidget,
    );
    await search('no such setting');
    expect(find.byKey(const Key('settings-no-results')), findsOneWidget);
    expect(find.byKey(const Key('settings-result-gestures')), findsNothing);
  });

  test('preference labels are distinct and translated everywhere', () {
    final labels = [
      for (final appearance in AppAppearance.values)
        appearanceLabel(appearance),
    ];
    final presets = [
      for (final preset in GesturePreset.values) gesturePresetLabel(preset),
    ];
    expect(labels.toSet(), hasLength(labels.length));
    expect(presets.toSet(), hasLength(presets.length));
    for (final language in languageNames.keys.where((l) => l != 'en')) {
      for (final label in [...labels, ...presets]) {
        expect(
          messages[language]?[label],
          isNotNull,
          reason: '$language "$label"',
        );
      }
    }
  });
}
