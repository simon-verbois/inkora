import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../offline/presentation/download_book_action.dart';
import '../application/catalogue_providers.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_filters.dart';
import '../domain/resume_entry.dart';
import 'book_about.dart';
import 'book_cover.dart';
import 'catalogue_detail_widgets.dart';
import 'catalogue_presentation.dart';
import 'series_about.dart' show SeriesChip, bylineNames;

/// EPUB and PDF details. An explicit reading action leaves this
/// page under the reader, and the shared toolbar exposes catalogue actions.
class BookDetailScreen extends ConsumerWidget {
  const BookDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = catalogueItemProvider((CatalogueKind.book, id));
    final data = ref.watch(provider);
    final item = data.asData?.value;
    if (item?.isEbook == false && item!.canOpen) {
      return _LegacyVolumeLink(item: item);
    }
    final ebook = item?.isEbook == true ? item : null;
    return Scaffold(
      appBar: CatalogueDetailToolbar(
        item: ebook,
        download: ebook?.canOpen == true
            ? DownloadBookAction(
                bookId: id,
                title: ebook!.title,
                enabled: ebook.canDownload,
              )
            : null,
      ),
      body: InkContent(
        maxWidth: 1120,
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => InkEmptyState(
            icon: InkIcons.warningCircle,
            title: 'Details unavailable',
            message: 'Unable to open saved details.',
            label: 'Retry',
            action: () => ref.invalidate(provider),
          ),
          data: (item) => item == null || !item.isEbook
              ? const InkEmptyState(
                  icon: InkIcons.bookOpen,
                  title: 'Item unavailable',
                  message: 'This item is not in the saved catalogue.',
                )
              : SingleChildScrollView(
                  key: ValueKey('book-detail-$id'),
                  padding: EdgeInsets.only(
                    bottom: MediaQuery.paddingOf(context).bottom + InkSpace.lg,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CatalogueBreadcrumb(item: item),
                      Padding(
                        padding: const EdgeInsets.all(InkSpace.lg),
                        child: BookDetailHero(item: item),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: InkSpace.lg,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            BookAbout(item: item),
                            if (item.seriesId case final String seriesId)
                              _AdjacentVolumes(seriesId: seriesId, bookId: id),
                          ],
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

/// Old catalogue links still open the correct volume directly in the reader.
class _LegacyVolumeLink extends StatefulWidget {
  const _LegacyVolumeLink({required this.item});
  final CatalogueItem item;

  @override
  State<_LegacyVolumeLink> createState() => _LegacyVolumeLinkState();
}

class _LegacyVolumeLinkState extends State<_LegacyVolumeLink> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final item = widget.item;
      final series = item.seriesId;
      if (series == null || series.isEmpty) {
        context.goNamed(
          'reader',
          pathParameters: {'id': item.id},
          extra: InkoraRouteMotion.slide,
        );
      } else {
        context.goNamed(
          'series-reader',
          pathParameters: {'kind': 'series', 'id': series, 'bookId': item.id},
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => const Scaffold();
}

class BookDetailHero extends ConsumerWidget {
  const BookDetailHero({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref.watch(
      resumeEntriesProvider.select(
        (value) => value.asData?.value
            .where((entry) => !entry.onDeck && entry.item.id == item.id)
            .firstOrNull,
      ),
    );
    final page = item.readPage;
    final position =
        reading ??
        (item.readingStatus == ReadingStatus.inProgress &&
                page != null &&
                item.pageCount > 0
            ? ResumeEntry(
                item: item,
                pageIndex: page,
                pageCount: item.pageCount,
                fraction: 0,
              )
            : null);
    final theme = Theme.of(context);
    final authors = bylineNames(item.metadata);
    final strings = AppStrings.of(context);
    final facts = [
      if (item.isEbook)
        item.metadata.mediaType == 'application/pdf' ? 'PDF' : 'EPUB',
      if (item.pageCount > 0) strings.quantity(item.pageCount, 'page'),
      if (item.readingStatus == ReadingStatus.completed) strings.text('Read'),
    ];
    final information = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            item.title,
            key: const Key('book-detail-title'),
            style: theme.textTheme.screenTitle,
          ),
        ),
        if (authors.isNotEmpty) ...[
          const SizedBox(height: InkSpace.xs),
          Text(authors.join(', '), style: theme.textTheme.bodyMedium),
        ],
        if (facts.isNotEmpty) ...[
          const SizedBox(height: InkSpace.sm),
          Wrap(
            spacing: InkSpace.xs,
            runSpacing: InkSpace.xs,
            children: [
              for (final fact in facts)
                SeriesChip(icon: InkIcons.bookOpen, label: fact),
            ],
          ),
        ],
        if (position != null) DetailReadProgress(entry: position),
      ],
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final coverWidth = (bounds.maxWidth * .28).clamp(112.0, 240.0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DetailHeroLayout(
              cover: BookCover(
                item: item,
                width: coverWidth,
                showStatus: false,
              ),
              information: information,
            ),
            const SizedBox(height: InkSpace.lg),
            if (item.canOpen)
              FilledButton.icon(
                key: const Key('book-detail-read'),
                onPressed: () => openBookReader(context, item),
                icon: const Icon(InkIcons.play),
                label: LText(
                  position != null ||
                          item.readingStatus == ReadingStatus.inProgress
                      ? 'Continue reading'
                      : 'Read book',
                ),
              )
            else
              const LText(
                'Unavailable or removed. Saved metadata is retained.',
              ),
          ],
        );
      },
    );
  }
}

class _AdjacentVolumes extends ConsumerWidget {
  const _AdjacentVolumes({required this.seriesId, required this.bookId});

  final String seriesId, bookId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final volumes = ref.watch(seriesVolumesProvider(seriesId)).asData?.value;
    if (volumes == null) return const SizedBox.shrink();
    final index = volumes.indexWhere((volume) => volume.id == bookId);
    if (index < 0) return const SizedBox.shrink();
    final previous = volumes
        .take(index)
        .where((volume) => volume.available)
        .lastOrNull;
    final next = volumes
        .skip(index + 1)
        .where((volume) => volume.available)
        .firstOrNull;
    if (previous == null && next == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: InkSpace.lg),
        LText('Series', style: Theme.of(context).textTheme.sectionTitle),
        for (final volume in [?previous, ?next])
          ListTile(
            key: ValueKey('related-volume-${volume.id}'),
            contentPadding: EdgeInsets.zero,
            leading: BookCover(item: volume.item, width: 32, showStatus: false),
            title: Text(volume.title),
            trailing: const Icon(InkIcons.caretRight),
            onTap: () => openCatalogueDetails(context, volume.item),
          ),
      ],
    );
  }
}
