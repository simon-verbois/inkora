import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_surface.dart';

/// Lets the owner of an [InkSearchField] open its bar from elsewhere (a button
/// of the bottom bar), while the field itself stays in the header.
class InkSearchHandle {
  VoidCallback? _open;

  /// Opens and focuses the search bar; does nothing once the field is gone.
  void open() => _open?.call();
}

/// Local search starts as an icon. Opening it floats a clean search bar over
/// the top of the screen, covering the header without moving or resizing
/// anything beneath it. Its owner keeps the debounced query; opening/closing
/// affects only this control, and closing clears the query.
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
  });
  final TextEditingController controller;

  /// Opens the bar on request; pair it with `showTrigger: false` when another
  /// control (the bottom bar) holds the search button.
  final InkSearchHandle? handle;

  /// False draws no icon: the overlay still anchors at the header's end.
  final bool showTrigger;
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

  @override
  void initState() {
    super.initState();
    widget.handle?._open = _openBar;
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
  void didUpdateWidget(InkSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.handle != widget.handle) {
      if (oldWidget.handle?._open == _openBar) oldWidget.handle?._open = null;
      widget.handle?._open = _openBar;
    }
  }

  @override
  void dispose() {
    if (widget.handle?._open == _openBar) widget.handle?._open = null;
    _reveal.dispose();
    _focus.dispose();
    _triggerFocus.dispose();
    super.dispose();
  }

  void _openBar() {
    if (_open) return;
    setState(() => _open = true);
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
      if (mounted && !_open && _triggerFocus.context != null) {
        _triggerFocus.requestFocus();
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
    final scheme = Theme.of(context).colorScheme;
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
          child: FadeTransition(
            opacity: CurvedAnimation(parent: _reveal, curve: Curves.easeOut),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: kToolbarHeight),
              child: FocusTraversalGroup(
                child: InkSurface(
                  key: const Key('search-overlay'),
                  child: Row(
                    children: [
                      const Padding(
                        padding: EdgeInsetsDirectional.only(start: InkSpace.lg),
                        child: Icon(InkIcons.magnifyingGlass, size: 20),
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
                          minimumSize: Size.square(
                            InkoraLayout.touchTargetOf(context),
                          ),
                        ),
                        onPressed: _close,
                        icon: const Icon(InkIcons.x, size: 20),
                      ),
                      const SizedBox(width: InkSpace.xs),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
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
        OverlayPortal.overlayChildLayoutBuilder(
          controller: _portal,
          overlayChildBuilder: _bar,
          child: !widget.showTrigger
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
                ),
        ),
      ],
    ),
  );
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
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final List<Widget> actions;
  final InkSearchHandle? handle;
  final bool showTrigger;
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
    ),
  );
}
