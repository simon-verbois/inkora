import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../application/catalogue_providers.dart';
import '../application/cover_providers.dart';
import '../application/series_resume.dart';
import '../domain/catalogue.dart';
import '../domain/volume_progress.dart';
import 'book_cover.dart';
import 'catalogue_detail_widgets.dart';
import 'catalogue_presentation.dart';
import 'progress_format.dart';
import 'series_about.dart';

export '../application/series_resume.dart'
    show currentVolume, seriesResume, seriesResumeIdsProvider;
export 'series_about.dart'
    show SeriesAbout, SeriesKeyFacts, SeriesSynopsis, GenreChip;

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

/// Decoded width of the backdrop: small enough that upscaling alone gives the
/// soft look of a blur, large enough to keep the cover's shapes recognisable.
const _backdropWidth = 24;

/// Magnification of the cover's top part behind the hero.
const _backdropZoom = 1.6;

/// Blurred cover behind the compact page or wide information pane. One instance
/// stays outside the scrolling content: artwork is decoded at 24 px and
/// magnified inside a RepaintBoundary, without sampling the screen with a
/// BackdropFilter. A gradient fades it into the page background (fully opaque
/// before the tabs), which is also the floating header band's color.
class SeriesBackdrop extends ConsumerWidget {
  const SeriesBackdrop({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final background = Theme.of(context).scaffoldBackgroundColor;
    final repository = item.canOpen
        ? ref.watch(coverRepositoryProvider).asData?.value
        : null;
    final key = (kind: item.kind.name, id: item.id, modified: item.modified);
    final bytes = repository == null
        ? null
        : ref.watch(coverProvider(key)).asData?.value ?? repository.peek(key);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (bytes != null)
                // Decoded at 24 px and upscaled with high-quality sampling:
                // the decoder's averaging plus the interpolation give a soft,
                // blurred look without an offscreen filter pass over the whole
                // header on every transition frame. The cover's top part is
                // magnified so its subject stays recognisable behind the hero.
                Align(
                  alignment: Alignment.topCenter,
                  child: Transform.scale(
                    scale: _backdropZoom,
                    alignment: Alignment.topCenter,
                    child: Image(
                      key: const Key('series-backdrop'),
                      image: CoverImageProvider(
                        CoverImageKey(
                          repository!.accountId,
                          key,
                          repository.version(key),
                          _backdropWidth,
                          (_backdropWidth / InkoraLayout.coverRatio).ceil(),
                          generation: repository.generation,
                        ),
                        bytes,
                      ),
                      width: double.infinity,
                      fit: BoxFit.fitWidth,
                      alignment: Alignment.topCenter,
                      filterQuality: FilterQuality.high,
                      gaplessPlayback: true,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    // Artwork stays readable behind the cover and title, then
                    // melts into the page colour before the tabs.
                    stops: const [0, .16, .33],
                    colors: [
                      background.withValues(alpha: .35),
                      background.withValues(alpha: .75),
                      background,
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cover, title, creators, book count, publication status and overall
/// reading progress.
class SeriesHero extends ConsumerWidget {
  const SeriesHero({
    super.key,
    required this.item,
    required this.volumeCount,
    this.coverWidth = 128,
    this.topInset = 0,
    this.showBackdrop = true,
  });
  final CatalogueItem item;
  final int volumeCount;
  final double coverWidth;

  /// Space inside the backdrop for an overlaying Back button and status bar.
  final double topInset;
  final bool showBackdrop;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // The byline names the writer only; other credits stay in the details.
    final authors = bylineNames(item.metadata);
    final status = item.metadata.status;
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
        if (item.canOpen) ...[
          const SizedBox(height: InkSpace.md),
          SeriesReadingProgress(seriesId: item.id, total: volumeCount),
        ],
      ],
    );
    return Stack(
      children: [
        if (showBackdrop) Positioned.fill(child: SeriesBackdrop(item: item)),
        Padding(
          padding: EdgeInsets.fromLTRB(
            InkSpace.lg,
            topInset + InkSpace.sm,
            InkSpace.lg,
            InkSpace.lg,
          ),
          child: DetailHeroLayout(
            cover: BookCover(item: item, width: coverWidth, showStatus: false),
            information: information,
          ),
        ),
      ],
    );
  }
}

/// Overall progress of a series: "12 / 102 books read · 12 %" above a thin
/// bar. Hidden until the volumes' progress is known.
class SeriesReadingProgress extends ConsumerWidget {
  const SeriesReadingProgress({
    super.key,
    required this.seriesId,
    required this.total,
  });
  final String seriesId;
  final int total;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = ref.watch(
      seriesProgressProvider(seriesId)
          .select((value) => value.asData?.value.readCount),
    );
    if (read == null || total <= 0) return const SizedBox.shrink();
    final done = read.clamp(0, total);
    final ratio = done / total;
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      key: const Key('series-reading-progress'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: strings.text('{0} / {1} read', [
                  done,
                  strings.quantity(total, 'book'),
                ]),
              ),
              const TextSpan(text: ' · '),
              TextSpan(
                text: percentLabel(strings, ratio, finished: done >= total),
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          style: style,
        ),
        const SizedBox(height: InkSpace.xs + 2),
        ExcludeSemantics(
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 6,
            borderRadius: InkRadius.small,
          ),
        ),
      ],
    );
  }
}

/// Primary reading action with the book title and the batch-download button.
class SeriesReadAction extends ConsumerWidget {
  const SeriesReadAction({
    super.key,
    required this.seriesId,
    required this.onDownload,
    this.onMark,
  });
  final String seriesId;
  final VoidCallback onDownload;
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
    return Row(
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
        const SizedBox(width: InkSpace.sm),
        IconButton.outlined(
          key: const Key('detail-download'),
          tooltip: strings.text('Download volumes'),
          onPressed: onDownload,
          icon: const Icon(InkIcons.downloadSimple),
        ),
      ],
    );
  }
}
