import 'dart:io';

import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/release_information.dart';
import 'package:inkora/app/theme/inkora_theme.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/connection/application/session_controller.dart';
import 'package:inkora/features/settings/presentation/about_content.dart';
import 'package:inkora/features/updates/application/update_controller.dart';
import 'package:inkora/features/updates/data/apk_downloader.dart';
import 'package:inkora/features/updates/data/apk_installer.dart';
import 'package:inkora/features/updates/data/github_updater.dart';
import 'package:inkora/features/updates/data/update_preferences_store.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/localized_app.dart';

AppRelease _release(String version) => AppRelease(
  version: version,
  notes: '### Added\n\n- A new thing',
  apkName: 'dev.inkora.inkora_1.apk',
  apkUrl: Uri.parse('https://github.com/x/y/releases/download/a/b.apk'),
  size: 1,
  sha256: 'ab',
);

class _Updater extends GithubUpdater {
  _Updater(this.result, {this.fail = false});
  final AppRelease? result;
  final bool fail;
  Exception? downloadError;
  var checks = 0, downloads = 0;
  @override
  Future<AppRelease?> latest() async {
    checks++;
    if (fail) throw const UpdateException('network');
    return result;
  }

  @override
  Future<File> download(
    AppRelease release, {
    void Function(int received, int total)? onProgress,
    cancel,
    text,
  }) async {
    downloads++;
    if (downloadError case final error?) throw error;
    onProgress?.call(1, 2);
    return File('/tmp/${release.apkName}');
  }
}

class _Downloader implements ApkDownloader {
  _Downloader(this.active);
  final String? active;
  @override
  Future<String?> activeVersion() async => active;
  @override
  Future<void> download({
    required Uri url,
    required File target,
    required String sha256,
    required String version,
    required int size,
    required UpdateNotificationText text,
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
  }) async {}
}

class _Installer extends ApkInstaller {
  _Installer({this.outcome = true, this.fail = false});
  final bool outcome, fail;
  var installs = 0;
  @override
  Future<bool> install(File file) async {
    installs++;
    if (fail) throw PlatformException(code: 'install_failed');
    return outcome;
  }
}

