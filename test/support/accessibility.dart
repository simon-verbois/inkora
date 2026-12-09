import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Android 48 dp targets and labelled targets on the current frame, plus
/// WCAG text contrast unless [contrast] is false (it samples rendered pixels,
/// so pages showing generated cover art may opt out for that frame).
///
/// Call after the screen has settled; semantics are enabled here for the
/// checks and released afterwards.
///
/// The bottom bar floats over scrolling content, so the contrast sample of text
/// resting underneath it is meaningless. Contrast is therefore measured with
/// the bar hidden (a 1 dp keyboard inset hides it) unless [barInContrast] is
/// true, for pages whose content never reaches the bar.
Future<void> expectAccessibilityGuidelines(
  WidgetTester tester, {
  bool contrast = true,
  bool barInContrast = false,
}) async {
  final semantics = tester.binding.ensureSemantics();
  try {
    await tester.pump();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    if (contrast) {
      if (!barInContrast) {
        tester.view.viewInsets = const FakeViewPadding(bottom: 1);
        await tester.pump();
      }
      try {
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      } finally {
        if (!barInContrast) {
          tester.view.resetViewInsets();
          await tester.pump();
        }
      }
    }
  } finally {
    semantics.dispose();
  }
}

/// Merged semantics of the node at [finder] (label, flags, actions).
SemanticsData semanticsDataOf(WidgetTester tester, Finder finder) =>
    tester.getSemantics(finder).getSemanticsData();
