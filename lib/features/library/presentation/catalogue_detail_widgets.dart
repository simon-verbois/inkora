import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_shell.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../application/catalogue_providers.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/resume_entry.dart';
import 'catalogue_link_button.dart';
import 'catalogue_presentation.dart';
import 'progress_format.dart';

/// Cover beside the information of a series or book, stacked for large text.
class DetailHeroLayout extends StatelessWidget {
  const DetailHeroLayout({
    super.key,
    required this.cover,
    required this.information,
  });
  final Widget cover, information;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) =>
        constraints.maxWidth < 280 ||
            (constraints.maxWidth < 320 &&
                MediaQuery.textScalerOf(context).scale(1) > 1.5)
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              cover,
              const SizedBox(height: InkSpace.lg),
              information,
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              cover,
              const SizedBox(width: InkSpace.lg),
              Expanded(child: information),
            ],
          ),
  );
}

/// Fixed detail toolbar shared by series, volumes and ebooks.
class CatalogueDetailToolbar extends StatelessWidget
    implements PreferredSizeWidget {
  const CatalogueDetailToolbar({
    super.key,
    this.item,
    this.download,
    this.menu,
  });

  final CatalogueItem? item;
  final Widget? download, menu;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(
    key: const Key('catalogue-detail-toolbar'),
    scrolledUnderElevation: 0,
    leading: BackButton(
      key: const Key('detail-back'),
      onPressed: () async {
        if (!await Navigator.of(context).maybePop() && context.mounted) {
          context.go('/');
        }
      },
    ),
    title: item == null
        ? null
        : Text(item!.title, maxLines: 1, overflow: TextOverflow.ellipsis),
    actions: [
      if (item?.canOpen == true) _CatalogueFavoriteButton(item: item!),
      ?download,
      menu ??
          IconButton(
            key: const Key('detail-menu'),
            tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
            onPressed: () => InkoraShell.openNavigation(context),
            icon: const Icon(InkIcons.list),
          ),
    ],
  );
}

class _CatalogueFavoriteButton extends ConsumerWidget {
  const _CatalogueFavoriteButton({required this.item});

  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final favorite = ref.watch(
      catalogueFavoritesProvider.select(
        (state) =>
            state.asData?.value.any((saved) => saved.identity == item.identity),
      ),
    );
    return IconButton(
      key: const Key('detail-favorite'),
      tooltip: context.tr(
        favorite == true ? 'Remove from favorites' : 'Add to favorites',
      ),
      isSelected: favorite,
      icon: const Icon(Icons.star_border_rounded),
      selectedIcon: Icon(
        Icons.star_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
      onPressed: favorite == null
          ? null
          : () async {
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
    );
  }
}

/// The library and, for a volume, its parent series.
class CatalogueBreadcrumb extends ConsumerWidget {
  const CatalogueBreadcrumb({super.key, required this.item});

  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final libraryId = item.libraryId;
    final seriesId = item.seriesId;
    final library = libraryId == null
        ? null
        : ref
              .watch(catalogueItemProvider((CatalogueKind.library, libraryId)))
              .asData
              ?.value;
    final series = seriesId == null
        ? null
        : ref
              .watch(catalogueItemProvider((CatalogueKind.series, seriesId)))
              .asData
              ?.value;
    if (library == null && series == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (library != null)
            TextButton(
              key: const Key('detail-library-link'),
              onPressed: () => context.goNamed(
                'library',
                pathParameters: {'id': library.id},
              ),
              child: Text(library.title),
            ),
          if (series != null) ...[
            if (library != null) const Icon(InkIcons.caretRight, size: 14),
            TextButton(
              key: const Key('detail-series-link'),
              onPressed: series.canOpen
                  ? () => openCatalogueDetails(context, series)
                  : null,
              child: Text(series.title),
            ),
          ],
        ],
      ),
    );
  }
}

class DetailReadProgress extends StatelessWidget {
  const DetailReadProgress({super.key, required this.entry});

  final ResumeEntry entry;

