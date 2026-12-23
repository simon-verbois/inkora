import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../../../offline/data/download_store.dart';
import '../../../offline/presentation/download_book_action.dart';
import '../application/catalogue_providers.dart';
import '../application/series_actions.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_filters.dart';
import '../domain/resume_entry.dart';
import 'book_cover.dart';
import 'catalogue_presentation.dart';
import 'cover_context_menu.dart';
import 'cover_tap_target.dart';
import 'progress_format.dart';

export 'catalogue_shelf.dart';

int catalogueColumnCount(double extent, {int? columns}) =>
    columns?.clamp(2, 7) ??
    (extent < 600 ? 3 : ((extent - 32) / 175).floor().clamp(3, 6));

double catalogueCoverWidth(double extent, {int? columns}) {
  final count = catalogueColumnCount(extent, columns: columns);
  final gap = extent < 600 ? 10.0 : 12.0;
  return (extent - 32 - (count - 1) * gap) / count;
}

/// The shared cover tile of shelves and grids: artwork with the standard
/// badges (volume number, read, reading progress, offline, unavailable), the
/// title and one metadata/progress line. A tap runs the primary action; a
/// long press opens a context menu when there is more than one action. Screen
/// readers hear one combined label and get the menu entries as custom actions.
class InkCoverTile extends ConsumerWidget {
  const InkCoverTile({
    super.key,
    required this.item,
    this.resume,
    this.titleMaxLines = 2,
    this.onOpen,
    this.coverItem,
    this.openLabel,
    this.downloadedJob,
    this.onRemoveDownload,
    this.downloaded = false,
    this.onMarkReading,
    this.overlay = false,
  });
  final CatalogueItem item;
  final CatalogueItem? coverItem;
  final ResumeEntry? resume;
  final bool overlay;
  final int titleMaxLines;
  final ValueChanged<CatalogueItem>? onOpen;

  /// Menu label of the tap action. Defaults to Read book, Continue reading or
  /// View details depending on the item.
  final String? openLabel;

  /// Completed download already known by the caller (Downloads gallery).
  final DownloadJob? downloadedJob;
  final Future<void> Function(String jobId)? onRemoveDownload;

  /// The caller already knows that this book or series is available offline.
  final bool downloaded;

  /// Optional explicit book status actions supplied by Continue reading.
  final ValueChanged<bool>? onMarkReading;

  void _open(BuildContext context) =>
      onOpen == null ? openCatalogueItem(context, item) : onOpen!(item);

  Future<void> _remove(BuildContext context, WidgetRef ref) async {
    if (!await confirmRemoveDownload(context, item.title) || !context.mounted) {
      return;
    }
    try {
      await removeBookDownload(
        ref,
        item.id,
        job: downloadedJob,
        onRemoveDownload: onRemoveDownload,
      );
    } catch (_) {
      if (context.mounted) {
        notifyInk(context, 'Unable to remove this download. Try again.');
      }
    }
  }

