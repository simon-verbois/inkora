import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/app/widgets/ink_filter_bar.dart';
import 'package:inkora/features/library/presentation/catalogue_screen.dart';
import 'package:inkora/features/settings/presentation/settings_workspace.dart';
import 'package:inkora/reader/data/reader_repository.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reader_settings_sheet.dart';
import 'package:inkora/reader/presentation/reader_viewport.dart';

import '../support/catalogue_fakes.dart';
import '../support/reader_fakes.dart';
import '../support/reader_widget_support.dart';
import '../support/ui_harness.dart';

void _window(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('closing catalogue search restores the trigger and tab order', (
    tester,
  ) async {
    final controller = TextEditingController();
    final before = FocusNode(debugLabel: 'before search');
    final after = FocusNode(debugLabel: 'after search');
    addTearDown(controller.dispose);
    addTearDown(before.dispose);
    addTearDown(after.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              TextButton(
                focusNode: before,
                onPressed: () {},
                child: const Text('Before'),
              ),
              InkSearchField(
                controller: controller,
                hint: 'Search',
                onChanged: (_) {},
                onClear: controller.clear,
              ),
              TextButton(
                focusNode: after,
                onPressed: () {},
                child: const Text('After'),
              ),
            ],
          ),
        ),
      ),
    );
    final search = find.byKey(const Key('open-search'));
    before.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<IconButton>()
          ?.key,
      const Key('open-search'),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byType(TextField))
          .focusNode!
          .hasPrimaryFocus,
      isTrue,
    );
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(search, findsOneWidget);
    expect(
      tester.widget<IconButton>(search).focusNode!.hasPrimaryFocus,
      isTrue,
    );
    expect(tester.testTextInput.isVisible, isFalse);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(after.hasPrimaryFocus, isTrue);
  });

  testWidgets(
    'wide Settings search excludes hidden controls and restores trigger focus',
    (tester) async {
      _window(tester, const Size(1280, 800));
      final harness = await UiHarness.create(tester, resumeEntries: const []);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();
      final trigger = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == 'Search settings',
      );
      tester.widget<IconButton>(trigger).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('settings-sidebar-search'));
      expect(
        tester.widget<TextField>(field).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      final back = find.byKey(
        const Key('settings-sidebar-back'),
        skipOffstage: false,
      );
      final heading = tester
          .element(back)
          .findAncestorWidgetOfExactType<ExcludeFocus>();
      expect(heading, isNotNull);
      final scope = FocusScope.of(
        tester.element(find.byType(SettingsWorkspace)),
      );
      expect(
        scope.traversalDescendants.any(
          (node) =>
              node.context?.findAncestorWidgetOfExactType<ExcludeFocus>() ==
              heading,
        ),
        isFalse,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<IconButton>()
            ?.tooltip,
        'Close',
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.widget<IconButton>(trigger).focusNode!.hasPrimaryFocus,
        isTrue,
      );
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pump();
      expect(
        FocusManager.instance.primaryFocus!.context!
            .findAncestorWidgetOfExactType<IconButton>()
            ?.key,
        const Key('settings-sidebar-back'),
      );
      await harness.close(tester);
    },
  );

  testWidgets(
    'compact Settings skips the wide menu and retains the editor across resize',
    (tester) async {
      _window(tester, const Size(390, 844));
      final harness = await UiHarness.create(tester, resumeEntries: const []);
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      harness.container.read(routerProvider).go('/settings');
      await tester.pumpAndSettle();
      const key = ValueKey('settings-category-appearance');
      expect(find.byKey(key), findsNothing);
      expect(find.byKey(key, skipOffstage: false), findsNothing);
      expect(
        find.byKey(const ValueKey('settings-entry-appearance')),
        findsOneWidget,
      );
      final router = harness.container.read(routerProvider);
      router.go('/settings/quality');
      await tester.pumpAndSettle();
      final editor = tester.state(find.byType(ReaderSettingsSheet));
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(find.byKey(key), findsOneWidget);
      expect(tester.state(find.byType(ReaderSettingsSheet)), same(editor));
      final trigger = find.byTooltip('Search settings');
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('settings-sidebar-search'));
      await tester.enterText(search, 'Quality');
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.byKey(key, skipOffstage: false), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(tester.state(find.byType(ReaderSettingsSheet)), same(editor));
      tester.view.physicalSize = const Size(1280, 800);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(search).controller!.text, 'Quality');
      expect(tester.testTextInput.isVisible, isFalse);
      await harness.close(tester);
    },
  );

  testWidgets(
    'changing catalogue route inputs updates results in the retained page',
    (tester) async {
      _window(tester, const Size(800, 800));
      final harness = await UiHarness.create(
        tester,
        resumeEntries: const [],
        catalogue: [
          series('Apollo', library: 'library-a', genres: const ['Fantasy']),
          series('Zeus', library: 'library-a', genres: const ['Mythology']),
        ],
      );
      addTearDown(() => harness.close(tester));
      await harness.mount(tester);
      final router = harness.container.read(routerProvider);
      final catalogue = find.byType(CatalogueScreen).last;
      router.go('/catalogue/series?sort=title');
      await tester.pumpAndSettle();
      final state = tester.state(catalogue);
      expect(find.text('Apollo'), findsOneWidget);
      expect(find.text('Zeus'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Apollo')).dx,
        lessThan(tester.getTopLeft(find.text('Zeus')).dx),
      );
      router.go('/catalogue/series?sort=titleDescending');
      await tester.pumpAndSettle();
      expect(tester.state(catalogue), same(state));
      expect(
        tester.widget<CatalogueScreen>(catalogue).initialSort?.name,
        'titleDescending',
      );
      expect(
        tester.getTopLeft(find.text('Apollo')).dx,
        greaterThan(tester.getTopLeft(find.text('Zeus')).dx),
      );
      await tester.tap(find.byKey(const Key('open-search')));
      await tester.pumpAndSettle();
      final search = find.byKey(const Key('expanded-search'));
      await tester.enterText(search, 'Zeus');
      router.go('/catalogue/series?genre=Fantasy');
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(tester.state(catalogue), same(state));
      expect(find.text('Apollo'), findsOneWidget);
      expect(find.text('Zeus'), findsNothing);
      expect(tester.widget<TextField>(search).controller!.text, isEmpty);
      router.go('/catalogue/series?genre=Mythology');
      await tester.pumpAndSettle();
      expect(find.text('Zeus'), findsOneWidget);
      expect(find.text('Apollo'), findsNothing);
      await harness.close(tester);
    },
  );

  testWidgets(
    'Space is owned by the focused raster reader control or page surface',
    (tester) async {
      final action = FocusNode();
      addTearDown(action.dispose);
      var activated = 0;
      var toggled = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderViewport(
              reader: OpenReader(
                readerManifest(),
                FixturePageSource(),
                ReaderLocator(0),
              ),
              settings: const ReadingSettings(layout: ReadingLayout.single),
              saveLocator: (_) async {},
              onToggleControls: () => toggled++,
              controlsActions: TextButton(
                focusNode: action,
                onPressed: () => activated++,
                child: const Text('Toolbar action'),
              ),
            ),
          ),
        ),
      );
      await settleReaderImages(tester);
      final surface = FocusManager.instance.primaryFocus!;
      action.requestFocus();
      await tester.pump();
      expect(action.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(activated, 1);
      expect(toggled, 0);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      expect(toggled, 1);
      surface.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pump();
      expect(activated, 1);
      expect(toggled, 2);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
