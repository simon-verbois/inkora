import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/router.dart';
import 'package:inkora/core/diagnostics/diagnostic_log.dart';
import 'package:inkora/core/diagnostics/diagnostic_redactor.dart';
import 'package:inkora/features/settings/domain/ui_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/ui_harness.dart';

void main() {
  late DiagnosticLog previous;
  late DiagnosticLog log;

  // Widget tests run on a fake clock, where file and isolate work never
  // completes. The memory-only log exercises the same panel code; persistence
  // and rotation are covered by the unit tests of the log itself.
  setUp(() {
    previous = DiagnosticLog.shared;
    log = DiagnosticLog(redactor: DiagnosticRedactor());
    DiagnosticLog.shared = log;
  });
  tearDown(() => DiagnosticLog.shared = previous);

  Future<UiHarness> open(
    WidgetTester tester, {
    String language = 'en',
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final harness = await UiHarness.create(
      tester,
      preferences: UiPreferences(locale: language),
    );
    addTearDown(() => harness.close(tester));
    await harness.mount(tester, textScale: scale);
    harness.container.read(routerProvider).go('/settings/diagnostics');
    await tester.pumpAndSettle();
    return harness;
  }

  for (final language in languageNames.keys) {
    testWidgets(
      '$language shows every diagnostics control at 320 dp and 200% text',
      (tester) async {
        final strings = AppStrings(language);
        log.info('download', 'job_started', fields: {'book': 'B1'});
        final harness = await open(
          tester,
          language: language,
          size: const Size(320, 640),
          scale: 2,
        );
        for (final key in const [
          'diagnostics-record',
          'diagnostics-titles',
          'diagnostics-share',
          'diagnostics-export',
          'diagnostics-copy',
        ]) {
          await tester.ensureVisible(find.byKey(Key(key)));
          await tester.pumpAndSettle();
          expect(
            find.byKey(Key(key)).hitTestable(),
            findsOneWidget,
            reason: key,
          );
        }
        expect(find.text(strings.text('Export log to file')), findsOneWidget);
        expect(find.text(strings.text('Share log')), findsOneWidget);
        expect(tester.takeException(), isNull);
        await harness.close(tester);
      },
    );
  }

  testWidgets('the switch stops recording', (tester) async {
    final harness = await open(tester);
    expect(log.enabled, isTrue);
    await tester.tap(find.byKey(const Key('diagnostics-record')));
    await tester.pumpAndSettle();
    expect(log.enabled, isFalse);
    log.info('app', 'ignored');
    expect(log.recentForTest.map((e) => e.event), isNot(contains('ignored')));
    await harness.close(tester);
  });

  testWidgets('clear asks first, then removes every event', (tester) async {
    log.info('app', 'one');
    final harness = await open(tester);
    expect(find.textContaining('Events: '), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('diagnostics-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('diagnostics-clear')));
    await tester.pumpAndSettle();
    expect(find.text('Clear the diagnostic log?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ink-confirm-cancel')));
    await tester.pumpAndSettle();
    expect(await log.entries(), isNotEmpty);
    await tester.tap(find.byKey(const Key('diagnostics-clear')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ink-confirm-accept')));
    await tester.pumpAndSettle();
    expect(find.text('Diagnostic log cleared.'), findsOneWidget);
    expect(find.text('No events recorded yet.'), findsOneWidget);
    expect(await log.entries(), isEmpty);
    await harness.close(tester);
  });

  testWidgets('copy puts the redacted report on the clipboard', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    log.redactor.learn('hunter2hunter2', 'redacted');
    log.warning(
      'network',
      'request_failed',
      fields: {
        'detail': 'password=hunter2hunter2 at https://komga.example.org/x',
      },
    );
    final harness = await open(tester);
    await tester.ensureVisible(find.byKey(const Key('diagnostics-copy')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('diagnostics-copy')));
    await tester.pumpAndSettle();
    expect(copied, isNotNull);
    expect(copied, contains('Inkora diagnostic report'));
    expect(copied, contains('network.request_failed'));
    expect(copied, isNot(contains('hunter2hunter2')));
    expect(copied, isNot(contains('komga.example.org')));
    expect(find.text('Diagnostic log copied.'), findsOneWidget);
    await harness.close(tester);
  });
}
