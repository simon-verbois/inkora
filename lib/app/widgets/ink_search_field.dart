import 'dart:math' as math;

import 'package:go_router/go_router.dart';

import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_surface.dart';

/// Lets the owner of an [InkSearchField] open its bar from elsewhere (a button
/// of the bottom bar), while the field itself stays where the page mounts it.
class InkSearchHandle {
  VoidCallback? _open;
  VoidCallback? _close;

  /// Focus of the control that opens the bar (the bottom bar's search
  /// button), restored when the bar closes. The bar outlives the page that
  /// registered it by a frame, so the node is left to the garbage collector.
  final focusNode = FocusNode(debugLabel: 'search button');

  /// Opens and focuses the search bar; does nothing once the field is gone.
  void open() => _open?.call();

  /// Closes the bar and clears its query; does nothing once the field is gone.
  void close() => _close?.call();
}

/// Local search starts as an icon. Opening it floats a clean search bar over
/// the top of the screen, covering the header without moving or resizing
/// anything beneath it; with [centered] (no header, the button lives in the
/// bottom bar) it opens a card at the top of the screen over a dimmed veil,
/// whose [resultsBuilder] lists the matches inside the card. Its owner keeps the
/// debounced query; opening/closing affects only this control, and closing
/// clears the query.
class InkSearchField extends StatefulWidget {
  const InkSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.leadingActions = const [],
    this.triggerKey = const Key('open-search'),
    this.fieldKey = const Key('expanded-search'),
    this.barWidth,
    this.handle,
    this.showTrigger = true,
    this.centered = false,
    this.resultsBuilder,
  });
  final TextEditingController controller;

  /// Matches shown inside the [centered] card while the query is not empty.
  /// Rebuilt with the owner; it should be shrink-wrapped (it sits in a
  /// flexible slot of the card).
  final WidgetBuilder? resultsBuilder;

  /// Opens the bar on request; pair it with `showTrigger: false` when another
  /// control (the bottom bar) holds the search button.
  final InkSearchHandle? handle;

  /// False draws no icon.
  final bool showTrigger;

  /// The overlay floats centred at the top of the screen, below the status
  /// bar, instead of covering a header.
  final bool centered;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final Key triggerKey;
  final Key fieldKey;

  /// Fixed bar width anchored to the leading edge (a side pane); by default
  /// the bar spans the screen up to [maxBarWidth], centred.
  final double? barWidth;

  /// Header actions shown before the search icon. They stay mounted (and keep
  /// their state) while the overlay covers them.
  final List<Widget> leadingActions;

  /// Widest the overlay bar grows on large windows.
  static const double maxBarWidth = 640;

  @override
  State<InkSearchField> createState() => _InkSearchFieldState();
}

