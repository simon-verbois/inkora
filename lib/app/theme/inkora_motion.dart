import 'package:flutter/material.dart';

/// Shared route, control, scroll and sheet timings (ADR-075).
abstract final class InkoraMotion {
  /// Route fade. Short enough to read as instant, long enough to avoid a cut.
  static const route = Duration(milliseconds: 120);
  static const routeReverse = Duration(milliseconds: 90);
  static const tab = Duration(milliseconds: 120);
  static const scroll = Duration(milliseconds: 240);
  static const sheet = Duration(milliseconds: 170);
  static const sheetReverse = Duration(milliseconds: 120);

  /// Cross-fade between app themes when the appearance changes.
  static const themeChange = Duration(milliseconds: 180);

  static AnimationStyle sheetStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: sheet, reverseDuration: sheetReverse);
}
