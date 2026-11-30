import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/l10n/messages.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/settings/presentation/preference_labels.dart';
import 'package:inkora/features/settings/presentation/settings_adaptive_layout.dart';
import 'package:inkora/features/settings/presentation/settings_navigation.dart';
import 'package:inkora/features/settings/presentation/settings_sections.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';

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

  testWidgets('settings sidebar needs room for both panes', (tester) async {
    Future<bool> sidebar(double width, double height, [double scale = 1]) =>
        withMedia(
          tester,
          Size(width, height),
          scale,
          (c) => useSettingsSidebar(c, width),
        );
    expect(await sidebar(800, 700), isTrue, reason: '264 + 536 fits');
    expect(await sidebar(799, 700), isFalse);
    expect(await sidebar(800, 599), isFalse, reason: 'short split screen');
    expect(await sidebar(1000, 500), isTrue, reason: 'wide landscape');
    // The form pane scales with text: 264 + 536 * 1.2 = 907.2.
    expect(await sidebar(907, 700, 1.2), isFalse);
    expect(await sidebar(908, 700, 1.2), isTrue);
    expect(await sidebar(1400, 900, 1.4), isFalse);
  });

  for (final (wide, width, split) in [
    (true, 800.0, true),
    (true, 700.0, false),
    (false, 800.0, false),
  ]) {
    testWidgets('settings columns split=$split for wide=$wide at $width px', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: SettingsPaneScope(
                wide: wide,
                child: const SettingsColumns(
                  first: SizedBox(key: Key('first'), height: 40),
                  second: SizedBox(key: Key('second'), height: 40),
                ),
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

  testWidgets('settings menu groups entries or lists search results', (
    tester,
  ) async {
    final entries = <(String, String?)>[];
    Future<void> menu(String query) async {
      entries.clear();
      await tester.pumpWidget(
        localized(
          Builder(
            builder: (context) => ListView(
              children: settingsMenu(
                context,
                query: query,
                entry: (section, path) {
                  entries.add((section.id, path));
                  return Text(section.id);
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await menu('');
    expect(entries.map((e) => e.$1), settingsSections.map((s) => s.id));
    expect(entries.every((e) => e.$2 == null), isTrue);
    for (final group in SettingsGroup.values) {
      expect(
        find.byKey(ValueKey('settings-group-${group.name}')),
        findsOneWidget,
      );
    }
    await menu('gest');
    expect(entries, [('gestures', 'Reading › Gestures')]);
    expect(find.byKey(const Key('settings-group-reading')), findsNothing);
    await menu('no such setting');
    expect(entries, isEmpty);
    expect(find.byKey(const Key('settings-no-results')), findsOneWidget);
  });

  testWidgets('settings search field closes through its own toggle', (
    tester,
  ) async {
    final queries = <String>[];
    var closed = 0;
    await tester.pumpWidget(
      localized(
        SettingsSearchField(onChanged: queries.add, onClose: () => closed++),
      ),
    );
    await tester.enterText(find.byKey(const Key('settings-search')), 'gest');
    expect(queries, ['gest']);
    await tester.tap(find.byKey(const Key('settings-sidebar-search-toggle')));
    expect(closed, 1);
    await tester.pumpWidget(localized(SettingsSearchField(onChanged: (_) {})));
    expect(
      find.byKey(const Key('settings-sidebar-search-toggle')),
      findsNothing,
    );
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
