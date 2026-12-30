import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_feedback.dart';
import 'ink_surface.dart';

/// Shell destinations. [tabs] determines which destinations appear in the
/// bottom bar. Library selection opens a drawer from the current page.
enum InkNavDestination {
  home('/', InkIcons.house, 'Home', Key('open-home')),
  libraries('/library', InkIcons.books, 'Libraries', Key('open-libraries')),
  downloads(
    '/downloads',
    InkIcons.downloadSimple,
    'Offline',
    ValueKey('open-downloads'),
  ),
  history(
    '/history',
    InkIcons.clockCounterClockwise,
    'History',
    Key('reading-history-action'),
  ),
  settings('/settings', InkIcons.gearSix, 'Settings', Key('open-settings'));

  const InkNavDestination(this.path, this.icon, this.label, this.key);
  final String path;
  final IconData icon;

  /// Source message: the visible label (attached bar) and the accessible name.
  final String label;
  final Key key;

  /// The destinations that slide the viewport sideways when selected, in bar
  /// order: moving between two of them slides toward the later one. Moving
  /// within one destination (library to library) fades instead. History opens
  /// as a page over Home from its toolbar.
  static const tabs = [libraries, home, downloads, settings];

  /// Every destination of the bar, in order; Settings is last.
  static const bar = tabs;

  /// The destination a location belongs to. Readers and standalone catalogue
  /// pages have their own navigation.
  static InkNavDestination? of(String path) => isSettings(path)
      ? settings
      : path.startsWith('/library/') ||
            path.startsWith('/catalogue/series/') ||
            path.startsWith('/catalogue/book/')
      ? libraries
      : values.where((value) => value.path == path).firstOrNull;

  /// Settings, its category pages and About.
  static bool isSettings(String path) =>
      path == settings.path ||
      path.startsWith('${settings.path}/') ||
      path == '/about';
}

/// What the visible page adds beside the destinations: its search, then one
/// trailing action (filters, or clearing the history). A null callback hides
/// that action and leaves its slot empty.
@immutable
class InkBottomBarActions {
  const InkBottomBarActions({
    this.onSearch,
    this.searchLabel = 'Search',
    this.searchKey = const Key('open-search'),
    this.searchFocus,
    this.onFilters,
    this.filtersActive = false,
    this.filtersKey = const Key('catalogue-floating-filters'),
    this.onClear,
    this.clearLabel = 'Clear history',
    this.clearKey = const Key('history-clear'),
  });
  final VoidCallback? onSearch;

  /// Source message naming the search action.
  final String searchLabel;
  final Key searchKey, filtersKey, clearKey;

  /// Focus node of the search button, so closing the bar can restore it.
  final FocusNode? searchFocus;
  final VoidCallback? onFilters;

  /// A destructive page action that takes the filters slot (History).
  final VoidCallback? onClear;

  /// Source message naming the clear action.
  final String clearLabel;

  /// Shows the badge: a filter is applied to the page.
  final bool filtersActive;

  bool get isEmpty => onSearch == null && onFilters == null && onClear == null;

  @override
  bool operator ==(Object other) =>
      other is InkBottomBarActions &&
      other.onSearch == onSearch &&
      other.searchLabel == searchLabel &&
      other.searchKey == searchKey &&
      other.searchFocus == searchFocus &&
      other.onFilters == onFilters &&
      other.filtersActive == filtersActive &&
      other.filtersKey == filtersKey &&
      other.onClear == onClear &&
      other.clearLabel == clearLabel &&
      other.clearKey == clearKey;

  @override
  int get hashCode => Object.hash(
    onSearch,
    searchLabel,
    searchKey,
    searchFocus,
    onFilters,
    filtersActive,
    filtersKey,
    onClear,
    clearLabel,
    clearKey,
  );
}

/// Owned by the shell. The visible page registers its [InkBottomBarActions]
/// here through [InkBottomBarSlot]; the shell draws them beside the bar.
class InkBottomBarController extends ChangeNotifier {
  Object? _owner;
  InkBottomBarActions? _actions;
  bool _disposed = false;

  InkBottomBarActions? get actions => _actions;

  void attach(Object owner, InkBottomBarActions? actions) {
    if (_disposed || (identical(_owner, owner) && _actions == actions)) return;
    _owner = owner;
    _actions = actions;
    notifyListeners();
  }

