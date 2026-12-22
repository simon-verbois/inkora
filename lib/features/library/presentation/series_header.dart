import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../application/catalogue_providers.dart';
import '../application/series_resume.dart';
import '../domain/catalogue.dart';
import '../domain/resume_entry.dart';
import '../domain/volume_progress.dart';
import 'book_cover.dart';
import 'catalogue_detail_widgets.dart';
import 'catalogue_presentation.dart';
import 'progress_format.dart';
import 'series_about.dart';

export '../application/series_resume.dart'
    show currentVolume, seriesResume, seriesResumeIdsProvider;
export 'series_about.dart' show SeriesAbout, SeriesSynopsis, GenreChip;

/// Source key of a Komga series status, when its metadata is visible.
String seriesStatusLabel(String status) => switch (status.toUpperCase()) {
  'ENDED' => 'Ended',
  'ONGOING' => 'Ongoing',
  'ABANDONED' => 'Abandoned',
  'HIATUS' => 'Hiatus',
  '' => 'Status unknown',
  _ => humanizeMetadata(status),
};

/// Icon of a Komga series status chip.
IconData seriesStatusIcon(String status) => switch (status.toUpperCase()) {
  'ENDED' => InkIcons.checkCircle,
  'ONGOING' => InkIcons.arrowClockwise,
  'HIATUS' => InkIcons.pause,
  'ABANDONED' => InkIcons.prohibit,
  _ => InkIcons.info,
};

/// Display name of a volume, using the server title before numbering.
String volumeName(AppStrings strings, SeriesVolume volume) =>
    volumeDisplayName(strings, volume.title, volume.number) ?? '';

/// Cover, title, creators, book count, publication status and overall
/// reading progress.
class SeriesHero extends ConsumerWidget {
  const SeriesHero({super.key, required this.item, required this.volumeCount});
  final CatalogueItem item;
  final int volumeCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // The byline names the writer only; other credits stay in the details.
    final authors = bylineNames(item.metadata);
    final status = item.metadata.status;
    final resume = ref.watch(seriesResumeIdsProvider(item.id));
    final reading =
        ref.watch(
          seriesProgressProvider(item.id).select((state) {
            final data = state.asData?.value;
            final volume = data == null ? null : currentVolume(data, resume);
            if (volume == null) return null;
            final progress = data!.of(volume.id);
            if (!progress.reading) return null;
            return ResumeEntry(
              item: volume.item,
              pageIndex: progress.pageIndex ?? 0,
              pageCount: volume.pageCount,
              fraction: 0,
              pageKnown: progress.pageIndex != null && volume.pageCount > 0,
              totalProgression: progress.ratio,
            );
          }),
        ) ??
        ref.watch(
          resumeEntriesProvider.select(
            (state) =>
                seriesResume(state.asData?.value ?? const [], item.id).reading,
          ),
        );
    final information = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            item.title,
            key: const Key('series-title'),
            style: theme.textTheme.screenTitle?.copyWith(
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
        ),
        if (authors.isNotEmpty) ...[
          const SizedBox(height: InkSpace.xs),
          Text(
            authors.join(', '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
        const SizedBox(height: InkSpace.sm),
        Wrap(
          key: const Key('series-hero-facts'),
          spacing: InkSpace.xs + 2,
          runSpacing: InkSpace.xs + 2,
          children: [
            SeriesChip(
              key: const Key('series-count'),
              icon: InkIcons.bookOpen,
              label: AppStrings.of(context).quantity(volumeCount, 'book'),
            ),
            // The server does not always know a series' publication status.
            if (status.isNotEmpty)
              SeriesChip(
                key: const Key('series-status'),
                icon: seriesStatusIcon(status),
                label: context.tr(seriesStatusLabel(status)),
              ),
          ],
        ),
        if (reading != null) DetailReadProgress(entry: reading),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        InkSpace.lg,
        InkSpace.sm,
        InkSpace.lg,
        InkSpace.lg,
      ),
      child: DetailHeroLayout(
        cover: BookCover(
          item: item,
          width: MediaQuery.textScalerOf(context).scale(1) > 1.5 ? 96 : 128,
          showStatus: false,
        ),
        information: information,
      ),
    );
  }
}

/// Primary reading action and a shortcut to the current volume details.
class SeriesReadAction extends ConsumerWidget {
  const SeriesReadAction({super.key, required this.seriesId, this.onMark});
  final String seriesId;
  final VoidCallback? onMark;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppStrings.of(context);
    // Resume entries are re-read on reading writes; they have value
    // equality, so this rebuilds only when this series' entries change.
    final resume = ref.watch(
      resumeEntriesProvider.select(
        (state) => seriesResume(state.asData?.value ?? const [], seriesId),
      ),
    );
    final progress = ref.watch(seriesProgressProvider(seriesId)).asData?.value;
    CatalogueItem? target;
    String? label;
    final reading = resume.reading;
    final current = progress == null
        ? null
        : currentVolume(progress, (
            reading: reading?.item.id,
            next: resume.next?.item.id,
          ));
    if (reading != null && (current == null || current.id == reading.item.id)) {
      target = reading.item;
      label =
          volumeDisplayName(strings, reading.item.title, reading.item.number) ??
          '';
    } else if (current != null) {
      target = current.item;
      label = volumeName(strings, current);
    } else if (progress != null) {
      final first = progress.volumes.where((v) => v.available).firstOrNull;
      if (first != null) {
        target = first.item;
        label = volumeName(strings, first);
      }
    } else if (resume.next != null) {
      target = resume.next!.item;
      label =
          volumeDisplayName(
            strings,
            resume.next!.item.title,
            resume.next!.item.number,
          ) ??
          '';
    }
    return LayoutBuilder(
      builder: (context, bounds) => Row(
        children: [
          Expanded(
            child: target == null
                ? const SizedBox.shrink()
                : FilledButton.icon(
                    key: const Key('detail-read'),
                    onPressed: () => openBookReader(context, target!),
                    icon: const Icon(InkIcons.play, size: 20),
                    label: Text(
                      strings.text(
                        (target.id == reading?.item.id ||
                                progress?.of(target.id).reading == true)
                            ? 'Resume - {0}'
                            : 'Start - {0}',
                        [label!],
                      ),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
          ),
          const SizedBox(width: InkSpace.sm),
          IconButton.outlined(
            key: const Key('detail-mark'),
            tooltip: strings.text('Reading progress'),
            onPressed: onMark,
            icon: const Icon(InkIcons.check),
          ),
          if (target != null) ...[
            const SizedBox(width: InkSpace.sm),
            if (bounds.maxWidth >= 340 &&
                MediaQuery.textScalerOf(context).scale(1) <= 1.3)
              SizedBox(
                width: 110,
                child: OutlinedButton(
                  key: const Key('detail-view-volume'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: InkSpace.xs,
                    ),
                  ),
                  onPressed: () => openCatalogueDetails(context, target!),
                  child: const LText(
                    'View volume',
                    textAlign: TextAlign.center,
                    maxLines: 2,
                  ),
                ),
              )
            else
              IconButton.outlined(
                key: const Key('detail-view-volume'),
                tooltip: strings.text('View volume'),
                onPressed: () => openCatalogueDetails(context, target!),
                icon: const Icon(InkIcons.info),
              ),
          ],
        ],
      ),
    );
  }
}