class _InkSearchFieldState extends State<InkSearchField>
    with SingleTickerProviderStateMixin {
  final _focus = FocusNode();
  final _triggerFocus = FocusNode();
  final _portal = OverlayPortalController();
  late final AnimationController _reveal = AnimationController(
    vsync: this,
    duration: InkoraMotion.fast,
    reverseDuration: InkoraMotion.fastReverse,
  );
  bool _open = false;
  GoRouter? _router;
  String? _openedAt;

  @override
  void initState() {
    super.initState();
    widget.handle?._open = _openBar;
    widget.handle?._close = _close;
    _open = widget.controller.text.isNotEmpty;
    if (_open) {
      _reveal.value = 1;
      // Restored query (rotation, state reuse): show the bar without focus.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _open) _portal.show();
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final router = GoRouter.maybeOf(context);
    if (router != _router) {
      _router?.routerDelegate.removeListener(_routeChanged);
      _router = router;
      router?.routerDelegate.addListener(_routeChanged);
    }
  }

  String? get _location {
    final configuration = _router?.routerDelegate.currentConfiguration;
    if (configuration == null) return null;
    return '${configuration.matches.length}:${configuration.last.matchedLocation}';
  }

  /// A result opened another page: the card must not stay above it.
  void _routeChanged() {
    if (!_open || !widget.centered || _location == _openedAt) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_open) return;
      _focus.unfocus();
      widget.onClear();
      setState(() => _open = false);
      _reveal.value = 0;
      _portal.hide();
    });
  }

  @override
  void didUpdateWidget(InkSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      if (oldWidget.handle?._open == _openBar) {
        oldWidget.handle?._open = null;
        oldWidget.handle?._close = null;
      }
      widget.handle?._open = _openBar;
      widget.handle?._close = _close;
    }
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_routeChanged);
    final handle = widget.handle;
    if (handle?._open == _openBar) {
      handle?._open = null;
      handle?._close = null;
    }
    _reveal.dispose();
    _focus.dispose();
    _triggerFocus.dispose();
    super.dispose();
  }

  void _openBar() {
    if (_open) return;
    setState(() => _open = true);
    _openedAt = _location;
    _portal.show();
    final animate = !MediaQuery.disableAnimationsOf(context);
    if (animate) {
      _reveal.forward();
    } else {
      _reveal.value = 1;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open && _focus.context != null) _focus.requestFocus();
    });
  }

  Future<void> _close() async {
    if (!_open) return;
    _focus.unfocus();
    widget.onClear();
    setState(() => _open = false);
    final animate = !MediaQuery.disableAnimationsOf(context);
    if (animate) await _reveal.reverse();
    if (!mounted || _open) return;
    _reveal.value = 0;
    _portal.hide();
    // The covered trigger rejoins focus traversal on the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = widget.showTrigger
          ? _triggerFocus
          : widget.handle?.focusNode;
      if (mounted && !_open && target?.context != null) {
        target!.requestFocus();
      }
    });
  }

  Widget _bar(BuildContext context, OverlayChildLayoutInfo info) {
    // Sit exactly over the header band: centred on the search icon.
    final anchor = info.childPaintTransform.getTranslation();
    final centre = anchor.y + info.childSize.height / 2;
    final top = (centre - kToolbarHeight / 2).clamp(
      0.0,
      info.overlaySize.height,
    );
    final width = info.overlaySize.width;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final fixed = widget.barWidth;
    // Grow from the search icon across the header: toward the screen's
    // leading edge, up to [InkSearchField.maxBarWidth]; a side pane's bar
    // keeps its fixed width at the leading edge instead.
    final trailing = rtl
        ? anchor.x - InkSpace.sm
        : anchor.x + info.childSize.width + InkSpace.sm;
    var start = fixed == null
        ? (rtl ? trailing : trailing - InkSearchField.maxBarWidth)
        : (rtl ? width - InkSpace.md - fixed : InkSpace.md);
    var end = fixed == null
        ? (rtl ? trailing + InkSearchField.maxBarWidth : trailing)
        : start + fixed;
    start = start.clamp(InkSpace.md, width - InkSpace.md);
    end = end.clamp(start, width - InkSpace.md);
    return Stack(
      children: [
        Positioned(
          top: top,
          left: start,
          width: end - start,
          child: _panel(context),
        ),
      ],
    );
  }

  /// The search overlay of a page without a header: a dimmed veil
  /// over the whole screen and a card at the top holding the field and, once
  /// there is a query, the page's results. A tap on the veil closes it.
  Widget _centeredOverlay(BuildContext context) {
    // The root overlay starts at the screen's top edge, above the status bar.
    final view = MediaQueryData.fromView(View.of(context));
    const margin = InkSpace.md - 4;
    final bottom = math.max(view.viewInsets.bottom, view.padding.bottom);
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: _reveal,
            builder: (context, _) => ExcludeSemantics(
              child: GestureDetector(
                key: const Key('search-veil'),
                behavior: HitTestBehavior.opaque,
                onTap: _close,
                child: ColoredBox(
                  color: Colors.black.withValues(alpha: 0.4 * _reveal.value),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          top: view.padding.top + InkSpace.sm,
          left: margin,
          right: margin,
          bottom: bottom + margin,
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: InkSearchField.maxBarWidth,
              ),
              child: _card(context),
            ),
          ),
        ),
      ],
    );
  }

  /// The raised card: a pill-shaped field, then the results when there are any.
  Widget _card(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final curve = CurvedAnimation(parent: _reveal, curve: Curves.easeOutCubic);
    final results = widget.resultsBuilder;
    return FadeTransition(
      opacity: curve,
      child: ScaleTransition(
        scale: Tween(begin: 0.96, end: 1.0).animate(curve),
        alignment: Alignment.topCenter,
        child: FocusTraversalGroup(
          child: Material(
            key: const Key('search-overlay'),
            color: scheme.surfaceContainerLowest,
            surfaceTintColor: Colors.transparent,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            shape: const RoundedRectangleBorder(borderRadius: InkRadius.large),
            child: ListenableBuilder(
              listenable: widget.controller,
              builder: (context, _) {
                final showResults =
                    results != null && widget.controller.text.trim().isNotEmpty;
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(InkSpace.md - 4),
                      child: _pill(context),
                    ),
                    if (showResults) Flexible(child: results(context)),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// The tinted, outlined, fully rounded input of the card.
  Widget _pill(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      // Same corner radius as the card, and no outline on either.
      decoration: ShapeDecoration(
        color: scheme.surfaceContainerHigh,
        shape: const RoundedRectangleBorder(borderRadius: InkRadius.large),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: kToolbarHeight),
        child: _fieldRow(context, large: true),
      ),
    );
  }

  Widget _fieldRow(BuildContext context, {required bool large}) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(start: InkSpace.lg),
          child: Icon(
            InkIcons.magnifyingGlass,
            size: 20,
            color: large ? scheme.onSurfaceVariant : null,
          ),
        ),
        Expanded(
          child: TextField(
            key: widget.fieldKey,
            controller: widget.controller,
            focusNode: _focus,
            textAlignVertical: TextAlignVertical.center,
            textInputAction: TextInputAction.search,
            onChanged: widget.onChanged,
            onSubmitted: (_) => _focus.unfocus(),
            decoration: InputDecoration(
              filled: false,
              isDense: true,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: context.tr(widget.hint),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: InkSpace.md,
                vertical: InkSpace.md,
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('close-search'),
          tooltip: context.tr('Clear search'),
          color: scheme.onSurfaceVariant,
          style: IconButton.styleFrom(
            minimumSize: Size.square(InkoraLayout.touchTargetOf(context)),
          ),
          onPressed: _close,
          icon: const Icon(InkIcons.x, size: 20),
        ),
        const SizedBox(width: InkSpace.xs),
      ],
    );
  }

  Widget _panel(BuildContext context) => FadeTransition(
    opacity: CurvedAnimation(parent: _reveal, curve: Curves.easeOut),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kToolbarHeight),
      child: FocusTraversalGroup(
        child: InkSurface(
          key: const Key('search-overlay'),
          child: _fieldRow(context, large: false),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final trigger = !widget.showTrigger
        ? const SizedBox.shrink()
        : ExcludeSemantics(
            excluding: _open,
            child: ExcludeFocus(
              excluding: _open,
              child: IconButton(
                key: widget.triggerKey,
                focusNode: _triggerFocus,
                tooltip: context.tr(widget.hint),
                onPressed: _openBar,
                icon: const Icon(InkIcons.magnifyingGlass),
              ),
            ),
          );
    return PopScope(
      // Back closes the overlay first, before leaving the screen.
      canPop: !_open,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Covered controls stay mounted but leave focus and accessibility
          // traversal while the overlay owns the header.
          for (final action in widget.leadingActions)
            ExcludeSemantics(
              excluding: _open,
              child: ExcludeFocus(excluding: _open, child: action),
            ),
          if (widget.centered)
            OverlayPortal(
              controller: _portal,
              overlayLocation: OverlayChildLocation.rootOverlay,
              overlayChildBuilder: _centeredOverlay,
              child: trigger,
            )
          else
            OverlayPortal.overlayChildLayoutBuilder(
              controller: _portal,
              overlayChildBuilder: _bar,
              child: trigger,
            ),
        ],
      ),
    );
  }
}

