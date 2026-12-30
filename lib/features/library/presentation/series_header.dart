import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_glass.dart';
import '../application/catalogue_providers.dart';
import '../application/cover_providers.dart';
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
export 'series_about.dart' show SeriesSummary, SeriesSynopsis, GenreChip;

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
  const SeriesHero({
    super.key,
    required this.item,
    required this.volumeCount,
    this.titleKey,
    this.artworkInset,
  });

  /// On compact windows the cover becomes full-width artwork that also runs
  /// under the toolbar, this many pixels above the hero.
  final double? artworkInset;

  /// Room the artwork takes below the toolbar, where the title starts.
  static double artworkHeight(BuildContext context) =>
      math.min(250, MediaQuery.sizeOf(context).height * .3);
  final CatalogueItem item;
  final int volumeCount;

  /// Lets the page know where the title is, to move it to the toolbar.
  final Key? titleKey;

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
        KeyedSubtree(
          key: titleKey,
          child: Semantics(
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
        // Beside the volumes, the reading actions come first.
        if (artworkInset != null) ...[
          const SizedBox(height: InkSpace.sm),
          SeriesSummary(
            key: ValueKey('summary-${item.id}'),
            item: item,
            collapsible: true,
          ),
        ],
      ],
    );
    if (artworkInset case final inset?) {
      final art = artworkHeight(context);
      final canvas = theme.scaffoldBackgroundColor;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            key: const Key('series-hero-art'),
            top: -inset,
            left: 0,
            right: 0,
            height: inset + art + 72,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // The top shade keeps the status icons legible.
                  stops: const [0, .22, .5, .82, 1],
                  colors: [
                    canvas.withValues(alpha: .6),
                    canvas.withValues(alpha: 0),
                    canvas.withValues(alpha: 0),
                    canvas.withValues(alpha: .8),
                    canvas,
                  ],
                ),
              ),
              child: _HeroArtwork(item: item),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              InkSpace.lg,
              art,
              InkSpace.lg,
              InkSpace.lg,
            ),
            child: SizedBox(width: double.infinity, child: information),
          ),
        ],
      );
    }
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

/// The series cover filling the top of a compact page.
class _HeroArtwork extends ConsumerWidget {
  const _HeroArtwork({required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (kind: item.kind.name, id: item.id, modified: item.modified);
    final repository = item.canOpen
        ? ref.watch(coverRepositoryProvider).asData?.value
        : null;
    final bytes = repository == null
        ? null
        : ref.watch(coverProvider(key)).asData?.value ?? repository.peek(key);
    final empty = ColoredBox(color: InkoraColors.of(context).raised);
    if (bytes == null) return empty;
    return ExcludeSemantics(
      child: Image(
        key: const Key('series-hero-artwork'),
        image: coverImage(
          repository!,
          key,
          bytes,
          MediaQuery.sizeOf(context).width,
          MediaQuery.devicePixelRatioOf(context),
        ),
        fit: BoxFit.cover,
        // Upper part of a cover: titles and faces usually sit there.
        alignment: const Alignment(0, -.5),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => empty,
      ),
    );
  }
}

/// Primary reading action and series progress controls.
class SeriesReadAction extends ConsumerWidget {
  const SeriesReadAction({
    super.key,
    required this.seriesId,
    this.onMark,
    this.onDownload,
    this.docked = false,
  });
  final String seriesId;

  /// Floating glass controls for the bottom of a compact window.
  final bool docked;
  final VoidCallback? onMark;

  /// Adds the download button after the reading-progress one, in the same
  /// round style.
  final VoidCallback? onDownload;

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
    final read = target == null
        ? null
        : FilledButton.icon(
            key: const Key('detail-read'),
            onPressed: () => openBookReader(context, target!),
            style: docked
                ? FilledButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    foregroundColor: Theme.of(context).colorScheme.onSurface,
                    minimumSize: const Size(0, 54),
                  )
                : null,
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
          );
    // Denser than a bar: the dock sits over rows of text.
    Widget tinted(Widget child) => InkGlass(
      color: Color.alphaBlend(
        InkoraTheme.brandColorOf(context).withValues(alpha: .18),
        Theme.of(context).colorScheme.surface,
      ).withValues(alpha: .96),
      backdrop: false,
      child: Material(type: MaterialType.transparency, child: child),
    );
    Widget round(Widget button) => docked ? tinted(button) : button;
    final rest = docked
        ? IconButton.styleFrom(fixedSize: const Size.square(54))
        : null;
    final outlined = docked ? IconButton.new : IconButton.outlined;
    return Row(
      children: [
        Expanded(
          child: read == null
              ? const SizedBox.shrink()
              : !docked
              ? read
              : tinted(read),
        ),
        const SizedBox(width: InkSpace.sm),
        round(
          outlined(
            key: const Key('detail-mark'),
            tooltip: strings.text('Reading progress'),
            style: rest,
            onPressed: onMark,
            icon: const Icon(InkIcons.check),
          ),
        ),
        if (onDownload != null) ...[
          const SizedBox(width: InkSpace.sm),
          round(
            outlined(
              key: const Key('detail-download'),
              tooltip: strings.text('Download volumes'),
              style: rest,
              onPressed: onDownload,
              icon: const Icon(InkIcons.downloadSimple),
            ),
          ),
        ],
      ],
    );
  }
}
