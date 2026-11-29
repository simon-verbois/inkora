import 'ink_divider.dart';

import 'package:flutter/material.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';

/// The shared browse tools of catalogue, Home and Downloads:
/// an optional [leading] control (library selector or item count) beside a
/// expandable local [search] control, then one horizontally scrollable row of
/// filter [chips] followed by the active [sort], the advanced-filters button
/// with its active [filterCount] badge and extra [actions] (view toggles).
///
/// Windows at least 1000 logical pixels wide (after text scaling) fit both
/// rows into one. Owners keep their state; the bar only lays controls out, so
/// it rebuilds only when its owner does.
class InkFilterBar extends StatelessWidget {
  const InkFilterBar({
    super.key,
    required this.controlPrefix,
    this.leading,
    this.search,
    this.chips = const [],
    this.startChipsWhenCompact = false,
    this.compactChips,
    this.sort,
    this.filterCount,
    this.onFilters,
    this.actions = const [],
    this.padding = const EdgeInsets.fromLTRB(
      InkSpace.md,
      InkSpace.xs,
      InkSpace.sm,
      InkSpace.xs,
    ),
  });

  /// Prefix of the stable control keys (`<prefix>-chips`, `<prefix>-filters`).
  final String controlPrefix;
  final bool startChipsWhenCompact;

  /// A fitted alternative to the scrolling chip row in the narrow tools row.
  final Widget? compactChips;
  final Widget? leading, search, sort;
  final List<Widget> chips, actions;

  /// Active advanced filters; the button is omitted when [onFilters] is null.
  final int? filterCount;
  final VoidCallback? onFilters;
  final EdgeInsetsGeometry padding;

  /// Effective width from which the two rows share one line.
  static const wideWidth = 1000.0;

  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: LayoutBuilder(
      builder: (context, bounds) {
        final effectiveWidth =
            bounds.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final wide =
            effectiveWidth >= wideWidth ||
            (leading == null && search == null && effectiveWidth >= 600);
        final chipRow = chips.isEmpty
            ? const SizedBox.shrink()
            : InkChipRow(
                key: Key('$controlPrefix-chips'),
                alignment: !wide && startChipsWhenCompact
                    ? MainAxisAlignment.start
                    : MainAxisAlignment.center,
                children: chips,
              );
        // The sort label may shrink (ellipsis) so the chips keep most of the
        // row; the chip row always takes the remaining width.
        final sortButton = sort == null
            ? null
            : ConstrainedBox(
                constraints: BoxConstraints(maxWidth: bounds.maxWidth * .35),
                child: sort,
              );
        final buttons = <Widget>[
          if (onFilters != null)
            InkFilterButton(
              key: Key('$controlPrefix-filters'),
              count: filterCount ?? 0,
              onPressed: onFilters!,
            ),
          ...actions,
        ];
        if (wide) {
          // Equal side slots keep filters centered on the whole toolbar,
          // independently of the selector and trailing action widths.
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.max,
                  children: [
                    if (leading != null) Flexible(child: leading!),
                    if (leading != null && search != null)
                      const SizedBox(width: InkSpace.sm),
                    if (search != null) Flexible(child: search!),
                  ],
                ),
              ),
              Expanded(flex: 4, child: chipRow),
              Expanded(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.max,
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [?sortButton, ...buttons],
                ),
              ),
            ],
          );
        }
        if (compactChips != null && effectiveWidth < 600) {
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: compactChips,
                ),
              ),
              if (leading != null)
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: bounds.maxWidth * .23),
                  child: leading,
                ),
              ?sortButton,
              ...buttons,
            ],
          );
        }
        // Compact windows give filters a full-width centered row. Search,
        // sort and actions share the other row so they cannot offset it.
        final rows = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null ||
                search != null ||
                sortButton != null ||
                buttons.isNotEmpty)
              Row(
                children: [
                  if (leading != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: bounds.maxWidth * .4,
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: 1,
                        child: leading,
                      ),
                    ),
                  if (leading != null && search != null)
                    const SizedBox(width: InkSpace.xs),
                  if (search != null)
                    Expanded(child: search!)
                  else
                    const Spacer(),
                  if (sortButton != null) Flexible(child: sortButton),
                  ...buttons,
                ],
              ),
            if (chips.isNotEmpty) chipRow,
          ],
        );
        return rows;
      },
    ),
  );
}

