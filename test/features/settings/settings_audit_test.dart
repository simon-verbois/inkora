import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/icons/inkora_icons.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/app/widgets/ink_dropdown.dart';
import 'package:inkora/app/widgets/ink_screen_header.dart';
import 'package:inkora/app/widgets/ink_settings_section.dart';
import 'package:inkora/app/widgets/ink_surface.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/settings/data/ui_preferences_store.dart';
import 'package:inkora/features/settings/presentation/library_display_settings.dart';
import 'package:inkora/features/settings/presentation/servers_screen.dart';
import 'package:inkora/features/settings/presentation/settings_sections.dart';
import 'package:inkora/reader/domain/gesture_zones.dart';
import 'package:inkora/reader/presentation/reader_settings_scope_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

void _phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<UiHarness> _open(
  WidgetTester tester,
  String path, {
  double textScale = 1,
}) async {
  final harness = await UiHarness.create(tester);
  addTearDown(() => harness.close(tester));
  await harness.mount(tester, textScale: textScale);
  harness.container.read(routerProvider).go(path);
  await tester.pumpAndSettle();
  return harness;
}

void main() {
  group('reading editors scroll beneath the floating header', () {
    for (final path in ['/settings/quality', '/settings/reading-defaults']) {
      testWidgets('$path starts right below the header', (tester) async {
        _phone(tester);
        final harness = await _open(tester, path);
        final header = tester.getBottomLeft(find.byType(InkScreenHeader)).dy;
        final scope = find.byType(ReaderSettingsScopeSelector);
        final first = tester.getTopLeft(
          scope.evaluate().isNotEmpty
              ? scope.first
              : find.byType(InkSettingsHeading).first,
        );
        // No second inset: the first heading sits a few dp under the bar,
        // not 100 dp lower.
        expect(first.dy - header, lessThan(32), reason: path);
        // The form is a scroll view that reaches the top of the screen, so
        // content scrolls under the faded header instead of being cut off.
        final scroll = find.descendant(
          of: find.byType(Scaffold).last,
          matching: find.byType(SingleChildScrollView),
        );
        expect(tester.getTopLeft(scroll.first).dy, lessThan(header));
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      });
    }
  });

  testWidgets('the floating settings header is fully opaque', (tester) async {
    _phone(tester);
    final harness = await _open(tester, '/settings/language');
    expect(
      find.descendant(
        of: find.byType(InkScreenHeader),
        matching: find.byType(InkOverlaySurface),
      ),
      findsNothing,
    );
    final surface = tester.widget<InkSurface>(
      find
          .descendant(
            of: find.byType(InkScreenHeader),
            matching: find.byType(InkSurface),
          )
          .first,
    );
    expect(surface.opacity, 1);
    await harness.close(tester);
  });

  testWidgets('index group titles share the content edge of pages', (
    tester,
  ) async {
    _phone(tester);
    final harness = await _open(tester, '/settings');
    final index = tester
        .getTopLeft(find.byKey(const ValueKey('settings-group-account')))
        .dx;
    expect(index, InkoraLayout.settingsPageInset);
    harness.container.read(routerProvider).go('/settings/quality');
    await tester.pumpAndSettle();
    final page = tester.getTopLeft(find.byType(InkSettingsHeading).first).dx;
    expect(page, InkoraLayout.settingsPageInset);
    await harness.close(tester);
  });

  group('Servers', () {
    testWidgets('marks the active server and shows the sign-in method', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/servers');
      final account = harness.container
          .read(sessionProvider)
          .session!
          .accountId;
      expect(find.byKey(ValueKey('active-server-$account')), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      // The fixture signs in with an API key: the method precedes the e-mail.
      expect(find.text('API key · reader@example.test'), findsOneWidget);
      // Distinct icons: edit is not a gear, libraries is not "Add server".
      expect(find.byIcon(InkIcons.gearSix), findsNothing);
      final add = find.descendant(
        of: find.byKey(const Key('add-server')),
        matching: find.byIcon(InkIcons.plus),
      );
      expect(add, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('add-server')),
          matching: find.byIcon(InkIcons.books),
        ),
        findsNothing,
      );
      await harness.close(tester);
    });

    testWidgets('tapping the active server stays in Settings and explains', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/servers');
      final account = harness.container
          .read(sessionProvider)
          .session!
          .accountId;
      await tester.tap(find.byKey(ValueKey(account)));
      await tester.pumpAndSettle();
      expect(find.byType(ServersScreen), findsOneWidget);
      expect(find.text('This connection is already active.'), findsOneWidget);
      await harness.close(tester);
    });

    testWidgets('dialogs fit their form and edit explains itself', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/servers');
      await tester.tap(find.byKey(const Key('add-server')));
      await tester.pumpAndSettle();
      Finder form() => find.descendant(
        of: find.byType(Dialog),
        matching: find.byType(SingleChildScrollView),
      );
      final addHeight = tester.getSize(form()).height;
      // The dialog follows its content: choosing the account method adds a
      // field and makes it taller (a fixed 72 % box would not change).
      await tester.tap(find.text('Username / email'));
      await tester.pumpAndSettle();
      expect(tester.getSize(form()).height, greaterThan(addHeight));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit connection'));
      await tester.pumpAndSettle();
      expect(
        find.text('Update the connection details of this server.'),
        findsOneWidget,
      );
      expect(
        find.text('Connect your Komga server to start reading.'),
        findsNothing,
      );
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      await harness.close(tester);
    });
  });

  group('Reading', () {
    testWidgets('starts with the global defaults row', (tester) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/reading');
      expect(find.text('Default for all libraries'), findsOneWidget);
      expect(find.text('Uses app defaults'), findsWidgets);
      expect(find.text('Global defaults'), findsNothing);
      final row = tester.getTopLeft(
        find.byKey(const Key('library-defaults-global')),
      );
      final library = tester.getTopLeft(find.text('Manga shelf'));
      expect(row.dy, lessThan(library.dy));
      await harness.close(tester);
    });

    testWidgets('a library profile explains what Apply to all does', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(
        tester,
        '/settings/library-defaults/library-a',
      );
      final apply = find.byKey(const Key('apply-library-defaults'));
      await tester.scrollUntilVisible(
        apply,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(
        find.descendant(
          of: apply,
          matching: find.text('Apply to all series and books in this library'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('apply-library-help')), findsOneWidget);
      await harness.close(tester);
    });
  });

  group('Quality', () {
    testWidgets('helper text belongs to Image scaling; Webtoon is named', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/quality');
      final field = find.byKey(const Key('reader-choice-quality-all-sampling'));
      final help = find.textContaining('High quality uses the rendering');
      expect(help, findsOneWidget);
      // The note sits directly under the scaling field, before the filter.
      final filter = find.byKey(const Key('reader-choice-quality-all-filter'));
      expect(
        tester.getTopLeft(help).dy,
        greaterThan(tester.getBottomLeft(field).dy),
      );
      expect(
        (tester.getTopLeft(help).dy - tester.getBottomLeft(field).dy).abs(),
        lessThan(24),
      );
      expect(
        tester.getTopLeft(filter).dy,
        greaterThan(tester.getTopLeft(help).dy),
      );
      expect(find.text('Preloading'), findsNothing);
      expect(find.text('Deepen blacks'), findsOneWidget);
      expect(
        find.text('Makes dark areas of pages darker and richer.'),
        findsOneWidget,
      );
      await harness.close(tester);
    });
  });

  group('Library display', () {
    testWidgets('uses segments and disables cover counts for the list', (
      tester,
    ) async {
      _phone(tester, const Size(390, 1400));
      final harness = await _open(tester, '/settings/library-display');
      expect(find.byType(LibraryDisplaySettings), findsOneWidget);
      expect(find.byType(SegmentedButton<bool>), findsOneWidget);
      expect(find.byType(SegmentedButton<int>), findsNWidgets(2));
      expect(
        find.text('Covers per row apply to the grid layout only.'),
        findsNothing,
      );
      SegmentedButton<int> portrait() => tester.widget<SegmentedButton<int>>(
        find.descendant(
          of: find.byKey(const Key('home-portrait-columns')),
          matching: find.byType(SegmentedButton<int>),
        ),
      );
      expect(portrait().onSelectionChanged, isNotNull);
      await tester.tap(find.text('Show list'));
      await tester.pumpAndSettle();
      expect(portrait().onSelectionChanged, isNull);
      expect(
        find.text('Covers per row apply to the grid layout only.'),
        findsOneWidget,
      );
      final saved = (await tester.runAsync(
        () => UiPreferencesStore(harness.database).watch().first,
      ))!;
      expect(saved.catalogueListView, isTrue);
      // The info-card editors moved here, without the "cell" jargon.
      expect(find.text('Series page'), findsOneWidget);
      expect(find.text('Book page'), findsOneWidget);
      expect(find.textContaining('cell'), findsNothing);
      await harness.close(tester);
    });

    testWidgets('Appearance keeps only the themes', (tester) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/appearance');
      expect(find.byKey(const Key('catalogue-layout')), findsNothing);
      expect(find.text('Series page'), findsNothing);
      expect(find.byKey(const Key('follow-system-theme')), findsOneWidget);
      await harness.close(tester);
    });
  });

  group('Polish', () {
    testWidgets(
      'language field is labelled and has an explicit system option',
      (tester) async {
        _phone(tester);
        final harness = await _open(tester, '/settings/language');
        expect(find.text('App language'), findsOneWidget);
        await tester.tap(find.byKey(const Key('app-language')));
        await tester.pumpAndSettle();
        expect(find.text('System default'), findsOneWidget);
        await harness.close(tester);
      },
    );

    testWidgets('accessibility drops the non-actionable note', (tester) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/accessibility');
      expect(find.textContaining('Navigation uses labels'), findsNothing);
      expect(
        find.text('Disable theme, navigation and page turn animations.'),
        findsOneWidget,
      );
      await harness.close(tester);
    });

    testWidgets(
      'diagnostics clear button is destructive and icons are distinct',
      (tester) async {
        _phone(tester, const Size(390, 1400));
        final harness = await _open(tester, '/settings/diagnostics');
        final clear = tester.widget<OutlinedButton>(
          find.byKey(const Key('diagnostics-clear')),
        );
        final scheme = Theme.of(
          tester.element(find.byKey(const Key('diagnostics-clear'))),
        ).colorScheme;
        expect(clear.style!.foregroundColor!.resolve({}), scheme.error);
        // Share log is not the Websites icon; export is not the menu icon.
        expect(
          find.descendant(
            of: find.byKey(const Key('diagnostics-share')),
            matching: find.byIcon(InkIcons.shareNetwork),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('diagnostics-export')),
            matching: find.byIcon(InkIcons.arrowsDownUp),
          ),
          findsNothing,
        );
        await harness.close(tester);
      },
    );

    testWidgets('Export to file does not reuse the Import / export icon', (
      tester,
    ) async {
      _phone(tester);
      final harness = await _open(tester, '/settings/transfer');
      final export = find.ancestor(
        of: find.text('Export to file'),
        matching: find.byType(OutlinedButton),
      );
      expect(
        find.descendant(
          of: export,
          matching: find.byIcon(InkIcons.arrowsDownUp),
        ),
        findsNothing,
      );
      await harness.close(tester);
    });

    test('every section icon is distinct from the others', () {
      expect(
        settingsSections.map((s) => s.icon).toSet(),
        hasLength(settingsSections.length),
      );
      expect(
        settingsSections
            .where((s) => s.group == SettingsGroup.data)
            .map((s) => s.id),
        ['downloads', 'transfer', 'diagnostics'],
      );
      expect(
        settingsSections
            .where((s) => s.group == SettingsGroup.appearance)
            .map((s) => s.id),
        ['appearance', 'library-display', 'language', 'accessibility'],
      );
      // Quality and Language describe themselves precisely.
      final strings = AppStrings('en');
      expect(
        strings.text(
          settingsSections.firstWhere((s) => s.id == 'quality').description,
        ),
        'Scaling, filters, sharpening, preloading',
      );
      expect(
        settingsSections.firstWhere((s) => s.id == 'language').description,
        'App language',
      );
    });
  });

  testWidgets('each gesture mode explains itself', (tester) async {
    _phone(tester);
    final harness = await _open(tester, '/settings/gestures');
    final help = find.byKey(const Key('gesture-preset-help'));
    expect(help, findsOneWidget);
    final balanced = tester.widget<LText>(help).source;
    expect(balanced, contains('Narrow side bands'));
    await tester.tap(find.byType(InkDropdown<GesturePreset>));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('gesture-preset-fullPage')).last,
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<LText>(help).source,
      contains('across the whole page'),
    );
    // Closing the tree starts the navigation-retention timer; let it finish.
    await harness.close(tester);
    await tester.pump(const Duration(minutes: 3));
  });
}