  @override
  Widget build(BuildContext context) {
    final info = formatResumeProgress(AppStrings.of(context), entry);
    final ratio = info.ratio;
    final label = ratio == null
        ? info.label
        : entry.isEbook
        ? percentLabel(AppStrings.of(context), ratio)
        : pagePositionLabel(
            AppStrings.of(context),
            entry.pageIndex,
            entry.pageCount,
          );
    return Padding(
      padding: const EdgeInsets.only(top: InkSpace.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: InkSpace.xs,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              if (!entry.isEbook && ratio != null && entry.pageKnown)
                Text(
                  percentLabel(AppStrings.of(context), ratio),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          if (ratio != null) ...[
            const SizedBox(height: InkSpace.xs),
            LinearProgressIndicator(
              key: const Key('detail-reading-progress'),
              value: ratio,
              semanticsLabel: info.label,
              color: InkoraTheme.action,
              minHeight: 5,
              borderRadius: InkRadius.round,
            ),
          ],
        ],
      ),
    );
  }
}

/// Lighter hero of library, collection and reading-list pages: kind icon,
/// title, member count and synopsis, matching the series hero layout.
class GroupHero extends StatelessWidget {
  const GroupHero({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = InkoraColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        InkSpace.lg,
        InkSpace.sm,
        InkSpace.lg,
        InkSpace.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.raised,
                  borderRadius: InkRadius.medium,
                ),
                child: SizedBox.square(
                  dimension: 64,
                  child: Icon(
                    catalogueIcon(item.kind),
                    size: 30,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: InkSpace.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        item.title,
                        style: theme.textTheme.screenTitle?.copyWith(
                          fontWeight: FontWeight.w700,
                          height: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(height: InkSpace.xs),
                    Text(
                      catalogueDescription(item, context: context),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (item.summary.isNotEmpty) ...[
            const SizedBox(height: InkSpace.lg),
            CatalogueSummary(key: ValueKey(item.id), summary: item.summary),
          ],
        ],
      ),
    );
  }
}

class CatalogueSummary extends StatefulWidget {
  const CatalogueSummary({
    super.key,
    required this.summary,
    this.collapsible = true,
  });
  final String summary;
  final bool collapsible;
  @override
  State<CatalogueSummary> createState() => _CatalogueSummaryState();
}

class _CatalogueSummaryState extends State<CatalogueSummary> {
  bool _expanded = false;
  @override
  void didUpdateWidget(CatalogueSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.summary != widget.summary) _expanded = false;
  }

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 760),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
          height: 1.5,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
        var overflow = false;
        if (widget.collapsible) {
          final painter = TextPainter(
            text: TextSpan(text: widget.summary, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            maxLines: 3,
          )..layout(maxWidth: constraints.maxWidth);
          overflow = painter.didExceedMaxLines;
          painter.dispose();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LText('Synopsis', style: Theme.of(context).textTheme.sectionTitle),
            const SizedBox(height: 6),
            if (_expanded)
              SelectableText(widget.summary, style: style)
            else
              Text(
                widget.summary,
                style: style,
                maxLines: widget.collapsible ? 3 : null,
                overflow: widget.collapsible ? TextOverflow.ellipsis : null,
              ),
            if (overflow)
              TextButton.icon(
                key: const Key('detail-summary-toggle'),
                onPressed: () {
                  if (_expanded) {
                    // Do not reposition a synopsis that is already visible.
                    Scrollable.ensureVisible(
                      context,
                      alignmentPolicy:
                          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
                    );
                  }
                  setState(() => _expanded = !_expanded);
                },
                icon: Icon(
                  _expanded ? InkIcons.caretUp : InkIcons.caretDown,
                  size: 16,
                ),
                label: LText(_expanded ? 'Show less' : 'Show more'),
              ),
          ],
        );
      },
    ),
  );
}

class CatalogueMetadataSection extends StatelessWidget {
  const CatalogueMetadataSection({super.key, required this.metadata});
  final CatalogueMetadata metadata;

