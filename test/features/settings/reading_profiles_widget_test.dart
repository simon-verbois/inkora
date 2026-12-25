import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/reader/data/reader_store.dart';
import 'package:inkora/reader/domain/reading_profiles.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/onboarding_visuals.dart';
import '../../support/polling.dart';
import '../../support/ui_harness.dart';

void main() {
  late UiHarness harness;

  Future<ReaderStore> openStore(WidgetTester tester) async {
    final account = harness.repository.store.accountId;
    return ReaderStore(harness.database, account);
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.scrollUntilVisible(
      target,
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView).last,
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester, {
    Future<void> Function(ReaderStore store)? seed,
  }) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    harness = await UiHarness.create(tester);
    addTearDown(() => harness.close(tester));
    if (seed != null) {
      await tester.runAsync(
        () => seed(
          ReaderStore(harness.database, harness.repository.store.accountId),
        ),
      );
    }
    await harness.mount(tester);
    final router = harness.container.read(routerProvider);
    router.go('/settings/reading');
    await tester.pumpAndSettle();
  }

  testWidgets('lists the built-in profiles with their settings', (
    tester,
  ) async {
    await open(tester);
    await reveal(tester, find.byKey(const Key('reading-profile-new')));
    for (final profile in ReadingProfile.builtInProfiles) {
      expect(
        find.byKey(ValueKey('reading-profile-${profile.id}')),
        findsOneWidget,
      );
    }
    expect(find.textContaining('Built-in'), findsNWidgets(4));
    expect(find.textContaining('Right to left'), findsOneWidget);
    expect(find.byKey(const Key('reading-profile-new')), findsOneWidget);
  });

  testWidgets('a built-in profile is read-only and can be duplicated', (
    tester,
  ) async {
    await open(tester);
    await reveal(
      tester,
      find.byKey(const ValueKey('reading-profile-builtin-manga')),
    );
    await tester.tap(
      find.byKey(const ValueKey('reading-profile-builtin-manga')),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reading-profile-delete')), findsNothing);
    expect(find.byKey(const Key('reading-profile-rename')), findsNothing);
    expect(find.byKey(const Key('reading-profile-summary')), findsOneWidget);
    await tester.tap(find.byKey(const Key('reading-profile-duplicate')));
    await tester.pumpAndSettle();
    final store = await openStore(tester);
    final profiles = (await tester.runAsync(
      () => store.customProfiles().first,
    ))!;
    expect(profiles.map((profile) => profile.name), ['Copy of Manga']);
    expect(profiles.single.mode, ReadingMode.manga);
    // The copy opens in the editor and can be renamed and deleted.
    expect(find.byKey(const Key('reading-profile-rename')), findsOneWidget);
    expect(find.byKey(const Key('reading-profile-delete')), findsOneWidget);
  });

  testWidgets('creates, renames, assigns and deletes a custom profile', (
    tester,
  ) async {
    await open(tester);
    await reveal(tester, find.byKey(const Key('reading-profile-new')));
    await tester.tap(find.byKey(const Key('reading-profile-new')));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget, reason: 'a popup');
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('reading-profile-create')))
          .onPressed,
      isNull,
      reason: 'a profile needs a name',
    );
    await tester.enterText(
      find.byKey(const Key('reading-profile-name')),
      'Night manga',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reading-profile-create')));
    await tester.pumpAndSettle();

    final store = await openStore(tester);
    Future<List<ReadingProfile>> profiles() async =>
        (await tester.runAsync(() => store.customProfiles().first))!;
    expect((await profiles()).map((p) => p.name), ['Night manga']);
    final id = (await profiles()).single.id;
    expect(find.byKey(const Key('reading-profile-rename')), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('reading-profile-rename')),
      'Night comics',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleAsync(tester, delay: const Duration(milliseconds: 50));
    expect((await profiles()).single.name, 'Night comics');

    // Back on the list the library can use it through its profile field.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manga shelf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library-profile')), findsOneWidget);
    expect(find.text('Reading mode'), findsNothing);
    await chooseLibraryProfile(tester, id);
    expect(
      (await tester.runAsync(
        () => store.overrides(SettingsScope.library, 'library-a'),
      ))!.profileId,
      id,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Night comics'), findsWidgets);

    await reveal(tester, find.byKey(ValueKey('reading-profile-$id')));
    await tester.tap(find.byKey(ValueKey('reading-profile-$id')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('reading-profile-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ink-confirm-accept')));
    await settleAsync(tester, delay: const Duration(milliseconds: 50));
    expect(await profiles(), isEmpty);
    expect(
      (await tester.runAsync(
        () => store.overrides(SettingsScope.library, 'library-a'),
      ))!.profileId,
      isNull,
    );
    expect(find.text('Uses app defaults'), findsWidgets);
  });

  testWidgets(
    'a profile edits image quality, and Webtoon memory only in Webtoon',
    (tester) async {
      await open(tester);
      Future<void> createFrom(String base, String name) async {
        await reveal(tester, find.byKey(const Key('reading-profile-new')));
        await tester.tap(find.byKey(const Key('reading-profile-new')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('reading-profile-name')),
          name,
        );
        await tester.tap(find.byKey(const Key('reading-profile-base')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('reading-profile-base-$base')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('reading-profile-create')));
        await tester.pumpAndSettle();
      }

      final quality = find.byKey(
        const ValueKey('reader-choice-quality-all-filter'),
      );
      final webtoon = find.byKey(const Key('webtoon-quality-estimate'));

      await createFrom('builtin-webtoon', 'Strip');
      await tester.scrollUntilVisible(
        quality,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(quality, findsOneWidget);
      await tester.scrollUntilVisible(
        webtoon,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(webtoon, findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      await createFrom('builtin-manga', 'Pages');
      await tester.scrollUntilVisible(
        quality,
        300,
        scrollable: find.byType(Scrollable).last,
      );
      expect(quality, findsOneWidget);
      expect(webtoon, findsNothing);
    },
  );

  testWidgets('settings made on a library show it as customised', (
    tester,
  ) async {
    await open(
      tester,
      seed: (store) async {
        await store.saveOverrides(
          SettingsScope.library,
          'library-a',
          const ReadingOverrides(profileId: 'builtin-webtoon', spacing: 10),
        );
      },
    );
    final store = await openStore(tester);
    await tester.pumpAndSettle();
    expect(find.text('Webtoon · Customised'), findsOneWidget);
    await tester.tap(find.text('Webtoon · Customised'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library-profile-reset')), findsOneWidget);
    await tester.tap(find.byKey(const Key('library-profile-reset')));
    await settleAsync(tester, delay: const Duration(milliseconds: 50));
    expect(find.byKey(const Key('library-profile-reset')), findsNothing);
    expect(
      (await tester.runAsync(
        () => store.overrides(SettingsScope.library, 'library-a'),
      ))!.spacing,
      isNull,
    );
  });
}
