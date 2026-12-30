import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';
import 'ink_surface.dart';

/// The single header of a screen: an inset outlined bar with the native route
/// Back (when the route can pop), a title and optional actions.
///
/// Use it as `Scaffold.appBar`. It consumes the top safe area, so the body
/// below never needs its own status-bar padding. Detail pages with a cover
/// hero use [InkFloatingHeader] instead. The primary destinations and Settings
/// have no header: their bottom bar navigates.
class InkScreenHeader extends StatelessWidget implements PreferredSizeWidget {
  const InkScreenHeader({
    super.key,
    required this.title,
    this.actions,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.outlined = true,
    this.fadeBehind = false,
  });

  /// Use `LText` for application copy and `Text` for server-owned names.
  final Widget title;
  final bool outlined;

  /// Mask scrolled content above the bar, fading only behind its fill.
  final bool fadeBehind;

  final List<Widget>? actions;
  final Widget? leading;

  /// False hides the implied route Back (setup, wide settings panes).
  final bool automaticallyImplyLeading;

  /// Toolbar plus the vertical bar margins, excluding the top safe area.
  static const double extent = kToolbarHeight + 2 * InkSpace.sm;

  /// Top inset of a body drawn behind a [fadeBehind] header: use it as the
  /// first sliver/padding of the scroll view so content starts below the bar
  /// and scrolls beneath its fade. Valid only inside a
  /// `Scaffold(extendBodyBehindAppBar: true)`, which reports the whole header
  /// (safe area included) as the body's top padding.
  static double bodyInset(BuildContext context) =>
      MediaQuery.paddingOf(context).top;

  @override
  Size get preferredSize => const Size.fromHeight(extent);

  @override
  Widget build(BuildContext context) {
    final bar = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: InkSpace.md,
        vertical: InkSpace.sm,
      ),
      child: InkOverlaySurface(
        outlined: outlined,
        child: AppBar(
          primary: false,
          title: title is Text || title is LText
              ? InkToolbarTitle(title)
              : title,
          actions: actions,
          automaticallyImplyLeading: automaticallyImplyLeading,
          leading:
              leading ??
              (automaticallyImplyLeading &&
                      GoRouter.maybeOf(context)?.canPop() == true
                  ? BackButton(onPressed: () => context.pop())
                  : null),
          backgroundColor: Colors.transparent,
        ),
      ),
    );
    final canvas = Theme.of(context).scaffoldBackgroundColor;
    final safeBar = SafeArea(bottom: false, child: bar);
    return !fadeBehind
        ? safeBar
        : Stack(
            children: [
              // Solid behind the status bar, then a light fade so the glass
              // bar still has content to show.
              Positioned.fill(
                bottom: InkSpace.sm,
                child: IgnorePointer(
                  child: Column(
                    children: [
                      SizedBox(
                        height: MediaQuery.paddingOf(context).top + InkSpace.sm,
                        child: ColoredBox(
                          color: canvas,
                          child: const SizedBox.expand(),
                        ),
                      ),
                      Expanded(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0, .5, 1],
                              colors: [
                                canvas,
                                canvas.withValues(alpha: .45),
                                canvas.withValues(alpha: 0),
                              ],
                            ),
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              safeBar,
            ],
          );
  }
}

/// The toolbar of the bottom bar destinations: the title in one glass capsule
/// and the actions gathered in another. Use it with
/// `Scaffold(extendBodyBehindAppBar: true)` and start the content at
/// [InkScreenHeader.bodyInset].
class InkGlassToolbar extends StatelessWidget implements PreferredSizeWidget {
  const InkGlassToolbar({
    super.key,
    required this.title,
    required this.actions,
    this.leading,
    this.start = InkSpace.lg,
  });

  /// Inner start padding of the title capsule.
  final double start;
  final Widget title;
  final List<Widget> actions;
  final Widget? leading;

  static const double _capsule = 48;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight + InkSpace.sm);

  @override
  Widget build(BuildContext context) => AppBar(
    forceMaterialTransparency: true,
    clipBehavior: Clip.none,
    scrolledUnderElevation: 0,
    // Content scrolls under the capsules and fades out towards the top.
    flexibleSpace: _StatusVeil(Theme.of(context).scaffoldBackgroundColor),
    automaticallyImplyLeading: false,
    toolbarHeight: preferredSize.height,
    titleSpacing: InkSpace.md,
    title: Align(
      alignment: AlignmentDirectional.centerStart,
      child: InkOverlaySurface(
        stadium: true,
        child: Padding(
          padding: EdgeInsetsDirectional.only(
            start: leading == null ? start : 0,
            end: InkSpace.lg,
          ),
          child: SizedBox(
            height: _capsule,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ?leading,
                Flexible(
                  child: DefaultTextStyle.merge(
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                    ),
                    child: title,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    actions: [
      if (actions.isNotEmpty)
        InkOverlaySurface(
          stadium: true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: InkSpace.xs),
            child: SizedBox(
              height: _capsule,
              child: Row(mainAxisSize: MainAxisSize.min, children: actions),
            ),
          ),
        ),
      const SizedBox(width: InkSpace.md),
    ],
  );
}

/// Fades what scrolls up out of sight, behind the capsules, as in Arche. A
/// plain gradient: no layer, no blur.
class _StatusVeil extends StatelessWidget {
  const _StatusVeil(this.canvas);
  final Color canvas;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: IgnorePointer(
      child: Container(
        key: const Key('toolbar-fade'),
        height: MediaQuery.paddingOf(context).top + InkSpace.xl,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [canvas, canvas.withValues(alpha: 0)],
          ),
        ),
      ),
    ),
  );
}

