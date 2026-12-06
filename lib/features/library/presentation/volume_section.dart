import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../application/catalogue_providers.dart';
import 'series_header.dart';
import 'volume_browser_controller.dart';
import 'volume_sliver.dart';

/// Volumes list section: "jump to current volume", the lazy sliver and its
/// loading/empty/error states. Filtered membership is selected from the
/// series progress, so page saves that do not move a volume in or out of
/// the filter rebuild only the affected row.
class VolumeSection extends ConsumerWidget {
  const VolumeSection({
    super.key,
    required this.seriesId,
    required this.controller,
    required this.actions,
    required this.sliverKey,
    required this.onJump,
    this.onInitialJump,
    this.focusedId,
  });
  final String seriesId;
  final String? focusedId;
  final VolumeBrowserController controller;
  final VolumeActions actions;
  final GlobalKey<VolumeSliverState> sliverKey;
  final void Function(int index) onJump;
  final ValueChanged<int>? onInitialJump;

  static const jumpThreshold = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filter = controller.filter;
    final descending = controller.descending;
    final state = ref.watch(
      seriesProgressProvider(seriesId)
          .select((value) => value.whenData((progress) => progress.volumes)),
    );
    final downloaded = filter == VolumeFilter.downloaded
        ? ref.watch(
            downloadedIdentitiesProvider.select(
              (value) => value.asData?.value ?? const <String>{},
            ),
          )
        : const <String>{};
    final visible = ref.watch(
      seriesProgressProvider(seriesId).select(
        (value) => _Ids(
          value.asData == null
              ? const []
              : [
                  for (final volume in filterVolumes(
                    value.asData!.value,
                    filter,
                    downloaded: downloaded,
                    descending: descending,
                  ))
                    volume.id,
                ],
        ),
      ),
    );
    final resume = ref.watch(seriesResumeIdsProvider(seriesId));
    final currentId = ref.watch(
      seriesProgressProvider(seriesId).select(
        (value) => value.asData == null
            ? null
            : currentVolume(value.asData!.value, resume)?.id,
      ),
    );
    if (state.hasError) {
      return SliverToBoxAdapter(
        child: InkEmptyState(
          icon: InkIcons.warningCircle,
          title: 'Saved volumes unavailable',
          message: 'Unable to load this series’ saved volumes.',
          action: () => ref.invalidate(seriesVolumesProvider(seriesId)),
          label: 'Retry',
        ),
      );
    }
    final all = state.asData?.value;
    if (all == null) {
      return const SliverToBoxAdapter(child: InkSkeletonList());
    }
    if (all.isEmpty) {
      return const SliverToBoxAdapter(
        child: InkEmptyState(
          icon: InkIcons.bookOpen,
          title: 'No saved books in this series.',
        ),
      );
    }
    final byId = {for (final volume in all) volume.id: volume};
    final order = {for (var i = 0; i < all.length; i++) all[i].id: i};
    final volumes = [for (final id in visible.ids) byId[id]!];
    final jumpIndex = currentId == null ? -1 : visible.ids.indexOf(currentId);
    final initialJump = onInitialJump;
    if (initialJump != null &&
        jumpIndex >= 0 &&
        !volumes[jumpIndex].isEbook &&
        !ref.watch(
          seriesLocalProgressProvider(seriesId)
              .select((value) => value.isLoading),
        ) &&
        !ref.watch(resumeEntriesProvider.select((value) => value.isLoading))) {
      final reading = ref.watch(
        seriesProgressProvider(seriesId).select(
          (value) =>
              value.asData?.value.of(volumes[jumpIndex].id).reading ?? false,
        ),
      );
      if (reading || currentId == resume.reading) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) initialJump(jumpIndex);
        });
      }
    }
    final strings = AppStrings.of(context);
    return SliverMainAxisGroup(
      slivers: [
        if (all.length > jumpThreshold &&
            jumpIndex >= 0 &&
            !all.every((volume) => volume.isEbook))
          SliverToBoxAdapter(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: InkSpace.sm),
                child: TextButton.icon(
                  key: const Key('volume-jump'),
                  onPressed: () => onJump(jumpIndex),
                  icon: const Icon(InkIcons.crosshairSimple, size: 18),
                  label: LText(
                    'Jump to current volume · {0}',
                    arguments: [volumeName(strings, byId[currentId]!)],
                  ),
                ),
              ),
            ),
          ),
        if (volumes.isEmpty)
          const SliverToBoxAdapter(
            child: InkEmptyState(
              icon: InkIcons.magnifyingGlassMinus,
              title: 'No volumes match this filter.',
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              InkSpace.lg,
              InkSpace.sm,
              InkSpace.lg,
              0,
            ),
            sliver: VolumeSliver(
              key: sliverKey,
              seriesId: seriesId,
              volumes: volumes,
              order: order,
              grid: controller.grid,
              selecting: controller.selecting,
              controller: controller,
              actions: actions,
              currentId: currentId,
              focusedId: focusedId,
            ),
          ),
      ],
    );
  }
}

/// Value-equal id list for `select`.
@immutable
final class _Ids {
  const _Ids(this.ids);
  final List<String> ids;
  @override
  bool operator ==(Object other) => other is _Ids && listEquals(other.ids, ids);
  @override
  int get hashCode => Object.hashAll(ids);
}
