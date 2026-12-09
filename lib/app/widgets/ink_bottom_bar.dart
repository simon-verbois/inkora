import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';
import 'ink_feedback.dart';
import 'ink_surface.dart';

/// The three primary destinations of the bottom bar (Settings and About live in
/// the profile menu). Each opens above Home, so
/// Back (and the Libraries destination) restores the retained catalogue.
enum InkNavDestination {
  libraries('/', InkIcons.books, 'Libraries', Key('open-libraries')),
  downloads(
    '/downloads',
    InkIcons.downloadSimple,
    'Downloads',
    ValueKey('open-downloads'),
  ),
  history(
    '/history',
    InkIcons.clockCounterClockwise,
    'History',
    Key('reading-history-action'),
  );

  const InkNavDestination(this.path, this.icon, this.label, this.key);
  final String path;
  final IconData icon;

  /// Source message: the visible label (attached bar) and the accessible name.
  final String label;
  final Key key;

  /// The destination a location belongs to; null hides the bar (details,
  /// settings sections, readers), which keep their own Back.
  static InkNavDestination? of(String path) =>
      values.where((value) => value.path == path).firstOrNull;
}

/// What the visible page adds beside the destinations: its search and filters.
/// A null callback hides that action.
@immutable
class InkBottomBarActions {
  const InkBottomBarActions({
    this.onSearch,
    this.searchLabel = 'Search',
    this.searchKey = const Key('open-search'),
    this.onFilters,
    this.filtersActive = false,
    this.filtersKey = const Key('catalogue-floating-filters'),
  });
  final VoidCallback? onSearch;

  /// Source message naming the search action.
  final String searchLabel;
  final Key searchKey, filtersKey;
  final VoidCallback? onFilters;

  /// Shows the badge: a filter is applied to the page.
  final bool filtersActive;

  bool get isEmpty => onSearch == null && onFilters == null;

  @override
  bool operator ==(Object other) =>
      other is InkBottomBarActions &&
      other.onSearch == onSearch &&
      other.searchLabel == searchLabel &&
      other.searchKey == searchKey &&
      other.onFilters == onFilters &&
      other.filtersActive == filtersActive &&
      other.filtersKey == filtersKey;

  @override
  int get hashCode => Object.hash(
    onSearch,
    searchLabel,
    searchKey,
    onFilters,
    filtersActive,
    filtersKey,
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
  });
  final InkBottomBarActions actions;
  final Widget child;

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
      if (_visible) {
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
    if (oldWidget.actions != widget.actions) _sync();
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
  static const double margin = InkSpace.md;

  /// Widest the floating bar and the attached bar's items grow.
  static const double maxWidth = 560;

  /// Gap between the capsule and its round actions.
  static const double gap = InkSpace.sm;

  /// Below this window width the actions float above the capsule instead of
  /// beside it, so every destination keeps its 48 dp target.
  static const double compactWidth = 360;

  /// Painted height of the capsule and of the round actions.
  static double heightOf(BuildContext context) =>
      InkoraLayout.touchTargetOf(context) + 2 * InkSpace.xs;

  /// Room the floating capsule takes above the system inset.
  static double floatingReserve(BuildContext context, {required bool actions}) {
    final width = MediaQuery.sizeOf(context).width;
    final stacked = actions && width < compactWidth;
    return heightOf(context) * (stacked ? 2 : 1) +
        (stacked ? gap : 0) +
        2 * margin;
  }

  /// Room the attached bar's floating actions take above the content bottom.
  static double attachedActionsReserve(BuildContext context) =>
      heightOf(context) + 2 * InkSpace.lg;
}

/// Width from the screen edge to the inner edge of the floating actions, for
/// [InkNotificationClearance]: margin, two round actions and the gaps.
double inkBottomBarActionsEnd(
  BuildContext context,
  InkBottomBarActions actions,
) {
  final count =
      (actions.onSearch != null ? 1 : 0) + (actions.onFilters != null ? 1 : 0);
  final size = InkBottomBarMetrics.heightOf(context);
  return InkSpace.lg +
      count * size +
      (count - 1) * InkBottomBarMetrics.gap +
      InkSpace.md;
}