/// A text title of a toolbar. Text caps sit ~1 dp above the centre of the line
/// box, so a plain title reads higher than the 24 dp icons beside it: nudge it
/// down to centre it optically (the Home wordmark is already sized to fit).
class InkToolbarTitle extends StatelessWidget {
  const InkToolbarTitle(this.title, {super.key});

  /// Use `LText` for application copy and `Text` for server-owned names.
  final Widget title;

  static const double _opticalNudge = 3;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: _opticalNudge),
    // A long translation or a large text size shrinks the title instead of
    // cutting it off.
    child: FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: title,
    ),
  );
}

/// Chooses which scroll view drives a header state.
typedef InkScrollPredicate = bool Function(ScrollMetrics metrics, int depth);

/// The page's outermost vertical scroll view (nested carousels are ignored).
bool primaryVerticalScroll(ScrollMetrics metrics, int depth) =>
    depth == 0 && metrics.axis == Axis.vertical;

/// Maps the offset of the primary vertical scroll view below [child] to a
/// value, notifying only when the mapped value changes. Scroll frames between
/// two thresholds therefore cost one comparison and never rebuild anything;
/// only the [builder] output (the header) rebuilds on a crossing.
class _ScrollThreshold<T> extends StatefulWidget {
  const _ScrollThreshold({
    required this.initial,
    required this.map,
    required this.builder,
    required this.layout,
    required this.child,
    this.accept = primaryVerticalScroll,
  });
  final T initial;
  final InkScrollPredicate accept;
  final T Function(double offset) map;
  final Widget Function(BuildContext context, T value) builder;

  /// Places the header (the [builder] output) relative to [child].
  final Widget Function(Widget header, Widget child) layout;
  final Widget child;

  @override
  State<_ScrollThreshold<T>> createState() => _ScrollThresholdState<T>();
}

class _ScrollThresholdState<T> extends State<_ScrollThreshold<T>> {
  late final _value = ValueNotifier<T>(widget.initial);

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  bool _update(ScrollMetrics metrics, int depth) {
    if (widget.accept(metrics, depth)) {
      // ValueNotifier ignores equal values: only threshold crossings notify.
      _value.value = widget.map(metrics.pixels);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => widget.layout(
    ValueListenableBuilder<T>(
      valueListenable: _value,
      builder: (context, value, _) => widget.builder(context, value),
    ),
    NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) => _update(n.metrics, n.depth),
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (n) => _update(n.metrics, n.depth),
        child: widget.child,
      ),
    ),
  );
}

/// A compact round control with a 48 dp target for floating header actions.
class InkHeaderBubble extends StatelessWidget {
  const InkHeaderBubble({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  static const double size = 48;

  @override
  Widget build(BuildContext context) => InkOverlaySurface(
    circular: true,
    child: IconButton(
      tooltip: tooltip,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(size),
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, size: 22),
      onPressed: onPressed,
    ),
  );
}

/// The three states of [InkFloatingHeader]; they change only on crossings.
enum InkFloatingHeaderState {
  /// At rest: the bubbles float on the plain page background.
  rest,

  /// Scrolled: the band reads as a bar.
  scrolled,

