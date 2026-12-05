import 'package:flutter/material.dart';

import 'inkora_motion.dart';

/// Android route motion: a very short fade, with no horizontal travel.
///
/// Normal navigation (taps, buttons, programmatic pushes and pops) only fades
/// the incoming or outgoing page; the covered page stays still. A system back
/// gesture still renders through the SDK's predictive-back transition, which
/// also owns the gesture detector, so the peek, cancel and commit behaviour of
/// Android is unchanged.
final class InkoraPageTransitionsBuilder extends PageTransitionsBuilder {
  const InkoraPageTransitionsBuilder();

  static const _predictive = PredictiveBackPageTransitionsBuilder();

  @override
  Duration get transitionDuration => InkoraMotion.route;

  @override
  Duration get reverseTransitionDuration => InkoraMotion.routeReverse;

  @override
  DelegatedTransitionBuilder? get delegatedTransition => null;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    // The SDK builder falls back to its slide-and-fade when no gesture is in
    // progress. Hold its animations at rest then, so only the gesture drives it,
    // and fade the whole page ourselves instead.
    final sdk = _predictive.buildTransitions<T>(
      route,
      context,
      _GestureGated(
        animation,
        route,
        liveDuringGesture: true,
        rest: 1,
        restStatus: AnimationStatus.completed,
      ),
      _GestureGated(
        secondaryAnimation,
        route,
        liveDuringGesture: true,
        rest: 0,
        restStatus: AnimationStatus.dismissed,
      ),
      child,
    );
    return FadeTransition(
      opacity: _GestureGated(
        animation.drive(CurveTween(curve: Curves.easeOut)),
        route,
        liveDuringGesture: false,
        rest: 1,
        restStatus: AnimationStatus.completed,
      ),
      child: sdk,
    );
  }
}

/// Follows [parent] only while a back gesture is (or is not) in progress;
/// otherwise it reports a fixed resting value. The widget tree never changes
/// shape, so page state survives the switch.
final class _GestureGated extends Animation<double>
    with AnimationWithParentMixin<double> {
  _GestureGated(
    this.parent,
    this.route, {
    required this.liveDuringGesture,
    required this.rest,
    required this.restStatus,
  });

  @override
  final Animation<double> parent;
  final PageRoute<dynamic> route;
  final bool liveDuringGesture;
  final double rest;
  final AnimationStatus restStatus;

  bool get _live =>
      (route.navigator?.userGestureInProgress ?? false) == liveDuringGesture;

  @override
  double get value => _live ? parent.value : rest;

  @override
  AnimationStatus get status => _live ? parent.status : restStatus;
}