/// Horizontally scrollable chips with the shared spacing. Never wraps or
/// scales labels; overflowing chips scroll.
class InkChipRow extends StatelessWidget {
  const InkChipRow({
    super.key,
    required this.children,
    this.alignment = MainAxisAlignment.center,
    this.fillWidth = true,
  });
  final MainAxisAlignment alignment;
  final List<Widget> children;
  final bool fillWidth;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) => SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: ConstrainedBox(
        constraints: BoxConstraints(minWidth: fillWidth ? bounds.maxWidth : 0),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: alignment,
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(width: InkSpace.xs + 2),
              children[i],
            ],
          ],
        ),
      ),
    ),
  );
}

/// One filter choice. Exclusive choices ([toggle] false) show no checkmark;
/// independent toggles (Downloaded) show one when selected. [label] is a
/// source message.
class InkFilterChip extends StatelessWidget {
  const InkFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
    this.toggle = false,
    this.showLabel = false,
    this.translate = true,
    this.icon,
  });
  final String label;
  final IconData? icon;
  final bool selected, toggle;
  final bool showLabel;

  /// False for server-owned values (genres, authors) that are never translated.
  final bool translate;
  final VoidCallback onSelected;
  @override
  Widget build(BuildContext context) {
    final text = translate ? LText(label) : Text(label);
    if (icon != null && !showLabel) {
      final name = translate ? context.tr(label) : label;
      return Semantics(
        label: selected ? null : name,
        selected: selected,
        button: true,
        child: selected
            ? FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, InkoraLayout.controlHeight),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                onPressed: onSelected,
                icon: Icon(icon, size: 22),
                label: text,
              )
            : IconButton.filledTonal(
                tooltip: name,
                isSelected: selected,
                onPressed: onSelected,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(InkoraLayout.controlHeight),
                  tapTargetSize: MaterialTapTargetSize.padded,
                  backgroundColor: selected
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : Colors.transparent,
                ),
                icon: Icon(icon, size: 22),
              ),
      );
    }
    return toggle
        ? FilterChip(
            avatar: icon == null ? null : Icon(icon, size: 20),
            label: text,
            selected: selected,
            onSelected: (_) => onSelected(),
          )
        : ChoiceChip(
            avatar: icon == null ? null : Icon(icon, size: 20),
            label: text,
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => onSelected(),
          );
  }
}

/// Thin separator between exclusive chips and independent toggles.
class InkChipDivider extends StatelessWidget {
  const InkChipDivider({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 24,
    child: InkVerticalDivider(
      width: InkSpace.sm,
      thickness: 1,
      color: InkoraColors.of(context).border,
    ),
  );
}

/// Compact browse tools with native Back dismissal.
class InkToolsMenu extends StatefulWidget {
  const InkToolsMenu({
    super.key,
    required this.children,
    this.active = false,
    this.buttonBuilder,
    this.menuStyle,
    this.alignmentOffset = Offset.zero,
  });
  final List<Widget> children;
  final bool active;
  final Widget Function(BuildContext, MenuController)? buttonBuilder;
  final MenuStyle? menuStyle;
  final Offset alignmentOffset;
  @override
  State<InkToolsMenu> createState() => _InkToolsMenuState();
}

/// MenuAnchor does not push a route. Guard Back while it is open so Android
/// dismisses the menu and its submenus without leaving the catalogue.
class _InkToolsMenuState extends State<InkToolsMenu> {
  final _controller = MenuController();
  bool _open = false, _disposing = false;