  /// Scrolled past the title threshold: the bar also shows the title.
  titled,
}

/// Floating variant of the screen header for detail pages with a hero: a round
/// Back bubble and optional trailing [actions] bubbles above [body].
///
/// The bubbles occupy a band of [contentInset] (safe area + bubble + margins)
/// above [body], so content starts below the bubbles at rest and is clipped
/// at the band while scrolling: it can never pass under a bubble, and
/// `ensureVisible`/accessibility focus never reveal content behind them. At
/// rest the band uses the plain page background, or reveals artwork when
/// [transparentBand] is enabled. Otherwise the band becomes an opaque bar
/// when the primary scroll view scrolls. Past [titleThreshold]
/// it also shows [title]. These states change only on threshold crossings.
///
/// Without [overlay], [body] needs no top safe-area padding (the band consumes
/// it), and [notificationPredicate] chooses the scroll view driving the band.
/// With [overlay], [body] fills the top inset for edge-to-edge artwork; it owns
/// safe-area clearance for its content while the Back bubble stays inset.
class InkFloatingHeader extends StatelessWidget {
  const InkFloatingHeader({
    super.key,
    required this.body,
    this.title,
    this.actions = const [],
    this.titleThreshold = defaultTitleThreshold,
    this.overlay = false,
    this.transparentBand = false,
    this.onBack,
    this.notificationPredicate = primaryVerticalScroll,
  });

  final Widget body;
  final InkScrollPredicate notificationPredicate;

  /// Server-owned titles use `Text`, application copy `LText`.
  final Widget? title;

  /// Trailing [InkHeaderBubble]s.
  final List<Widget> actions;
  final double titleThreshold;
  final bool overlay;

  /// Reveal page artwork behind the band without moving the clipped content
  /// viewport, including while scrolling.
  final bool transparentBand;

  /// Defaults to popping the route, or Home when nothing can pop.
  final VoidCallback? onBack;

  static const double defaultTitleThreshold = 48;

  /// Bubble plus the margin above and below it, excluding the safe area.
  static const double barExtent = InkHeaderBubble.size + 2 * InkSpace.sm;

  /// Distance from the top of the screen to the first content of [body].
  static double contentInset(BuildContext context) =>
      MediaQuery.paddingOf(context).top + barExtent;

  @override
  Widget build(BuildContext context) {
    if (overlay) {
      return SafeArea(
        top: false,
        bottom: false,
        child: Stack(
          children: [
            Positioned.fill(child: body),
            PositionedDirectional(
              top: MediaQuery.paddingOf(context).top + InkSpace.sm,
              start: InkSpace.lg,
              child: InkHeaderBubble(
                key: const Key('floating-header-back'),
                icon: InkIcons.caretLeft,
                tooltip: MaterialLocalizations.of(context).backButtonTooltip,
                onPressed:
                    onBack ??
                    () => context.canPop() ? context.pop() : context.go('/'),
              ),
            ),
          ],
        ),
      );
    }
    return _ScrollThreshold<InkFloatingHeaderState>(
      initial: InkFloatingHeaderState.rest,
      accept: notificationPredicate,
      map: (offset) => offset <= 0
          ? InkFloatingHeaderState.rest
          : offset < titleThreshold
          ? InkFloatingHeaderState.scrolled
          : InkFloatingHeaderState.titled,
      layout: (header, child) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: child,
            ),
          ),
        ],
      ),
      builder: (context, state) {
        return DecoratedBox(
          key: ValueKey('floating-header-${state.name}'),
          decoration: BoxDecoration(
            color: transparentBand
                ? Colors.transparent
                : Theme.of(context).scaffoldBackgroundColor,
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: InkSpace.lg,
                vertical: InkSpace.sm,
              ),
              child: Row(
                children: [
                  InkHeaderBubble(
                    key: const Key('floating-header-back'),
                    icon: InkIcons.caretLeft,
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed:
                        onBack ??
                        () =>
                            context.canPop() ? context.pop() : context.go('/'),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: InkSpace.md,
                      ),
                      child: state == InkFloatingHeaderState.titled
                          ? DefaultTextStyle.merge(
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleMedium,
                              child: KeyedSubtree(
                                key: const Key('floating-header-title'),
                                child: title ?? const SizedBox.shrink(),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                  for (final action in actions) ...[
                    const SizedBox(width: InkSpace.sm),
                    action,
                  ],
                ],
              ),
            ),
          ),
        );
      },
      child: body,
    );
  }
}
