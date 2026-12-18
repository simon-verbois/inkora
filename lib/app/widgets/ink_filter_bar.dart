import 'package:material_ui/material_ui.dart';

import '../icons/inkora_icons.dart';
import '../l10n/app_strings.dart';
import '../theme/inkora_motion.dart';
import '../theme/inkora_theme.dart';
import 'ink_filter_group.dart';

export 'ink_search_field.dart';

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
