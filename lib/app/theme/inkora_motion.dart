import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// Shared route, control, scroll and sheet timings (ADR-075).
abstract final class InkoraMotion {
  static const route = Duration(milliseconds: 240);
  static const routeReverse = route;

  /// The bouncy spring everything made of glass moves with.
  static const glassSpring = SpringDescription(
    mass: 1,
    stiffness: 420,
    damping: 22.5,
  );

  /// The lens sliding from one tab to another.
  static final tabSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 260,
    ratio: .75,
  );

  /// A row of choices leaving on the way down a list, without bouncing.
  static final retreatSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 500,
    ratio: 1,
  );

  /// A floating bar popping in.
  static final bubbleSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 450,
    ratio: .8,
  );
  static const navigationIndicator = Duration(milliseconds: 200);
  static const navigationViewport = Duration(milliseconds: 310);
  static const tab = Duration(milliseconds: 120);
  static const scroll = Duration(milliseconds: 180);
  static const sheet = Duration(milliseconds: 250);
  static const sheetReverse = Duration(milliseconds: 200);

  /// Cross-fade between app themes when the appearance changes.
  static const themeChange = Duration(milliseconds: 180);

  /// Dialogs, menus, notifications and floating headers: one short fade.
  static const fast = Duration(milliseconds: 120);
  static const fastReverse = Duration(milliseconds: 90);

  /// The shared style of every transient surface except sheets. Reduced motion
  /// (system or in-app) removes it.
  static AnimationStyle fastStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: fast, reverseDuration: fastReverse);

  static AnimationStyle sheetStyle(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: sheet, reverseDuration: sheetReverse);
}

/// Lets a route expose its destination immediately when the shell slides the
/// whole viewport, or slide by itself when opening a raster reader.
enum InkoraRouteMotion { viewport, slide }

/// While the shell slides between destinations, the departing route is
/// represented by its captured viewport instead of its route exit animation.
class InkoraViewportMotion extends InheritedWidget {
  const InkoraViewportMotion({
    super.key,
    required this.active,
    required super.child,
  });

  final bool active;

  static bool activeOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<InkoraViewportMotion>()
          ?.active ??
      false;

  @override
  bool updateShouldNotify(InkoraViewportMotion oldWidget) =>
      oldWidget.active != active;
}

extension GlassSpring on AnimationController {
  /// Springs an unbounded controller to [target], keeping its momentum.
  void springTo(double target, {double? velocity}) {
    animateWith(
      SpringSimulation(
        InkoraMotion.glassSpring,
        value,
        target,
        velocity ?? this.velocity,
        snapToEnd: true,
      ),
    );
  }
}
