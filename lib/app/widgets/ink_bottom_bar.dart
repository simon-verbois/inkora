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
  favorites(
    '/favorites',
    Icons.star_border_rounded,
    'Favorites',
    Key('open-favorites'),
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

  static const tabs = [home, libraries, downloads, favorites];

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

/// Tells pages that the shell draws the bottom bar and what it reserves.
/// Without this scope (a page hosted elsewhere) pages keep their own floating
/// tools and header actions.
class InkBottomBarScope extends InheritedWidget {
  const InkBottomBarScope({
    super.key,
    required this.controller,
    required this.reserve,
    required this.floating,
    required super.child,
  });
  final InkBottomBarController controller;

  /// The floating (One UI) style; false is the attached (Material) bar.
  final bool floating;

  /// Height of the bar above the system inset while it is visible, else 0:
  /// notifications keep clear of it.
  final double reserve;

  static InkBottomBarScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<InkBottomBarScope>();

  @override
  bool updateShouldNotify(InkBottomBarScope oldWidget) =>
      reserve != oldWidget.reserve ||
      floating != oldWidget.floating ||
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
    // short of them. The floating capsule is cleared by the scope's reserve.
    if (scope == null || scope.floating || widget.actions.isEmpty) {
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
  /// Floating capsule: gap to the screen edges and above the system inset.
  static const double margin = InkSpace.lg;

  /// Widest the floating bar and the attached bar's items grow.
  static const double maxWidth = 560;

  /// Gap between the capsule and its round actions.
  static const double gap = 14;

  /// Below this window width the actions float above the capsule instead of
  /// beside it, so every destination keeps its 48 dp target.
  static const double compactWidth = 360;

  /// Painted height of the capsule and of the round actions: the touch target
  /// plus the outline, so the destinations keep their full target.
  static double heightOf(BuildContext context) =>
      InkoraLayout.touchTargetOf(context) + 2;

  /// Gap between the capsule and the screen bottom. The system inset (the
  /// gesture area) already leaves room, so the margin is not added on top of
  /// it: the capsule sits just above the gesture handle, not a margin higher.
  static double bottomGapOf(BuildContext context) =>
      math.max(margin, MediaQuery.paddingOf(context).bottom);

  /// Room the floating capsule takes above the system inset.
  static double floatingReserve(BuildContext context, {required bool actions}) {
    final width = MediaQuery.sizeOf(context).width;
    final stacked = actions && width < compactWidth;
    final belowInset =
        bottomGapOf(context) - MediaQuery.paddingOf(context).bottom;
    return heightOf(context) * (stacked ? 2 : 1) +
        (stacked ? gap : 0) +
        margin +
        belowInset;
  }

  /// Room the attached bar's floating actions take above the content bottom.
  static double attachedActionsReserve(BuildContext context) =>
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
///
/// With [slots] each action keeps its own place (search first, the trailing
/// action second) and a missing one leaves its slot empty, so the capsule
/// beside the row never changes size. Without, only the actions present show
/// (above the capsule in narrow windows, over the page in the attached style).
class InkBottomBarActionsRow extends StatelessWidget {
  const InkBottomBarActionsRow({
    super.key,
    required this.actions,
    this.slots = false,
  });
  final InkBottomBarActions? actions;
  final bool slots;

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
        if (slots || (search != null && !searchAlone))
          slot(searchAlone ? null : search),
        if (slots || (search != null && trailing != null))
          const SizedBox(width: InkBottomBarMetrics.gap),
        if (slots || searchAlone || trailing != null)
          slot(searchAlone ? search : trailing),
      ],
    );
  }
}

/// One UI style: a floating capsule of icon destinations at a fixed width,
/// with two slots for the page's round actions beside it (above it in narrow
/// windows). A page without actions leaves the slots empty.
class InkFloatingBar extends StatelessWidget {
  const InkFloatingBar({
    super.key,
    required this.selected,
    required this.onSelect,
    this.actions,
  });
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;
  final InkBottomBarActions? actions;

