import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/widgets/ink_feedback.dart';
import '../../../app/widgets/ink_filter_bar.dart';
import 'browse_floating_tools.dart';
import 'volume_browser_controller.dart';

IconData _volumeFilterIcon(VolumeFilter filter) => switch (filter) {
  VolumeFilter.all => InkIcons.books,
  VolumeFilter.unread => InkIcons.bookOpen,
  VolumeFilter.inProgress => InkIcons.circleHalf,
  VolumeFilter.downloaded => InkIcons.downloadSimple,
};

/// Floating controls of the volume list of a series page, in the same bottom
/// right position and style as Home and the catalogue (ADR-078): Filters (a
/// checked menu of reading states, badged while one is active) above Options
/// (list/grid, reverse order, select volumes). Both open small anchored menus,
/// not drawers. In selection mode only a button leaving it remains, above the
/// selection bar.
class VolumeFloatingTools extends StatelessWidget {
  const VolumeFloatingTools({super.key, required this.controller});
  final VolumeBrowserController controller;

  /// Scroll clearance below the last row, excluding the safe area: two 52 dp
  /// buttons, their gap and the Scaffold's floating margin.
  static const double clearance = 136;

  /// The same clearance in selection mode, where one button sits above the
  /// selection bar (which has its own [VolumeSelectionBar.clearance]).
  static const double selectingClearance = 68;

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
  Widget build(BuildContext context) => InkNotificationClearance(
    reservedEnd: BrowseFloatingAction.reservedEnd,
    child: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.selecting) {
          return BrowseFloatingAction(
            key: const Key('volume-select'),
            tooltip: context.tr('Select volumes'),
            onPressed: controller.endSelection,
            icon: InkIcons.x,
          );
        }
        return Column(
          key: const Key('volume-tools'),
          mainAxisSize: MainAxisSize.min,
          children: [
            InkToolsMenu(
              menuStyle: _menuStyle(context),
              alignmentOffset: const Offset(-8, 0),
              buttonBuilder: (context, menu) => Badge(
                isLabelVisible: controller.filter != VolumeFilter.all,
                child: BrowseFloatingAction(
                  key: const Key('volume-quick-filters'),
                  tooltip:
                      '${context.tr('Filters')} · ${context.tr(volumeFilterLabel(controller.filter))}',
                  onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                  icon: InkIcons.slidersHorizontal,
                ),
              ),
              children: [
                for (final filter in VolumeFilter.values)
                  Semantics(
                    selected: controller.filter == filter,
                    child: MenuItemButton(
                      style: _itemStyle(context),
                      key: ValueKey('volume-filter-${filter.name}'),
                      leadingIcon: Icon(_volumeFilterIcon(filter)),
                      trailingIcon: controller.filter == filter
                          ? const Icon(InkIcons.check)
                          : null,
                      onPressed: () => controller.filter = filter,
                      child: _label(volumeFilterLabel(filter)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            InkToolsMenu(
              menuStyle: _menuStyle(context),
              alignmentOffset: const Offset(-8, 0),
              buttonBuilder: (context, menu) => BrowseFloatingAction(
                key: const Key('volume-options'),
                tooltip: context.tr('More'),
                onPressed: () => menu.isOpen ? menu.close() : menu.open(),
                icon: InkIcons.list,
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
                  onPressed: controller.startSelection,
                  child: _label('Select volumes'),
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