  void detach(Object owner) {
    if (_disposed || !identical(_owner, owner)) return;
    _owner = null;
    _actions = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Supplies the shell's page-action controller to its visible route.
class InkBottomBarScope extends InheritedWidget {
  const InkBottomBarScope({
    super.key,
    required this.controller,
    required super.child,
  });
  final InkBottomBarController controller;

  static InkBottomBarScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InkBottomBarScope>();

  @override
  bool updateShouldNotify(InkBottomBarScope oldWidget) =>
      controller != oldWidget.controller;
}

/// Registers [actions] with the shell while this page is the visible one.
/// A covered page (its tickers are off) releases them, so only one page owns
/// the actions at a time.
class InkBottomBarSlot extends StatefulWidget {
  const InkBottomBarSlot({
    super.key,
    required this.actions,
    required this.child,
    this.enabled = true,
  });
  final InkBottomBarActions actions;
  final Widget child;

  /// False registers nothing, for a page that only owns actions in some
  /// layouts while keeping its subtree mounted.
  final bool enabled;

  @override
  State<InkBottomBarSlot> createState() => _InkBottomBarSlotState();
}

class _InkBottomBarSlotState extends State<InkBottomBarSlot> {
  InkBottomBarController? _controller;
  bool _visible = false;

  void _sync() {
    final controller = _controller;
    if (controller == null) return;
    // Never notify while the tree is building or being unmounted.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_visible && widget.enabled) {
        controller.attach(this, widget.actions);
      } else {
        controller.detach(this);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = InkBottomBarScope.maybeOf(context)?.controller;
    _visible = TickerMode.valuesOf(context).enabled;
    _sync();
  }

  @override
  void didUpdateWidget(InkBottomBarSlot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.actions != widget.actions ||
        oldWidget.enabled != widget.enabled) {
      _sync();
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => controller?.detach(this),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scope = InkBottomBarScope.maybeOf(context);
    // The attached style floats its actions over the page: notifications stop
    // short of them.
    if (scope == null || widget.actions.isEmpty) {
      return widget.child;
    }
    return InkNotificationClearance(
      reservedEnd: inkBottomBarActionsEnd(context, widget.actions),
      child: widget.child,
    );
  }
}

/// Geometry shared by the shell and the bar.
abstract final class InkBottomBarMetrics {
  static const double maxWidth = 560;
  static const double gap = 14;

  static double heightOf(BuildContext context) =>
      InkoraLayout.touchTargetOf(context) + 2;

  /// Room the attached bar's floating actions take above the content bottom.
  static double actionsReserve(BuildContext context) =>
      heightOf(context) + 2 * InkSpace.lg;
}

/// Width from the screen edge to the inner edge of the floating actions, for
/// [InkNotificationClearance]: margin, the actions and the gaps.
double inkBottomBarActionsEnd(
  BuildContext context,
  InkBottomBarActions actions,
) {
  final count =
      (actions.onSearch != null ? 1 : 0) +
      (actions.onFilters != null || actions.onClear != null ? 1 : 0);
  final size = InkBottomBarMetrics.heightOf(context);
  return InkSpace.lg +
      count * size +
      (count - 1) * InkBottomBarMetrics.gap +
      InkSpace.md;
}

/// Search and trailing actions of the page: the main action is a rounded
/// square at the end, the secondary one a round button before it.
class InkBottomBarActionsRow extends StatelessWidget {
  const InkBottomBarActionsRow({super.key, required this.actions});
  final InkBottomBarActions? actions;

  @override
  Widget build(BuildContext context) {
    final size = InkBottomBarMetrics.heightOf(context);
    final scheme = Theme.of(context).colorScheme;
    final actions = this.actions;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(20)),
    );
    final Widget? trailing = actions?.onFilters != null
        ? Badge(
            isLabelVisible: actions!.filtersActive,
            child: Material(
              color: scheme.primary,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                key: actions.filtersKey,
                tooltip: context.tr('Filters'),
                onPressed: actions.onFilters,
                style: IconButton.styleFrom(
                  fixedSize: Size.square(size),
                  backgroundColor: Colors.transparent,
                  foregroundColor: scheme.onPrimary,
                  shape: shape,
                ),
                icon: const Icon(InkIcons.slidersHorizontal, size: 24),
              ),
            ),
          )
        : actions?.onClear != null
        ? Material(
            color: scheme.primary,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              key: actions!.clearKey,
              tooltip: context.tr(actions.clearLabel),
              onPressed: actions.onClear,
              style: IconButton.styleFrom(
                fixedSize: Size.square(size),
                backgroundColor: Colors.transparent,
                foregroundColor: scheme.onPrimary,
                shape: shape,
              ),
              icon: const Icon(InkIcons.trash, size: 24),
            ),
          )
        : null;
    // The page's main action always sits last, as a rounded square. Search is
    // the secondary round action beside it, and the main one when it is alone.
    final searchAlone = actions?.onSearch != null && trailing == null;
    final Widget? search = actions?.onSearch == null
        ? null
        : searchAlone
        ? Material(
            color: scheme.primary,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: IconButton(
              key: actions!.searchKey,
              focusNode: actions.searchFocus,
              tooltip: context.tr(actions.searchLabel),
              onPressed: actions.onSearch,
              style: IconButton.styleFrom(
                fixedSize: Size.square(size),
                backgroundColor: Colors.transparent,
                foregroundColor: scheme.onPrimary,
                shape: shape,
              ),
              icon: const Icon(InkIcons.magnifyingGlass, size: 24),
            ),
          )
        : InkOverlaySurface(
            backdrop: false,
            circular: true,
            child: IconButton(
              key: actions!.searchKey,
              focusNode: actions.searchFocus,
              tooltip: context.tr(actions.searchLabel),
              onPressed: actions.onSearch,
              style: IconButton.styleFrom(
                fixedSize: Size.square(size),
                backgroundColor: Colors.transparent,
                foregroundColor: InkoraTheme.brandColorOf(context),
                shape: const CircleBorder(),
              ),
              icon: const Icon(InkIcons.magnifyingGlass, size: 24),
            ),
          );
    Widget slot(Widget? child) =>
        SizedBox.square(dimension: size, child: child);
    return Row(
      key: const Key('catalogue-floating-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (search != null && !searchAlone) slot(search),
        if (search != null && trailing != null)
          const SizedBox(width: InkBottomBarMetrics.gap),
        if (searchAlone || trailing != null)
          slot(searchAlone ? search : trailing),
      ],
    );
  }
}

