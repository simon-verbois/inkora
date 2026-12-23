import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/ink_feedback.dart';
import '../../../app/widgets/ink_filter_bar.dart';
import 'browse_floating_tools.dart';
import 'volume_browser_controller.dart';

/// The selection exit, shown above the selection bar while selecting volumes.
class VolumeFloatingTools extends StatelessWidget {
  const VolumeFloatingTools({super.key, required this.controller});
  final VolumeBrowserController controller;

  static const double selectingClearance = 68;

  @override
  Widget build(BuildContext context) => InkNotificationClearance(
    reservedEnd: BrowseFloatingAction.reservedEnd,
    child: BrowseFloatingAction(
      key: const Key('volume-select'),
      tooltip: context.tr('Select volumes'),
      onPressed: controller.endSelection,
      icon: InkIcons.x,
    ),
  );
}

/// Volume layout, ordering and selection actions in the series toolbar.
class VolumeOptionsButton extends StatelessWidget {
  const VolumeOptionsButton({
    super.key,
    required this.controller,
    this.onSelect,
  });

  final VoidCallback? onSelect;
  final VolumeBrowserController controller;

  /// Long localized labels at large text stay inside the window.
  static MenuStyle _menuStyle(BuildContext context) => MenuStyle(
    maximumSize: WidgetStatePropertyAll(
      Size(MediaQuery.sizeOf(context).width - 32, double.infinity),
    ),
  );

  static ButtonStyle _itemStyle(BuildContext context) =>
      MenuItemButton.styleFrom(
        maximumSize: Size(
          MediaQuery.sizeOf(context).width - 32,
          double.infinity,
        ),
      );

  static Widget _label(String source) =>
      LText(source, maxLines: 2, overflow: TextOverflow.ellipsis);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => controller.selecting
        ? const SizedBox.shrink()
        : InkToolsMenu(
            menuStyle: _menuStyle(context),
            buttonBuilder: (context, menu) => IconButton(
              key: const Key('volume-options'),
              tooltip: context.tr('More'),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
              icon: const Icon(InkIcons.list),
            ),
            children: [
              MenuItemButton(
                style: _itemStyle(context),
                key: const Key('volume-view'),
                leadingIcon: Icon(
                  controller.grid ? InkIcons.list : InkIcons.squaresFour,
                ),
                onPressed: controller.toggleView,
                child: _label(controller.grid ? 'Show list' : 'Show grid'),
              ),
              MenuItemButton(
                style: _itemStyle(context),
                key: const Key('volume-order'),
                leadingIcon: Icon(
                  controller.descending
                      ? InkIcons.sortDescending
                      : InkIcons.sortAscending,
                ),
                onPressed: controller.toggleOrder,
                child: _label('Reverse order'),
              ),
              MenuItemButton(
                style: _itemStyle(context),
                key: const Key('volume-select'),
                leadingIcon: const Icon(InkIcons.checkSquare),
                onPressed: onSelect ?? controller.startSelection,
                child: _label('Select volumes'),
              ),
            ],
          ),
  );
}
