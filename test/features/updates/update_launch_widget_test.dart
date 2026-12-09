import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/features/updates/application/update_controller.dart';
import 'package:inkora/features/updates/data/apk_installer.dart';
import 'package:inkora/features/updates/data/github_updater.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

class _Updater extends GithubUpdater {
  _Updater(this.release);
  final AppRelease? release;
  var checks = 0;
  @override
  Future<AppRelease?> latest() async {
    checks++;
    return release;
  }
}

class _Installer extends ApkInstaller {
  @override
  Future<bool> install(File file) async => true;
}

final _newer = AppRelease(
  version: '2026.50.6',
  notes: '### Added\n\n- A new thing',
  apkName: 'dev.inkora.inkora_2026500006.apk',
  apkUrl: Uri.parse(
    'https://github.com/simon-verbois/inkora/releases/download/2026.50.6/a.apk',
  ),
  size: 1,
  sha256: 'ab',
);

Future<(UiHarness, _Updater)> _mount(
  WidgetTester tester, {
  required bool github,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final updater = _Updater(_newer);
  final harness = await UiHarness.create(
    tester,
    resumeEntries: const [],
    overrides: [
      githubUpdatesProvider.overrideWithValue(github),
      githubUpdaterProvider.overrideWithValue(updater),
      apkInstallerProvider.overrideWithValue(_Installer()),
      installedVersionProvider.overrideWith((ref) async => '2026.50.5'),
    ],
  );
  await harness.mount(tester);
  return (harness, updater);
}

void main() {
  testWidgets('the GitHub build offers a newer release at launch, once', (
    tester,
  ) async {
    final (harness, updater) = await _mount(tester, github: true);
    expect(find.text('Update available'), findsOneWidget);
    expect(updater.checks, 1);
    expect(
      find.text(
        'Inkora 2026.50.6 is available. You are using 2026.50.5. You can also find it later in About.',
      ),
      findsOneWidget,
    );
    // Later closes the dialog without going anywhere, and nothing asks again.
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsNothing);
    harness.container.read(routerProvider).go('/downloads');
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsNothing);
    expect(updater.checks, 1);
    await harness.close(tester);
  });

  testWidgets('Update opens About, which holds the download', (tester) async {
    final (harness, _) = await _mount(tester, github: true);
    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('about-updates')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('update-install')));
    expect(find.text('Download and install'), findsOneWidget);
    expect(find.text('A new thing'), findsOneWidget);
    await harness.close(tester);
  });

  testWidgets('any other build never checks, asks or shows the section', (
    tester,
  ) async {
    final (harness, updater) = await _mount(tester, github: false);
    expect(find.text('Update available'), findsNothing);
    expect(updater.checks, 0);
    harness.container.read(routerProvider).go('/about');
    await tester.pumpAndSettle();
    expect(find.text('Open-source licenses'), findsOneWidget);
    expect(find.byKey(const Key('about-updates')), findsNothing);
    expect(find.text('Check for updates'), findsNothing);
    expect(updater.checks, 0);
    await harness.close(tester);
  });
}