  void _changed(bool open) {
    if (!_disposing && mounted && open != _open) setState(() => _open = open);
  }

  @override
  void dispose() {
    _disposing = true;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_open,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _open) _controller.close();
    },
    child: MenuAnchor(
      controller: _controller,
      style: widget.menuStyle,
      alignmentOffset: widget.alignmentOffset,
      useRootOverlay: true,
      onOpen: () => _changed(true),
      onClose: () => _changed(false),
      menuChildren: widget.children,
      builder: (context, controller, _) =>
          widget.buttonBuilder?.call(context, controller) ??
          IconButton(
            key: const Key('catalogue-tools-menu'),
            tooltip: context.tr('More'),
            onPressed: () =>
                controller.isOpen ? controller.close() : controller.open(),
            icon: Badge(
              isLabelVisible: widget.active,
              child: const Icon(InkIcons.list),
            ),
          ),
    ),
  );
}

/// A sort choice: full menu [label] and the [short] label shown on the button.
typedef InkSortOption<T> = ({T value, String label, String short});

/// Sort button showing the active sort as text; its menu checks the current
/// option. Labels are source messages.
class InkSortButton<T> extends StatelessWidget {
  const InkSortButton({
    super.key,
    required this.value,
    required this.options,
    required this.onSelected,
    this.tooltip = 'Sort catalogue',
  });
  final T value;
  final List<InkSortOption<T>> options;
  final ValueChanged<T> onSelected;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final current = options
        .where((option) => option.value == value)
        .firstOrNull;
    final showLabel =
        MediaQuery.sizeOf(context).width >= 600 ||
        MediaQuery.textScalerOf(context).scale(1) <= 1.5;
    return PopupMenuButton<T>(
      tooltip: context.tr(tooltip),
      position: PopupMenuPosition.under,
      offset: const Offset(0, 4),
      useRootNavigator: true,
      popUpAnimationStyle: MediaQuery.disableAnimationsOf(context)
          ? AnimationStyle.noAnimation
          : const AnimationStyle(duration: InkoraMotion.tab),
      constraints: BoxConstraints(
        minWidth: 240,
        maxWidth: (MediaQuery.sizeOf(context).width - 32).clamp(240, 320),
        maxHeight: (MediaQuery.sizeOf(context).height * .6).clamp(48, 360),
      ),
      onSelected: (selected) {
        if (selected != value) onSelected(selected);
      },
      itemBuilder: (_) => [
        for (final option in options)
          CheckedPopupMenuItem<T>(
            value: option.value,
            checked: option.value == value,
            child: LText(option.label),
          ),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: InkoraLayout.touchTarget,
          minWidth: InkoraLayout.touchTarget,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: InkSpace.sm),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(InkIcons.sortAscending, size: 18),
              if (current != null && showLabel) ...[
                const SizedBox(width: InkSpace.xs),
                Flexible(
                  child: LText(
                    current.short,
                    key: const Key('sort-label'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Advanced filters button with a badge counting active advanced filters.
class InkFilterButton extends StatelessWidget {
  const InkFilterButton({
    super.key,
    required this.count,
    required this.onPressed,
  });
  final int count;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.tr('Filters'),
    isSelected: count > 0,
    onPressed: onPressed,
    icon: Badge(
      isLabelVisible: count > 0,
      label: Text('$count', key: const Key('filter-count')),
      child: const Icon(InkIcons.slidersHorizontal, size: 20),
    ),
  );
}

/// Local search starts as an icon and expands with keyboard focus. Its owner
/// keeps the debounced query; opening/closing affects only this control.
class InkSearchField extends StatefulWidget {
  const InkSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.showPrefixIcon = true,
    this.expandedWidth = 280,
    this.leadingActions = const [],
    this.coverActions = false,
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool showPrefixIcon;
  final double expandedWidth;
  final List<Widget> leadingActions;
  final bool coverActions;

  @override
  State<InkSearchField> createState() => _InkSearchFieldState();
}

class _InkSearchFieldState extends State<InkSearchField> {
  final _focus = FocusNode();
  final _triggerFocus = FocusNode();
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _open = widget.controller.text.isNotEmpty;
  }

  @override
  void dispose() {
    _focus.dispose();
    _triggerFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_open) {
      _focus.unfocus();
      widget.onClear();
    }
    setState(() => _open = !_open);
    final opening = _open;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _open != opening) return;
      final target = opening ? _focus : _triggerFocus;
      if (target.context != null) target.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final child = !_open
        ? IconButton(
            key: const Key('open-search'),
            focusNode: _triggerFocus,
            tooltip: context.tr(widget.hint),
            onPressed: _toggle,
            icon: const Icon(InkIcons.magnifyingGlass),
          )
        : SizedBox(
            width: widget.expandedWidth,
            child: ListenableBuilder(
              listenable: _focus,
              builder: (context, child) => Stack(
                children: [
                  Positioned.fill(
                    top:
                        (InkoraLayout.touchTarget -
                            InkoraLayout.controlHeight) /
                        2,
                    bottom:
                        (InkoraLayout.touchTarget -
                            InkoraLayout.controlHeight) /
                        2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: Theme.of(context).inputDecorationTheme.fillColor,
                        borderRadius: InkRadius.large,
                        border: Border.all(
                          color: _focus.hasFocus
                              ? Theme.of(context).colorScheme.primary
                              : InkoraColors.of(context).border,
                          width: _focus.hasFocus ? 2 : 1,
                        ),
                      ),
                    ),
                  ),
                  child!,
                ],
              ),
              child: TextField(
                key: const Key('expanded-search'),
                controller: widget.controller,
                focusNode: _focus,
                textAlignVertical: TextAlignVertical.center,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  constraints: const BoxConstraints(
                    minHeight: InkoraLayout.touchTarget,
                  ),
                  hintText: context.tr(widget.hint),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  prefixIcon: widget.showPrefixIcon
                      ? const Icon(InkIcons.magnifyingGlass, size: 18)
                      : null,
                  suffixIcon: IconButton(
                    tooltip: context.tr('Clear search'),
                    onPressed: _toggle,
                    icon: const Icon(InkIcons.x, size: 18),
                  ),
                ),
                onChanged: widget.onChanged,
              ),
            ),
          );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Keep the actions mounted across search/rotation, but remove covered
        // controls from painting, hit testing and accessibility traversal.
        for (final action in widget.leadingActions)
          Offstage(
            offstage: _open && widget.coverActions,
            child: ExcludeFocus(
              excluding: _open && widget.coverActions,
              child: action,
            ),
          ),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            widthFactor: 1,
            child: MediaQuery.disableAnimationsOf(context)
                ? child
                : AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: AlignmentDirectional.centerEnd,
                    child: child,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Search in a screen header, bounded to leave room for its title on phones.
/// The expanded field takes the place of [actions] in both orientations.
class InkHeaderSearch extends StatelessWidget {
  const InkHeaderSearch({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
    required this.onClear,
    this.compact = false,
    this.actions = const [],
  });
  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool compact;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final window = MediaQuery.sizeOf(context);
    final landscape = window.width > window.height;
    final maxWidth = (window.width - 180).clamp(48.0, 640.0);
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: landscape
              ? maxWidth.clamp(
                  (actions.length + 1) * InkoraLayout.touchTarget,
                  double.infinity,
                )
              : (window.width - 180).clamp(48.0, 280.0) +
                    actions.length * InkoraLayout.touchTarget,
        ),
        child: InkSearchField(
          controller: controller,
          hint: hint,
          onChanged: onChanged,
          onClear: onClear,
          showPrefixIcon: !compact,
          expandedWidth: landscape ? maxWidth : 280,
          leadingActions: actions,
          coverActions: true,
        ),
      ),
    );
  }
}