ProviderContainer _container({
  bool enabled = true,
  required _Updater updater,
  _Installer? installer,
  String current = '2026.50.5',
  Future<String> Function()? readVersion,
  AppDatabase? database,
  ApkDownloader? downloader,
}) {
  final container = ProviderContainer(
    overrides: [
      githubUpdatesProvider.overrideWithValue(enabled),
      githubUpdaterProvider.overrideWithValue(updater),
      apkInstallerProvider.overrideWithValue(installer ?? _Installer()),
      apkDownloaderProvider.overrideWithValue(downloader),
      installedVersionProvider.overrideWith(
        (ref) async => readVersion == null ? current : await readVersion(),
      ),
      databaseProvider.overrideWithValue(
        Future.value(database ?? AppDatabase(NativeDatabase.memory())),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  group('check', () {
    test('offers only a release newer than the installed version', () async {
      final newer = _container(updater: _Updater(_release('2026.50.6')));
      final controller = newer.read(updateControllerProvider.notifier);
      expect((await controller.check())?.version, '2026.50.6');
      expect(newer.read(updateControllerProvider).stage, UpdateStage.available);
      expect(newer.read(updateControllerProvider).hasUpdate, isTrue);

      for (final version in ['2026.50.5', '2026.49.20']) {
        final same = _container(updater: _Updater(_release(version)));
        expect(
          await same.read(updateControllerProvider.notifier).check(),
          isNull,
        );
        expect(same.read(updateControllerProvider).stage, UpdateStage.upToDate);
      }
    });

    test('a failed check shows an error, but not when it is quiet', () async {
      final loud = _container(updater: _Updater(null, fail: true));
      await loud.read(updateControllerProvider.notifier).check();
      expect(loud.read(updateControllerProvider).stage, UpdateStage.failed);
      expect(
        loud.read(updateControllerProvider).problem,
        UpdateProblem.network,
      );

      final quiet = _container(updater: _Updater(null, fail: true));
      await quiet.read(updateControllerProvider.notifier).check(quiet: true);
      expect(quiet.read(updateControllerProvider).stage, UpdateStage.idle);
    });

    test('a local version error allows a new check', () async {
      final updater = _Updater(_release('2026.50.6'));
      var attempts = 0;
      final container = _container(
        updater: updater,
        readVersion: () async {
          if (++attempts == 1) {
            throw const FormatException('unreadable version');
          }
          return '2026.50.5';
        },
      );
      final controller = container.read(updateControllerProvider.notifier);
      expect(await controller.check(), isNull);
      final failed = container.read(updateControllerProvider);
      expect(failed.stage, UpdateStage.failed);
      expect(failed.problem, UpdateProblem.version);
      expect(updater.checks, 0);
      expect((await controller.check())?.version, '2026.50.6');
      expect(
        container.read(updateControllerProvider).stage,
        UpdateStage.available,
      );
    });

    test('does nothing in a build that is not the GitHub one', () async {
      final updater = _Updater(_release('2026.50.6'));
      final container = _container(enabled: false, updater: updater);
      expect(
        await container.read(updateControllerProvider.notifier).check(),
        isNull,
      );
      expect(await findReleaseToOffer(container), isNull);
      expect(updater.checks, 0);
      expect(container.read(updateControllerProvider).stage, UpdateStage.idle);
    });
  });

  group('install', () {
    Future<ProviderContainer> available(_Installer installer) async {
      final container = _container(
        updater: _Updater(_release('2026.50.6')),
        installer: installer,
      );
      await container.read(updateControllerProvider.notifier).check();
      return container;
    }

    test('downloads, then hands the file to the system installer', () async {
      final installer = _Installer();
      final container = await available(installer);
      await container.read(updateControllerProvider.notifier).install();
      expect(installer.installs, 1);
      expect(
        container.read(updateControllerProvider).stage,
        UpdateStage.available,
      );
    });

    test('asks to allow installs when Android has not yet', () async {
      final container = await available(_Installer(outcome: false));
      await container.read(updateControllerProvider.notifier).install();
      expect(
        container.read(updateControllerProvider).stage,
        UpdateStage.needsPermission,
      );
    });

    test('reports an install that could not start', () async {
      final container = await available(_Installer(fail: true));
      await container.read(updateControllerProvider.notifier).install();
      final state = container.read(updateControllerProvider);
      expect(state.stage, UpdateStage.failed);
      expect(state.problem, UpdateProblem.install);
      expect(state.hasUpdate, isTrue);
    });

    test(
      'a cache failure leaves the selected release ready for retry',
      () async {
        final updater = _Updater(_release('2026.50.6'))
          ..downloadError = const FileSystemException('unwritable cache');
        final installer = _Installer();
        final container = _container(updater: updater, installer: installer);
        final controller = container.read(updateControllerProvider.notifier);
        await controller.check();
        await controller.install();
        final failed = container.read(updateControllerProvider);
        expect(failed.stage, UpdateStage.failed);
        expect(failed.problem, UpdateProblem.download);
        expect(failed.hasUpdate, isTrue);
        expect(installer.installs, 0);
        updater.downloadError = null;
        await controller.install();
        expect(installer.installs, 1);
        expect(
          container.read(updateControllerProvider).stage,
          UpdateStage.available,
        );
      },
    );
  });

  group('a download the service kept running', () {
    test('is picked up again when the app comes back', () async {
      final updater = _Updater(_release('2026.50.6'));
      final installer = _Installer();
      final container = _container(
        updater: updater,
        installer: installer,
        downloader: _Downloader('2026.50.6'),
      );
      container.listen(updateControllerProvider, (_, _) {});
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(updater.downloads, 1);
      expect(installer.installs, 1);
    });

    test('is left alone when it is another version, or none', () async {
      for (final active in ['2026.50.7', null]) {
        final updater = _Updater(_release('2026.50.6'));
        final container = _container(
          updater: updater,
          downloader: _Downloader(active),
        );
        container.listen(updateControllerProvider, (_, _) {});
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(updater.downloads, 0, reason: '$active');
      }
    });
  });

  group('launch', () {
    test('offers each version once and respects the setting', () async {
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      Future<AppRelease?> launch({bool off = false}) async {
        final container = _container(
          updater: _Updater(_release('2026.50.6')),
          database: database,
        );
        if (off) {
          final store = await container.read(updatePreferencesStoreProvider);
          await store.update((p) => p.copyWith(checkAtLaunch: false));
        }
        return findReleaseToOffer(container);
      }

      expect((await launch())?.version, '2026.50.6');
      expect(await launch(), isNull, reason: 'already offered');

      final other = AppDatabase(NativeDatabase.memory());
      addTearDown(other.close);
      final updater = _Updater(_release('2026.50.6'));
      final container = _container(updater: updater, database: other);
      final store = await container.read(updatePreferencesStoreProvider);
      await store.update((p) => p.copyWith(checkAtLaunch: false));
      expect(await findReleaseToOffer(container), isNull);
      expect(updater.checks, 0);
    });

    test('runs at most once per launch', () async {
      final updater = _Updater(null);
      final container = _container(updater: updater);
      final ref = container;
      await findReleaseToOffer(ref);
      await findReleaseToOffer(ref);
      expect(updater.checks, 1);
    });
  });

  group('About', () {
    Future<void> mount(
      WidgetTester tester, {
      required bool enabled,
      AppRelease? release,
    }) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final database = AppDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            githubUpdatesProvider.overrideWithValue(enabled),
            githubUpdaterProvider.overrideWithValue(_Updater(release)),
            apkInstallerProvider.overrideWithValue(_Installer()),
            installedVersionProvider.overrideWith((ref) async => '2026.50.5'),
            releaseInformationProvider.overrideWith(
              (ref) async => const ReleaseInformation('2026.50.5', []),
            ),
            databaseProvider.overrideWithValue(Future.value(database)),
            // A live drift stream never lets pumpAndSettle finish.
            updatePreferencesProvider.overrideWith(
              (ref) => Stream.value(const UpdatePreferences()),
            ),
          ],
          child: localizedApp(
            theme: InkoraTheme.dark(),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: AboutContent(),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('is absent from any other build', (tester) async {
      await mount(tester, enabled: false);
      expect(find.byKey(const Key('about-updates')), findsNothing);
      expect(find.text('Check for updates'), findsNothing);
    });

    testWidgets('checks on demand and offers the newer release', (
      tester,
    ) async {
      await mount(tester, enabled: true, release: _release('2026.50.6'));
      final updates = find.byKey(const Key('about-updates'));
      expect(find.byKey(const Key('update-check-at-launch')), findsNothing);
      await tester.tap(updates);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('update-check-at-launch')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('update-check')));
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(
        find.text('Version 2026.50.6 is available, you are using 2026.50.5.'),
        findsOneWidget,
      );
      expect(find.text('A new thing'), findsOneWidget);
      expect(find.byKey(const Key('update-install')), findsOneWidget);
    });

    testWidgets('says when Inkora is up to date', (tester) async {
      await mount(tester, enabled: true, release: _release('2026.50.5'));
      expect(find.textContaining('2026.50.5'), findsOneWidget);
      await tester.tap(find.byKey(const Key('about-updates')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('update-check')));
      await tester.tap(find.byKey(const Key('update-check')));
      await tester.pumpAndSettle();
      expect(find.text('Up to date').hitTestable(), findsOneWidget);
      expect(find.textContaining('2026.50.5'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(find.text('Up to date'), findsOneWidget);
    });
  });
}