/// Search in a screen header: [actions] then the search icon, whose overlay
/// covers the whole header while open.
class InkHeaderSearch extends StatelessWidget {
  const InkHeaderSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.actions = const [],
    this.triggerKey = const Key('open-search'),
    this.fieldKey = const Key('expanded-search'),
    this.handle,
    this.showTrigger = true,
    this.centered = false,
    this.resultsBuilder,
  });
  final WidgetBuilder? resultsBuilder;
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final List<Widget> actions;
  final InkSearchHandle? handle;
  final bool showTrigger;
  final bool centered;
  final Key triggerKey;
  final Key fieldKey;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: InkSpace.sm),
    child: InkSearchField(
      controller: controller,
      hint: hint,
      onChanged: onChanged,
      onClear: onClear,
      leadingActions: actions,
      triggerKey: triggerKey,
      fieldKey: fieldKey,
      handle: handle,
      showTrigger: showTrigger,
      centered: centered,
      resultsBuilder: resultsBuilder,
    ),
  );
}

/// The results list of a search card: an optional count label, then rows
/// separated by hairlines. Shrink-wrapped, so the card grows with its content
/// up to the space left above the keyboard.
class InkSearchResults extends StatelessWidget {
  const InkSearchResults({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.label,
    this.controller,
  });
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Small heading above the rows, such as "12 books".
  final String? label;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (label != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              InkSpace.lg,
              InkSpace.sm,
              InkSpace.lg,
              InkSpace.sm,
            ),
            child: Text(
              label!.toUpperCase(),
              key: const Key('search-results-label'),
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                letterSpacing: 1.2,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        const Divider(height: 1),
        Flexible(
          child: ListView.separated(
            key: const Key('search-results'),
            controller: controller,
            shrinkWrap: true,
            padding: EdgeInsets.zero,
            itemCount: itemCount,
            itemBuilder: itemBuilder,
            separatorBuilder: (_, _) => const Divider(height: 1),
          ),
        ),
      ],
    );
  }
}