/// The floating glass navigation capsule. A lens marks the current destination:
/// it slides to the next one, stretching like a drop, and can be dragged.
class InkNavigationBar extends StatefulWidget {
  const InkNavigationBar({
    super.key,
    required this.selected,
    required this.onSelect,
    this.frosted = false,
  });

  /// Nearly opaque instead of clear glass.
  final bool frosted;
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;

  /// Smallest height of the capsule.
  static const double minHeight = 54;

  /// Height of the capsule: it grows with the label.
  static double heightOf(BuildContext context) =>
      math.max(minHeight, 38 + MediaQuery.textScalerOf(context).scale(16));

  /// Room the floating capsule takes above the screen edge, system inset
  /// included: pages keep their last row clear of it.
  static double extentOf(BuildContext context) =>
      heightOf(context) + _bottomMargin(context) + InkSpace.sm;

  static double _bottomMargin(BuildContext context) =>
      math.max(MediaQuery.paddingOf(context).bottom, InkSpace.md);

  /// One font size for every label, so a long translation or a large system
  /// text size shrinks all of them together instead of only its own label.
  static double _sharedLabelSize(BuildContext context, TextStyle style) {
    final width = math.min(
      MediaQuery.sizeOf(context).width,
      InkBottomBarMetrics.maxWidth,
    );
    // Each item keeps 2 dp of padding on both sides.
    final available = width / InkNavDestination.bar.length - 4;
    final direction = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    var widest = 0.0;
    for (final destination in InkNavDestination.bar) {
      final painter = TextPainter(
        text: TextSpan(text: context.tr(destination.label), style: style),
        textDirection: direction,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    final size = style.fontSize ?? 12;
    return widest > available ? size * available / widest : size;
  }

  @override
  State<InkNavigationBar> createState() => _InkNavigationBarState();
}

class _InkNavigationBarState extends State<InkNavigationBar>
    with SingleTickerProviderStateMixin {
  static const _inset = 3.0;

  /// Where the lens is, in destinations from the left; between two it stretches
  /// from one to the other.
  late final _at = AnimationController.unbounded(
    vsync: this,
    value: _indexOf(widget.selected).toDouble(),
  );
  double _tabWidth = 1;
  bool _rtl = false, _cancelled = false;

  static int get _count => InkNavDestination.bar.length;
  static int _indexOf(InkNavDestination destination) =>
      InkNavDestination.bar.indexOf(destination);

  /// Position from the left of the destination at [index], and back.
  int _slot(int index) => _rtl ? _count - 1 - index : index;

  void _move(int index) {
    final target = _slot(index).toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _at.value = target;
    } else {
      _at.animateWith(
        SpringSimulation(
          InkoraMotion.tabSpring,
          _at.value,
          target,
          _at.velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  void _rest() => _move(_indexOf(widget.selected));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (rtl != _rtl) {
      _rtl = rtl;
      _at.value = _slot(_indexOf(widget.selected)).toDouble();
    }
  }

  @override
  void didUpdateWidget(InkNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) {
      _rest();
    }
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  void _choose(int index) => widget.onSelect(InkNavDestination.bar[index]);

  void _drag(double dx) =>
      _at.value = (dx / _tabWidth - .5).clamp(0, _count - 1).toDouble();

  void _drop() {
    // A drag taken back by the system (notification shade, back gesture) also
    // ends here: it chooses nothing.
    if (_cancelled) return _rest();
    final index = _slot(_at.value.round());
    _move(index);
    _choose(index);
    // Libraries opens a drawer and the page stays: come back to it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _indexOf(widget.selected) != index) _rest();
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = (Theme.of(context).textTheme.labelSmall ?? const TextStyle())
        .copyWith(fontSize: 12, height: 16 / 12, fontWeight: FontWeight.w500);
    final labelStyle = style.copyWith(
      fontSize: InkNavigationBar._sharedLabelSize(context, style),
    );
    final height = InkNavigationBar.heightOf(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        InkSpace.md,
        0,
        InkSpace.md,
        InkNavigationBar._bottomMargin(context),
      ),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: InkBottomBarMetrics.maxWidth,
          ),
          child: SizedBox(
            width: double.infinity,
            height: height,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _tabWidth = (constraints.maxWidth - 2 * _inset) / _count;
                // Built once: only the drop and the colors move.
                final glass = Positioned.fill(
                  child: InkOverlaySurface(
                    // Over a page of text the labels need a frosted pane.
                    backdrop: !widget.frosted,
                    labelled: true,
                    stadium: true,
                    interactive: false,
                    child: const SizedBox.expand(),
                  ),
                );
                final detector = GestureDetector(
                  excludeFromSemantics: true,
                  onHorizontalDragStart: (details) =>
                      _drag(details.localPosition.dx - _inset),
                  onHorizontalDragUpdate: (details) =>
                      _drag(details.localPosition.dx - _inset),
                  onHorizontalDragCancel: _rest,
                  onHorizontalDragEnd: (_) => _drop(),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      glass,
                      AnimatedBuilder(
                        animation: _at,
                        builder: (context, _) => _lens(height),
                      ),
                      Positioned.fill(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: _inset,
                          ),
                          child: Material(
                            type: MaterialType.transparency,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (var i = 0; i < _count; i++)
                                  Expanded(child: _item(i, labelStyle)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
                // Told before the recognizer, which reports a cancel as an end.
                return Listener(
                  onPointerDown: (_) => _cancelled = false,
                  onPointerCancel: (_) => _cancelled = true,
                  child: detector,
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The leading edge runs ahead of the trailing one, which makes the stretch.
  Widget _lens(double height) {
    final at = _at.value.clamp(0, _count - 1).toDouble();
    final from = at.floor();
    final part = at - from;
    final left = (from + part * part) * _tabWidth;
    final right = (from + 2 - (1 - part) * (1 - part)) * _tabWidth;
    final theme = Theme.of(context);
    final solid = theme.extension<InkoraAccessibility>()?.highContrast ?? false;
    final ink = theme.brightness == Brightness.dark
        ? Colors.white
        : theme.colorScheme.onSurface;
    return Positioned(
      key: const Key('nav-lens'),
      left: _inset + left,
      top: _inset,
      width: right - left,
      height: height - 2 * _inset,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: ink.withValues(
            alpha: theme.brightness == Brightness.dark ? .18 : .10,
          ),
          shape: StadiumBorder(
            side: BorderSide(
              color: solid
                  ? theme.colorScheme.outline
                  : ink.withValues(alpha: .33),
            ),
          ),
        ),
      ),
    );
  }

  Widget _item(int index, TextStyle labelStyle) {
    final destination = InkNavDestination.bar[index];
    final scheme = Theme.of(context).colorScheme;
    final brand = InkoraTheme.brandColorOf(context);
    final selected = destination == widget.selected;
    final color = selected ? brand : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: context.tr(destination.label),
      onTap: () => _choose(index),
      child: InkResponse(
        key: destination.key,
        onTap: () => _choose(index),
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        borderRadius: InkRadius.round,
        hoverColor: Colors.transparent,
        highlightColor: scheme.onSurface.withValues(alpha: .08),
        splashColor: scheme.onSurface.withValues(alpha: .08),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 2),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                destination.icon,
                key: ValueKey('nav-icon-${destination.name}'),
                size: 22,
                color: color,
              ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  context.tr(destination.label),
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: labelStyle.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