  bool get _hasPublicationDetails =>
      metadata.status.isNotEmpty ||
      metadata.authors.isNotEmpty ||
      metadata.publisher.isNotEmpty ||
      metadata.language.isNotEmpty ||
      metadata.links.isNotEmpty ||
      metadata.releaseDate.isNotEmpty ||
      metadata.isbn.isNotEmpty ||
      metadata.tags.isNotEmpty ||
      metadata.readingDirection.isNotEmpty ||
      metadata.ageRating != null;

  @override
  Widget build(BuildContext context) {
    final genres = metadata.genres.isNotEmpty;
    final publication = _hasPublicationDetails;
    if (!genres && !publication) return const SizedBox.shrink();

    final roles = <String, List<String>>{};
    if (publication) {
      for (final author in metadata.authors) {
        roles.putIfAbsent(author.role, () => []).add(author.name);
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: InkSpace.lg),
        if (genres) _MetadataRow(label: 'Genres', values: metadata.genres),
        if (publication) ...[
          LText(
            'Publication details',
            style: Theme.of(context).textTheme.sectionTitle,
          ),
          const SizedBox(height: InkSpace.sm),
          if (metadata.tags.isNotEmpty)
            _MetadataRow(label: 'Tags', values: metadata.tags),
          for (final role in roles.entries)
            _MetadataRow(
              label: role.key.isEmpty ? 'Authors' : humanizeMetadata(role.key),
              values: role.value,
            ),
          if (metadata.publisher.isNotEmpty)
            _MetadataRow(
              label: context.tr("Publisher"),
              values: [metadata.publisher],
            ),
          if (metadata.language.isNotEmpty)
            _MetadataRow(
              label: context.tr("Language"),
              values: [metadata.language],
            ),
          if (metadata.releaseDate.isNotEmpty)
            _MetadataRow(
              label: context.tr("Release date"),
              values: [metadata.releaseDate],
            ),
          if (metadata.isbn.isNotEmpty)
            _MetadataRow(label: context.tr("ISBN"), values: [metadata.isbn]),
          if (metadata.readingDirection.isNotEmpty)
            _MetadataRow(
              label: context.tr('Direction'),
              values: [context.tr(humanizeMetadata(metadata.readingDirection))],
            ),
          if (metadata.ageRating != null)
            _MetadataRow(
              label: context.tr('Age rating'),
              values: ['${metadata.ageRating}'],
            ),
          if (metadata.status.isNotEmpty)
            _MetadataRow(
              label: context.tr('Publication status'),
              values: [context.tr(humanizeMetadata(metadata.status))],
            ),
          if (metadata.links.isNotEmpty) ...[
            const SizedBox(height: 8),
            LText('Links', style: Theme.of(context).textTheme.titleSmall),
            CatalogueLinks(links: metadata.links),
          ],
        ],
      ],
    );
  }
}

class _MetadataRow extends StatelessWidget {
  const _MetadataRow({required this.label, required this.values});
  final String label;
  final List<String> values;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LText(
          label,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final value in values) _Label(value)],
        ),
      ],
    ),
  );
}

class _Label extends StatelessWidget {
  const _Label(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    decoration: BoxDecoration(
      color: InkoraColors.of(context).raised,
      borderRadius: InkRadius.small,
    ),
    child: Text(label, style: Theme.of(context).textTheme.labelMedium),
  );
}

String humanizeMetadata(String value) {
  final words = value.toLowerCase().replaceAll('_', ' ');
  return words.isEmpty
      ? words
      : '${words[0].toUpperCase()}${words.substring(1)}';
}

String catalogueFormatLabel(String value) =>
    switch (value.split(';').first.trim().toLowerCase()) {
      'application/epub+zip' => 'EPUB',
      'application/pdf' => 'PDF',
      'application/zip' ||
      'application/x-cbz' ||
      'application/vnd.comicbook+zip' => 'CBZ',
      'application/x-rar-compressed' ||
      'application/x-cbr' ||
      'application/vnd.comicbook-rar' => 'CBR',
      _ => value,
    };
