import 'package:material_ui/material_ui.dart';

import 'theme/inkora_motion.dart';

/// Material transitions with predictive back limited to the visible navigator.
class InkoraPage<T> extends MaterialPage<T> {
  const InkoraPage({
    required super.child,
    this.slide = false,
    this.viewport = false,
    super.key,
    super.name,
    super.arguments,
    super.restorationId,
    super.maintainState,
    super.fullscreenDialog,
    super.allowSnapshotting,
    super.canPop,
    super.onPopInvoked,
  });

  final bool slide;
  final bool viewport;

  @override
  Route<T> createRoute(BuildContext context) => _InkoraPageRoute<T>(this);
}

class _InkoraPageRoute<T> extends PageRoute<T>
    with MaterialRouteTransitionMixin<T> {
  _InkoraPageRoute(InkoraPage<T> page)
    : super(settings: page, allowSnapshotting: page.allowSnapshotting);

  InkoraPage<T> get _page => settings as InkoraPage<T>;
  @override
  Widget buildContent(BuildContext context) => _page.child;
  @override
  bool get maintainState => _page.maintainState;
  @override
  bool get fullscreenDialog => _page.fullscreenDialog;
  @override
  Duration get transitionDuration =>
      _page.viewport ? Duration.zero : super.transitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final transition = super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
    final viewport = InkoraViewportMotion.activeOf(context);
    return AnimatedBuilder(
      animation: animation,
      child: transition,
      builder: (context, child) {
        final outgoing =
            viewport && animation.status == AnimationStatus.reverse;
        return Offstage(offstage: outgoing, child: child);
      },
    );
  }

  @override
  bool get popGestureEnabled {
    // A nested route can remain isCurrent inside a covered shell or an
    // inactive tab. Flutter notifies every predictive-back observer, so those
    // routes must refuse the gesture before the visible root reader accepts it.
    // This reads existing navigation state only when a gesture is considered.
    var owner = navigator;
    while (owner != null) {
      if (!TickerMode.getValuesNotifier(owner.context).value.enabled) {
        return false;
      }
      final enclosing = ModalRoute.of(owner.context);
      if (enclosing == null) break;
      if (!enclosing.isCurrent) return false;
      owner = enclosing.navigator;
    }
    return super.popGestureEnabled;
  }
}
