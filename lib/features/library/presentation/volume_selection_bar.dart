import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_bubble.dart';
import '../../../app/widgets/ink_surface.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../application/catalogue_providers.dart';
import '../domain/catalogue_filters.dart';
import '../domain/volume_progress.dart';
import 'volume_browser_controller.dart';

/// Bottom bar of selection mode: count, select all, mark read/unread and
/// download. Actions are enabled only when they would change a selected
/// volume.
class VolumeSelectionBar extends ConsumerWidget {
  /// Extra scroll clearance, excluding the device's own bottom safe area.
  static const double clearance = 72;
  const VolumeSelectionBar({
    super.key,
    required this.seriesId,
    required this.controller,
    required this.visibleIds,
    required this.onMark,
    required this.onDownload,
  });
  final String seriesId;
  final VolumeBrowserController controller;
  final List<String> Function() visibleIds;
  final void Function({required bool read}) onMark;
  final VoidCallback onDownload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(seriesProgressProvider(seriesId)).asData?.value;
    final downloaded =
        ref.watch(downloadedIdentitiesProvider).asData?.value ??
        const <String>{};
    final strings = AppStrings.of(context);
    return InkBubble(
      child: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Padding(
            // Same side margin as the floating round actions (16 dp), so the
            // bar ends exactly where they do.
            padding: const EdgeInsets.symmetric(
              horizontal: InkSpace.lg,
              vertical: InkSpace.sm,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: InkOverlaySurface(
                stadium: true,
                child: Padding(
                  padding: const EdgeInsets.all(InkSpace.xs),
                  child: ValueListenableBuilder<Set<String>>(
                    valueListenable: controller.selection,
                    builder: (context, selection, _) {
                      final selected = [
                        for (final volume
                            in progress?.volumes ?? const <SeriesVolume>[])
                          if (selection.contains(volume.id) && volume.available)
                            volume,
                      ];
                      final canRead = selected.any(
                        (v) => !progress!.of(v.id).read,
                      );
                      final canUnread = selected.any(
                        (v) =>
                            progress!.of(v.id).status != ReadingStatus.unread,
                      );
                      final canDownload = selected.any(
                        (v) =>
                            v.canDownload &&
                            !downloaded.contains('book:${v.id}'),
                      );
                      final label = strings.text('Selected: {0}', [
                        strings.quantity(selection.length, 'volume'),
                      ]);
                      return Row(
                        children: [
                          IconButton(
                            key: const Key('selection-close'),
                            tooltip: strings.text('Cancel'),
                            onPressed: controller.endSelection,
                            icon: const Icon(InkIcons.x),
                          ),
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, constraints) => Tooltip(
                                message: label,
                                child: Text(
                                  constraints.maxWidth < 180
                                      ? strings.number(selection.length)
                                      : label,
                                  semanticsLabel: label,
                                  key: const Key('selection-count'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            key: const Key('selection-all'),
                            tooltip: strings.text('Select all'),
                            onPressed: () => controller.selectAll(visibleIds()),
                            icon: const Icon(InkIcons.selectionAll),
                          ),
                          IconButton(
                            key: const Key('selection-read'),
                            tooltip: strings.text('Mark read'),
                            onPressed: canRead
                                ? () => onMark(read: true)
                                : null,
                            icon: const Icon(InkIcons.check),
                          ),
                          IconButton(
                            key: const Key('selection-unread'),
                            tooltip: strings.text('Mark unread'),
                            onPressed: canUnread
                                ? () => onMark(read: false)
                                : null,
                            icon: const Icon(InkIcons.arrowCounterClockwise),
                          ),
                          IconButton.filled(
                            key: const Key('selection-download'),
                            tooltip: strings.text('Download'),
                            onPressed: canDownload ? onDownload : null,
                            icon: const Icon(InkIcons.downloadSimple),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
