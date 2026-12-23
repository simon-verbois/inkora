import 'dart:math' as math;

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

/// The fixed Material-style navigation bar. Each active indicator grows from
/// the size of its icon to a pill as the icon and label change color.
class InkNavigationBar extends StatelessWidget {
  const InkNavigationBar({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;

  /// Smallest height above the system inset.
  static const double minHeight = 64;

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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = InkoraTheme.brandColorOf(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final indicator = Color.alphaBlend(
      brand.withValues(alpha: .17),
      background,
    );
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : InkoraMotion.navigationIndicator;
    final labelStyle =
        (Theme.of(context).textTheme.labelSmall ?? const TextStyle()).copyWith(
          fontSize: 12,
          height: 16 / 12,
          fontWeight: FontWeight.w500,
        );
    final labelSize = _sharedLabelSize(context, labelStyle);
    return Material(
      color: background,
      surfaceTintColor: Colors.transparent,
      shape: Border(top: BorderSide(color: scheme.outlineVariant)),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: InkBottomBarMetrics.maxWidth,
              minHeight: minHeight,
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final destination in InkNavDestination.bar)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: destination == selected,
                        excludeSemantics: true,
                        label: context.tr(destination.label),
                        onTap: () => onSelect(destination),
                        child: InkResponse(
                          key: destination.key,
                          onTap: () => onSelect(destination),
                          containedInkWell: true,
                          highlightShape: BoxShape.rectangle,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(16),
                          ),
                          hoverColor: Colors.transparent,
                          highlightColor: Colors.transparent,
                          splashFactory: NoSplash.splashFactory,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(2, 12, 2, 9),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                SizedBox(
                                  width: 73,
                                  height: 32,
                                  child: TweenAnimationBuilder<double>(
                                    duration: duration,
                                    curve: Curves.easeInOut,
                                    tween: Tween(
                                      end: destination == selected ? 1.0 : 0.0,
                                    ),
                                    builder: (context, progress, _) => Stack(
                                      alignment: Alignment.center,
                                      children: [
                                        SizedBox(
                                          width: 32 + 41 * progress,
                                          height: 32,
                                          child: DecoratedBox(
                                            key: ValueKey(
                                              'nav-indicator-${destination.name}',
                                            ),
                                            decoration: ShapeDecoration(
                                              shape: const StadiumBorder(),
                                              color: indicator.withValues(
                                                alpha: progress,
                                              ),
                                            ),
                                          ),
                                        ),
                                        Icon(
                                          destination.icon,
                                          size: 24,
                                          color: Color.lerp(
                                            scheme.onSurfaceVariant,
                                            brand,
                                            progress,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: InkSpace.xs),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: AnimatedDefaultTextStyle(
                                    duration: duration,
                                    style: labelStyle.copyWith(
                                      fontSize: labelSize,
                                      color: destination == selected
                                          ? brand
                                          : scheme.onSurfaceVariant,
                                    ),
                                    child: Text(
                                      context.tr(destination.label),
                                      maxLines: 1,
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
