import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_divider.dart';
import 'ink_filter_group.dart';

export 'ink_search_field.dart';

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
                  padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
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
    this.row = false,
  });

  /// Shows the button as a full-width row of an [InkFilterGroup] (title and
  /// current choice) instead of an icon with its short label.
  final bool row;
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
      popUpAnimationStyle: InkoraMotion.fastStyle(context),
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
      child: row
          ? InkFilterRowFace(
              icon: InkIcons.sortAscending,
              title: 'Sort',
              value: current == null ? null : context.tr(current.short),
            )
          : ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: InkoraLayout.touchTargetOf(context),
                minWidth: InkoraLayout.touchTargetOf(context),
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