  @override
  Widget build(BuildContext context) {
    final extras = actions == null || actions!.isEmpty ? null : actions;
    final compact =
        MediaQuery.sizeOf(context).width < InkBottomBarMetrics.compactWidth;
    final capsule = _Capsule(selected: selected, onSelect: onSelect);
    final Widget row = !compact
        ? Row(
            children: [
              Expanded(child: capsule),
              const SizedBox(width: InkBottomBarMetrics.gap),
              InkBottomBarActionsRow(actions: extras, slots: true),
            ],
          )
        : extras == null
        ? capsule
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              InkBottomBarActionsRow(actions: extras),
              const SizedBox(height: InkBottomBarMetrics.gap),
              capsule,
            ],
          );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: InkBottomBarMetrics.maxWidth,
        ),
        child: row,
      ),
    );
  }
}

class _Capsule extends StatelessWidget {
  const _Capsule({required this.selected, required this.onSelect});
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = InkoraTheme.brandColorOf(context);
    final height = InkBottomBarMetrics.heightOf(context);
    return InkOverlaySurface(
      stadium: true,
      child: SizedBox(
        height: height,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: InkSpace.xs),
          child: Row(
            children: [
              for (final destination in InkNavDestination.tabs)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: destination == selected,
                    label: context.tr(destination.label),
                    excludeSemantics: true,
                    onTap: () => onSelect(destination),
                    child: Tooltip(
                      message: context.tr(destination.label),
                      // The whole capsule height is the target; the selected
                      // pill is painted a little inside it.
                      child: InkWell(
                        key: destination.key,
                        customBorder: const StadiumBorder(),
                        // The selected pill is the feedback: no grey halo
                        // around it while pressing.
                        overlayColor: const WidgetStatePropertyAll(
                          Colors.transparent,
                        ),
                        splashFactory: NoSplash.splashFactory,
                        onTap: () => onSelect(destination),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            vertical: InkSpace.xs,
                          ),
                          child: AnimatedContainer(
                            duration: _indicatorDuration(context),
                            curve: Curves.easeOutCubic,
                            decoration: ShapeDecoration(
                              shape: const StadiumBorder(),
                              color: destination == selected
                                  ? brand.withValues(alpha: .17)
                                  : null,
                            ),
                            child: Center(
                              child: Icon(
                                destination.icon,
                                size: 24,
                                color: destination == selected
                                    ? brand
                                    : scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Material style: a bar attached to the bottom with an icon and a label per
/// destination. It consumes the system inset; labels wrap at large text.
class InkAttachedBar extends StatelessWidget {
  const InkAttachedBar({
    super.key,
    required this.selected,
    required this.onSelect,
  });
  final InkNavDestination selected;
  final ValueChanged<InkNavDestination> onSelect;

  /// Smallest height above the system inset.
  static const double minHeight = 64;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = InkoraTheme.brandColorOf(context);
    return Material(
      color: scheme.surfaceContainer,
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
                  for (final destination in InkNavDestination.tabs)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: destination == selected,
                        excludeSemantics: true,
                        label: context.tr(destination.label),
                        onTap: () => onSelect(destination),
                        child: InkWell(
                          key: destination.key,
                          onTap: () => onSelect(destination),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: InkSpace.xs,
                              vertical: InkSpace.sm,
                            ),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AnimatedContainer(
                                  key: ValueKey(
                                    'nav-indicator-${destination.name}',
                                  ),
                                  duration: _indicatorDuration(context),
                                  curve: Curves.easeOutCubic,
                                  height: 32,
                                  constraints: const BoxConstraints(
                                    maxWidth: 68,
                                  ),
                                  decoration: ShapeDecoration(
                                    shape: const StadiumBorder(),
                                    color: brand.withValues(
                                      alpha: destination == selected ? .17 : 0,
                                    ),
                                  ),
                                  child: Center(
                                    child: Icon(
                                      destination.icon,
                                      size: 23,
                                      color: destination == selected
                                          ? brand
                                          : scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: InkSpace.xs),
                                FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    context.tr(destination.label),
                                    maxLines: 1,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(
                                          color: destination == selected
                                              ? scheme.primary
                                              : scheme.onSurfaceVariant,
                                          fontWeight: destination == selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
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

Duration _indicatorDuration(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context) ? Duration.zero : InkoraMotion.tab;
