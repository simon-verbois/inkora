import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:inkora/features/updates/application/update_controller.dart';
import 'package:inkora/features/updates/data/apk_installer.dart';
import 'package:inkora/features/updates/data/github_updater.dart';
import 'package:material_ui/material_ui.dart';

import '../support/ui_harness.dart';

class _Updater extends GithubUpdater {
  _Updater(this.release);
  final AppRelease? release;
  final finish = Completer<void>();
  @override
  Future<AppRelease?> latest() async => release;
  @override
  Future<File> download(
    AppRelease release, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancel,
    text,
  }) async {
    onProgress?.call(42, 100);
    await finish.future;
    return File('/tmp/none.apk');
  }
}

class _Installer extends ApkInstaller {
  @override
  Future<bool> install(File file) async => true;
}

/// Host-rendered captures of the GitHub update flow (fictional release):
///
///   INKORA_CAPTURE_DIR=artifacts/updates flutter test --no-pub \
///     test/screenshots/update_capture_test.dart
///
/// Skipped unless INKORA_CAPTURE_DIR is set.
void main() {
  final directory = Platform.environment['INKORA_CAPTURE_DIR'];
  for (final appearance in [AppAppearance.inkora, AppAppearance.light]) {
    testWidgets(
      'capture the update flow in ${appearance.name}',
      skip: directory == null,
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.runAsync(() async {
          for (final (family, asset) in [
            ('LibreBaskerville', 'assets/fonts/LibreBaskerville.ttf'),
            ('PhosphorRegular', 'assets/icons/Phosphor-Regular.ttf'),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
          }
          final sdk = Platform.environment['FLUTTER_ROOT'];
          if (sdk != null) {
            final roboto =
                '$sdk/bin/cache/dart-sdk/bin/resources/devtools/assets/'
                'packages/devtools_app_shared/fonts/Roboto';
            final loader = FontLoader('Roboto');
            for (final weight in ['Regular', 'Medium', 'Bold']) {
              loader.addFont(
                File('$roboto/Roboto-$weight.ttf')
                    .readAsBytes()
                    .then((bytes) => ByteData.sublistView(bytes)),
              );
            }
            await loader.load();
          }
        });
        final updater = _Updater(
          AppRelease(
            version: '2026.50.6',
            notes: '### Added\n\n- A new reading mode for long strips.\n- Faster covers on slow connections.\n\n### Fixed\n\n- The download queue no longer stalls after a lost connection.',
            apkName: 'dev.inkora.inkora_2026500006.apk',
            apkUrl: Uri.parse(
              'https://github.com/simon-verbois/inkora/releases/download/2026.50.6/a.apk',
            ),
            size: 1,
            sha256: 'ab',
          ),
        );
        final harness = await UiHarness.create(
          tester,
          resumeEntries: const [],
          preferences: UiPreferences(appearance: appearance),
          overrides: [
            githubUpdatesProvider.overrideWithValue(true),
            githubUpdaterProvider.overrideWithValue(updater),
            apkInstallerProvider.overrideWithValue(_Installer()),
            installedVersionProvider.overrideWith((ref) async => '2026.50.5'),
          ],
        );
        const key = Key('update-capture');
        await harness.mount(tester, captureKey: key);
        Future<void> capture(String name) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(key),
          );
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            final output = File('$directory/${appearance.name}-$name.png');
            await output.parent.create(recursive: true);
            await output.writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }

        // The launch prompt, then About with the release and the download.
        await capture('1-launch-prompt');
        await tester.tap(find.text('Update'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).last, const Offset(0, -260));
        await capture('2-about-available');
        await tester.tap(find.byKey(const Key('update-install')));
        await tester.pump();
        await capture('3-downloading');
        updater.finish.complete();
        await tester.pumpAndSettle();
        await harness.close(tester);
      },
    );
  }
}