  List<CoverMenuAction> _actions(
    BuildContext context,
    WidgetRef ref,
    bool downloaded,
    bool? favorite,
  ) {
    if (!item.canOpen) return const [];
    final book = item.kind == CatalogueKind.book;
    final continues = !book && resume != null;
    final actions = <CoverMenuAction>[
      (
        label:
            openLabel ??
            (book && item.isEbook && onOpen == null
                ? 'View details'
                : book
                ? 'Read book'
                : continues
                ? 'Continue reading'
                : 'View details'),
        icon: (book && !item.isEbook) || continues
            ? InkIcons.bookOpen
            : InkIcons.info,
        run: () => _open(context),
      ),
      if (continues)
        (
          label: 'View details',
          icon: InkIcons.info,
          run: () => openCatalogueItem(context, item),
        ),
      if (favorite != null)
        (
          label: favorite ? 'Remove from favorites' : 'Add to favorites',
          icon: favorite ? Icons.star_rounded : Icons.star_border_rounded,
          run: () async {
            try {
              final repository = await ref.read(
                catalogueRepositoryProvider.future,
              );
              if (!context.mounted) return;
              await repository?.store.setFavorite(item, favorite: !favorite);
            } catch (_) {
              if (context.mounted) {
                notifyInk(context, 'Unable to update favorites.');
              }
            }
          },
        ),
      if (onMarkReading != null) ...[
        (
          label: 'Mark read',
          icon: InkIcons.check,
          run: () => onMarkReading!(true),
        ),
        (
          label: 'Mark unread',
          icon: InkIcons.arrowCounterClockwise,
          run: () => onMarkReading!(false),
        ),
      ],
      if (book && downloaded)
        (
          label: 'Remove download',
          icon: InkIcons.trash,
          run: () => _remove(context, ref),
        )
      else if (item.canDownload)
        (
          label: 'Download volume',
          icon: InkIcons.downloadSimple,
          run: () => queueDownloadAndNotify(context, ref, item.id),
        ),
    ];
    // A single entry would only repeat the tap.
    return actions.length < 2 ? const [] : actions;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final colors = InkoraColors.of(context);
    final identity = resume?.item.identity ?? item.identity;
    final downloaded =
        downloadedJob != null ||
        this.downloaded ||
        ref.watch(
          downloadedIdentitiesProvider.select(
            (value) => value.asData?.value.contains(identity) ?? false,
          ),
        );
    final progress = resume == null
        ? formatItemProgress(strings, item)
        : formatResumeProgress(strings, resume!);
    final title = item.kind == CatalogueKind.book
        ? item.title
        : resume?.seriesTitle ?? item.title;
    final description = resume == null
        ? catalogueDescription(item, context: context)
        : progress.label;
    final subtitle = resume != null && !resume!.isEbook
        ? title
        : item.isEbook && item.metadata.authors.isNotEmpty
        ? catalogueDescription(item, context: context)
        : null;
    final ratio = resume == null ? null : progress.ratio;
    final favorite =
        overlay &&
            (item.kind == CatalogueKind.series ||
                item.kind == CatalogueKind.book)
        ? ref.watch(
            catalogueFavoritesProvider.select(
              (state) => state.asData?.value.any(
                (saved) => saved.identity == item.identity,
              ),
            ),
          )
        : null;
    final actions = _actions(context, ref, downloaded, favorite);
    final artwork = BookCover(
      item: coverItem ?? item,
      readingStatus: switch (progress.state) {
        ReadingState.unread => ReadingStatus.unread,
        ReadingState.reading => ReadingStatus.inProgress,
        ReadingState.read => ReadingStatus.completed,
      },
      available: item.canOpen,
      downloaded: downloaded,
      showReadingStatus: resume == null,
    );
    final semantics = [
      title,
      description,
      if (resume == null && item.canOpen) progress.label,
      if (resume != null) strings.text(readingStateLabel(progress.state)),
      if (downloaded) strings.text('Ready offline'),
    ].join(', ');
    Offset? pressed;
    void longPress() => showCoverMenu(context, actions, pressed);
    return Semantics(
      container: true,
      button: true,
      enabled: item.canOpen,
      label: semantics,
      onTap: item.canOpen ? () => _open(context) : null,
      onLongPress: actions.isEmpty ? null : longPress,
      customSemanticsActions: coverSemanticsActions(strings, actions),
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) => Material(
          type: MaterialType.transparency,
          child: CoverTapTarget(
            borderRadius: InkRadius.medium,
            key: resume == null ? null : ValueKey('resume-${resume!.item.id}'),
            onTap: item.canOpen ? () => _open(context) : null,
            onTapDown: (details) => pressed = details.globalPosition,
            onLongPress: actions.isEmpty ? null : longPress,
            child: overlay
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      ClipRRect(
                        borderRadius: InkRadius.medium,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            artwork,
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  stops: [0, .45, 1],
                                  colors: [
                                    Colors.transparent,
                                    Colors.transparent,
                                    Color(0xf5000000),
                                  ],
                                ),
                              ),
                            ),
                            PositionedDirectional(
                              start: 10,
                              end: 10,
                              bottom: ratio == null ? 10 : 14,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (subtitle != null)
                                    Text(
                                      subtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: const Color(0xffddd8e4),
                                          ),
                                    ),
                                  Text(
                                    resume != null && !resume!.isEbook
                                        ? volumeDisplayName(
                                                strings,
                                                resume!.item.title,
                                                resume!.item.number,
                                              ) ??
                                              title
                                        : title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style:
                                        catalogueTitleStyle(
                                          context,
                                          constraints.maxWidth,
                                        )?.copyWith(color: Colors.white) ??
                                        const TextStyle(color: Colors.white),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (ratio != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: _CoverReadingProgress(
                            key: const Key('cover-progress'),
                            value: ratio,
                          ),
                        ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(
                        children: [
                          artwork,
                          if (ratio != null)
                            Positioned(
                              left: InkSpace.sm,
                              right: InkSpace.sm,
                              bottom: InkSpace.sm,
                              child: LinearProgressIndicator(
                                key: const Key('cover-progress'),
                                value: ratio,
                                minHeight: 5,
                                backgroundColor: colors.scrim,
                                borderRadius: InkRadius.small,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: InkSpace.xs),
                      Text(
                        title,
                        maxLines: titleMaxLines,
                        overflow: TextOverflow.ellipsis,
                        style: catalogueTitleStyle(
                          context,
                          constraints.maxWidth,
                        ),
                      ),
                      Text(
                        description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.meta?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The two segments sit over the bottom edge of the artwork, with round ends
/// and a visible dot even when a saved position is still on the first page.
class _CoverReadingProgress extends StatelessWidget {
  const _CoverReadingProgress({super.key, required this.value});

  final double value;
  static const _height = 6.0;
  static const _gap = 4.0;
  static const _read = Color(0xffffad2f);
  static const _remaining = Color(0xff805320);

  Widget _segment(Color color, {double? width}) => SizedBox(
    width: width,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: InkRadius.round),
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height,
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (value >= 1) return _segment(_read);

        final gap = _gap.clamp(0, constraints.maxWidth / 3).toDouble();
        final available = constraints.maxWidth - gap;
        final minimum = _height.clamp(0, available / 2).toDouble();
        final readWidth = (available * value).clamp(
          minimum,
          available - minimum,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _segment(_read, width: readWidth),
            SizedBox(width: gap),
            Expanded(child: _segment(_remaining)),
          ],
        );
      },
    ),
  );
}

/// Grid item builder for first loads; the first tile announces loading once.
Widget coverOnlySkeletonBuilder(BuildContext context, int index) {
  const skeleton = InkSkeleton();
  return index == 0
      ? Semantics(
          label: context.tr('Loading'),
          excludeSemantics: true,
          child: skeleton,
        )
      : const ExcludeSemantics(child: skeleton);
}

Widget coverSkeletonBuilder(BuildContext context, int index) => index == 0
    ? Semantics(
        label: context.tr('Loading'),
        excludeSemantics: true,
        child: const CoverTileSkeleton(),
      )
    : const ExcludeSemantics(child: CoverTileSkeleton());

/// Static first-load placeholder with the cover tile geometry.
class CoverTileSkeleton extends StatelessWidget {
  const CoverTileSkeleton({super.key});
  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AspectRatio(aspectRatio: InkoraLayout.coverRatio, child: InkSkeleton()),
      SizedBox(height: InkSpace.sm),
      FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: .8,
        child: InkSkeleton(height: 10),
      ),
      SizedBox(height: InkSpace.xs),
      FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: .5,
        child: InkSkeleton(height: 8),
      ),
    ],
  );
}

TextStyle? catalogueTitleStyle(BuildContext context, double width) =>
    (width < 120
            ? Theme.of(context).textTheme.bodySmall
            : Theme.of(context).textTheme.bodyMedium)
        ?.copyWith(fontWeight: FontWeight.w700);