/// Round search and filters actions of the page.
class InkBottomBarActionsRow extends StatelessWidget {
  const InkBottomBarActionsRow({super.key, required this.actions});
  final InkBottomBarActions actions;

  @override
  Widget build(BuildContext context) {
    final size = InkBottomBarMetrics.heightOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      key: const Key('catalogue-floating-actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (actions.onSearch != null)
          InkOverlaySurface(
            circular: true,
            child: IconButton(
              key: actions.searchKey,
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
          ),
        if (actions.onSearch != null && actions.onFilters != null)
          const SizedBox(width: InkBottomBarMetrics.gap),
        if (actions.onFilters != null)
          Badge(
            isLabelVisible: actions.filtersActive,
            child: Material(
              color: scheme.primary,
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadius.all(Radius.circular(20)),
              ),
              clipBehavior: Clip.antiAlias,
              child: IconButton(
                key: actions.filtersKey,
                tooltip: context.tr('Filters'),
                onPressed: actions.onFilters,
                style: IconButton.styleFrom(
                  fixedSize: Size.square(size),
                  backgroundColor: Colors.transparent,
                  foregroundColor: scheme.onPrimary,
                  shape: const RoundedRectangleBorder(
                    borderRadius: BorderRadius.all(Radius.circular(20)),
                  ),
                ),
                icon: const Icon(InkIcons.slidersHorizontal, size: 24),
              ),
            ),
          ),
      ],
    );
  }
}

/// One UI style: a floating capsule of icon destinations, with the page's
/// round actions beside it (above it in narrow windows).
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
    final stacked =
        extras != null &&
        MediaQuery.sizeOf(context).width < InkBottomBarMetrics.compactWidth;
    final capsule = _Capsule(selected: selected, onSelect: onSelect);
    final row = extras == null
        ? capsule
        : stacked
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              InkBottomBarActionsRow(actions: extras),
              const SizedBox(height: InkBottomBarMetrics.gap),
              capsule,
            ],
          )
        : Row(
            children: [
              Expanded(child: capsule),
              const SizedBox(width: InkBottomBarMetrics.gap),
              InkBottomBarActionsRow(actions: extras),
            ],
          );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: InkBottomBarMetrics.maxWidth,
        ),
        child: stacked
            ? Align(alignment: AlignmentDirectional.centerEnd, child: row)
            : row,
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
    final target = InkoraLayout.touchTargetOf(context);
    return InkOverlaySurface(
      stadium: true,
      child: Padding(
        padding: const EdgeInsets.all(InkSpace.xs),
        child: Row(
          children: [
            for (final destination in InkNavDestination.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: destination == selected,
                  label: context.tr(destination.label),
                  excludeSemantics: true,
                  onTap: () => onSelect(destination),
                  child: Tooltip(
                    message: context.tr(destination.label),
                    child: InkWell(
                      key: destination.key,
                      customBorder: const StadiumBorder(),
                      onTap: () => onSelect(destination),
                      child: Ink(
                        height: target,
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
          ],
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
                  for (final destination in InkNavDestination.values)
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
                          child: Stack(
                            alignment: Alignment.topCenter,
                            children: [
                              if (destination == selected)
                                Container(
                                  width: 26,
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: brand,
                                    borderRadius: InkRadius.round,
                                  ),
                                ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: InkSpace.xs,
                                  vertical: InkSpace.sm,
                                ),
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      destination.icon,
                                      size: 24,
                                      color: destination == selected
                                          ? brand
                                          : scheme.onSurfaceVariant,
                                    ),
                                    const SizedBox(height: InkSpace.xs),
                                    // One line that shrinks instead of breaking
                                    // a long word such as "Téléchargements".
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
                                              // Small text needs the stronger primary:
                                              // the light brand tint is too pale.
                                              color: destination == selected
                                                  ? scheme.primary
                                                  : scheme.onSurfaceVariant,
                                              fontWeight:
                                                  destination == selected
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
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
