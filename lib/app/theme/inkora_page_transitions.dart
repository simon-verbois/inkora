import 'package:flutter/services.dart' show PredictiveBackEvent;
import 'package:material_ui/material_ui.dart';

import 'inkora_motion.dart';

/// Android route motion: a very short fade, with no travel, scale or preview.
///
/// Every navigation (taps, buttons, programmatic pushes and pops, and the
/// system back gesture) only fades the incoming or outgoing page; the covered
/// page stays still. The back gesture is still handled here, exactly like the
/// SDK's predictive-back transition (start, update, cancel, commit through
/// `flutter/backgesture`), but without its shrinking, sliding preview: the page
/// stays untouched while the finger moves, a cancelled swipe changes nothing,
/// and a committed one fades the page out.
final class InkoraPageTransitionsBuilder extends PageTransitionsBuilder {
  const InkoraPageTransitionsBuilder();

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
  ) => _BackGestureFade(route: route, animation: animation, child: child);
}

enum _GesturePhase {
  /// No gesture: the page follows the route animation.
  idle,

  /// The finger is moving: the page stays fully opaque and still.
  drag,

  /// Released past the threshold: the page fades out from where it was.
  commit,

  /// Released before the threshold: the route springs back, the page stays
  /// opaque throughout.
  cancel,
}

class _BackGestureFade extends StatefulWidget {
  const _BackGestureFade({
    required this.route,
    required this.animation,
    required this.child,
  });
  final PageRoute<dynamic> route;
  final Animation<double> animation;
  final Widget child;

  @override
  State<_BackGestureFade> createState() => _BackGestureFadeState();
}

class _BackGestureFadeState extends State<_BackGestureFade>
    with WidgetsBindingObserver {
  _GesturePhase _phase = _GesturePhase.idle;

  /// Route progress when the swipe was committed (the fade starts from it).
  double _commitFrom = 1;
  late final _opacity = _PageOpacity(
    widget.animation,
    () => _phase,
    () => _commitFrom,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.animation.addStatusListener(_settle);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_settle);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _settle(AnimationStatus status) {
    if (_phase == _GesturePhase.cancel && status == AnimationStatus.completed) {
      _phase = _GesturePhase.idle;
    }
  }

  bool get _enabled => widget.route.isCurrent && widget.route.popGestureEnabled;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_enabled) return false;
    widget.route.handleStartBackGesture(progress: 1 - backEvent.progress);
    _phase = _GesturePhase.drag;
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) => widget
      .route
      .handleUpdateBackGestureProgress(progress: 1 - backEvent.progress);

  @override
  void handleCancelBackGesture() {
    _phase = _GesturePhase.cancel;
    widget.route.handleCancelBackGesture();
  }

  @override
  void handleCommitBackGesture() {
    _commitFrom = widget.animation.value;
    _phase = _GesturePhase.commit;
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

/// The page opacity: the route's eased fade, except during a back gesture
/// (opaque while dragging or cancelling; faded out from its committed
/// progress). It only reads state, so the widget tree never changes shape.
final class _PageOpacity extends Animation<double>
    with AnimationWithParentMixin<double> {
  _PageOpacity(this.parent, this.phase, this.commitFrom);

  @override
  final Animation<double> parent;
  final _GesturePhase Function() phase;
  final double Function() commitFrom;

  static final _ease = CurveTween(curve: Curves.easeOut);

  @override
  double get value => switch (phase()) {
    _GesturePhase.idle => _ease.transform(parent.value),
    _GesturePhase.drag || _GesturePhase.cancel => 1,
    _GesturePhase.commit =>
      commitFrom() <= 0
          ? 0
          : _ease.transform((parent.value / commitFrom()).clamp(0, 1)),
  };
}
