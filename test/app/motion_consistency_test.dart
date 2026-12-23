import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/theme/inkora_motion.dart';
import 'package:material_ui/material_ui.dart';

/// Source guard: every transient surface and route uses the shared fast motion
/// (ADR-075), so a new dialog, menu or notification cannot silently bring back
/// a platform-default animation.
void main() {
  final sources = [
    for (final entity in Directory('lib').listSync(recursive: true))
      if (entity is File &&
          entity.path.endsWith('.dart') &&
          !entity.path.contains('/l10n/'))
        entity,
  ];

  /// Each call of [call] must pass [argument] within its argument list.
  void expectCallsPass(RegExp call, String argument) {
    final missing = <String>[];
    for (final file in sources) {
      final text = file.readAsStringSync();
      for (final match in call.allMatches(text)) {
        // The argument list is short; scan a bounded window after the call.
        final end = (match.end + 900).clamp(0, text.length);
        if (!text.substring(match.start, end).contains(argument)) {
          final line =
              '\n'.allMatches(text.substring(0, match.start)).length + 1;
          missing.add('${file.path}:$line');
        }
      }
    }
    expect(missing, isEmpty, reason: '${call.pattern} without $argument');
  }

  test('dialogs use the shared fast style', () {
    expectCallsPass(
      RegExp(r'showDialog<'),
      'animationStyle: InkoraMotion.fastStyle(context)',
    );
  });

  test('popup menus use the shared fast style', () {
    expectCallsPass(
      RegExp(r'PopupMenuButton<|showMenu<'),
      'popUpAnimationStyle: InkoraMotion.fastStyle(context)',
    );
  });

  test('notifications use the shared fast style', () {
    expectCallsPass(
      RegExp(r'\.showSnackBar\('),
      'snackBarAnimationStyle: InkoraMotion.fastStyle(context)',
    );
  });

  test('sheets use the shared sheet style', () {
    expectCallsPass(
      RegExp(r'showModalBottomSheet<'),
      'sheetAnimationStyle: InkoraMotion.sheetStyle(context)',
    );
  });

  test('no screen defines its own page transition', () {
    const allowed = {
      'lib/app/theme/inkora_page_transitions.dart',
      'lib/app/theme/inkora_theme.dart',
    };
    final offenders = [
      for (final file in sources)
        if (!allowed.contains(file.path) &&
            RegExp(
              r'PageRouteBuilder|CustomTransitionPage|CupertinoPageRoute|'
              r'CupertinoPageTransition|PageTransitionsBuilder|'
              r'FadeForwardsPageTransitionsBuilder|ZoomPageTransitionsBuilder',
            ).hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(offenders, isEmpty);
  });

  test('control and notification durations stay short', () {
    for (final duration in [
      InkoraMotion.fast,
      InkoraMotion.fastReverse,
      InkoraMotion.tab,
      InkoraMotion.scroll,
    ]) {
      expect(duration, lessThanOrEqualTo(const Duration(milliseconds: 180)));
    }
  });

  test('navigation and sheets match the reference timings', () {
    expect(InkoraMotion.navigationIndicator, const Duration(milliseconds: 200));
    expect(InkoraMotion.navigationViewport, const Duration(milliseconds: 310));
    expect(InkoraMotion.navigationDrawer, const Duration(milliseconds: 246));
    expect(InkoraMotion.sheet, const Duration(milliseconds: 250));
    expect(InkoraMotion.sheetReverse, const Duration(milliseconds: 200));
  });

  testWidgets('reduced motion removes every shared style', (tester) async {
    late AnimationStyle fast, sheet;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Builder(
          builder: (context) {
            fast = InkoraMotion.fastStyle(context);
            sheet = InkoraMotion.sheetStyle(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(fast, AnimationStyle.noAnimation);
    expect(sheet, AnimationStyle.noAnimation);
  });
}
