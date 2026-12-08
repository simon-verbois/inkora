import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../application/website_icon_providers.dart';
import '../data/website_icon_repository.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import 'catalogue_detail_widgets.dart' show humanizeMetadata;
import 'catalogue_link_button.dart';
import 'series_about.dart';

/// "About" content of a book, built like the series page: genre chips, the
/// key facts (publisher, year, language, format) with the book's websites as
/// round icons in the same card, then the synopsis and a button opening the
/// remaining publication details. Empty parts disappear.
class BookAbout extends StatelessWidget {
  const BookAbout({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context) {
    final metadata = item.metadata;
    final facts = SeriesKeyFacts.forBook(metadata);
    final links = metadata.links;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metadata.genres.isNotEmpty) ...[
          GenreRow(
            key: const Key('book-genres'),
            genres: metadata.genres,
            onTap: (genre) =>
                openGenre(context, genre, kind: CatalogueKind.book),
          ),
          const SizedBox(height: InkSpace.sm),
        ],
        if (facts.isNotEmpty || links.isNotEmpty) ...[
          SeriesKeyFacts(
            key: const Key('book-key-facts'),
            entries: facts,
            footer: links.isEmpty ? null : WebsiteIcons(links: links),
          ),
          const SizedBox(height: InkSpace.lg),
        ],
        if (item.summary.isNotEmpty)
          SeriesSynopsis(key: ValueKey(item.id), summary: item.summary),
        BookDetailsButton(metadata: metadata),
      ],
    );
  }
}

/// The book's websites as a row of logos; a tap asks before opening the
/// site, and long press or screen readers give its name.
class WebsiteIcons extends StatelessWidget {
  const WebsiteIcons({super.key, required this.links});
  final List<CatalogueLink> links;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: InkSpace.sm,
      vertical: InkSpace.xs,
    ),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Wrap(
        children: [for (final link in links) WebsiteIcon(link: link)],
      ),
    ),
  );
}

/// One website: its bare 32 dp logo (soft corners, no circle) in a 56 dp touch
/// target.
/// Known sites use their bundled logo; for any other https site the logo is
/// fetched once from the site itself and kept in the cache directory.
class WebsiteIcon extends ConsumerWidget {
  const WebsiteIcon({super.key, required this.link});
  final CatalogueLink link;

  /// Edge of the logo, drawn bare (no circle or frame) with soft corners.
  static const logoSize = 32.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bundled = bundledWebsiteIcon(link.url);
    final host = bundled == null
        ? WebsiteIconRepository.hostOf(link.url)
        : null;
    final fetched = host == null
        ? null
        : ref.watch(websiteIconProvider(host)).asData?.value;
    final globe = Icon(
      InkIcons.globe,
      size: logoSize - 2,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    final Widget logo = bundled != null
        ? Image.asset(
            'assets/websites/$bundled.png',
            width: logoSize,
            height: logoSize,
            cacheWidth: 96,
            cacheHeight: 96,
            filterQuality: FilterQuality.high,
          )
        : fetched != null
        ? Image.memory(
            fetched,
            width: logoSize,
            height: logoSize,
            cacheWidth: 96,
            cacheHeight: 96,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
            errorBuilder: (_, _, _) => globe,
          )
        : globe;
    final name = link.label.isEmpty ? context.tr('Reference') : link.label;
    return Tooltip(
      message: name,
      child: Semantics(
        button: true,
        label: name,
        excludeSemantics: true,
        child: InkResponse(
          key: ValueKey('catalogue-link-${link.url}'),
          onTap: () => openExternalLink(context, link.url),
          radius: 28,
          child: SizedBox.square(
            dimension: InkoraLayout.touchTarget + InkSpace.sm,
            child: Center(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(logoSize / 4),
                child: SizedBox.square(
                  dimension: logoSize,
                  child: Center(child: logo),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A label with its values; [translated] values are source keys to translate.
typedef _Row = ({String label, List<String> values, bool translated});

/// What the key facts and the byline do not already show: the other credits,
/// tags, ISBN, the full release date, direction, age rating and status. They
/// open from a button instead of taking room on the page.
class BookDetailsButton extends StatelessWidget {
  const BookDetailsButton({super.key, required this.metadata});
  final CatalogueMetadata metadata;

  /// The full release date, when it is more precise than the year already
  /// shown in the key facts and is not a placeholder.
  static String? _fullDate(String releaseDate) {
    final date = releaseDate.trim();
    final year = SeriesKeyFacts.yearOf(date);
    return year == null || date == year ? null : date;
  }

  List<_Row> _rows() {
    final byline = bylineNames(metadata).toSet();
    final roles = <String, Set<String>>{};
    for (final author in metadata.authors) {
      roles.putIfAbsent(author.role, () => {}).add(author.name);
    }
    final date = _fullDate(metadata.releaseDate);
    return [
      for (final role in roles.entries)
        if (!byline.containsAll(role.value))
          (
            label: role.key.isEmpty ? 'Authors' : humanizeMetadata(role.key),
            values: role.value.toList(),
            translated: false,
          ),
      if (metadata.tags.isNotEmpty)
        (label: 'Tags', values: metadata.tags, translated: false),
      if (metadata.isbn.isNotEmpty)
        (label: 'ISBN', values: [metadata.isbn], translated: false),
      if (date != null)
        (label: 'Release date', values: [date], translated: false),
      if (metadata.readingDirection.isNotEmpty)
        (
          label: 'Direction',
          values: [humanizeMetadata(metadata.readingDirection)],
          translated: true,
        ),
      if (metadata.ageRating != null)
        (
          label: 'Age rating',
          values: ['${metadata.ageRating}+'],
          translated: false,
        ),
      if (metadata.status.isNotEmpty)
        (
          label: 'Publication status',
          values: [humanizeMetadata(metadata.status)],
          translated: true,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final rows = _rows();
    if (rows.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: InkSpace.lg),
      child: TextButton(
        key: const Key('book-details-button'),
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(
            horizontal: InkSpace.md,
            vertical: InkSpace.md,
          ),
          minimumSize: const Size(0, 48),
          alignment: AlignmentDirectional.centerStart,
          backgroundColor: theme.colorScheme.surfaceContainer,
          shape: const RoundedRectangleBorder(borderRadius: InkRadius.medium),
        ),
        onPressed: () => showInkSheet<void>(
          context: context,
          title: 'Publication details',
          scrollable: true,
          heightFactor: rows.length > 4 ? .6 : .4,
          child: Padding(
            key: const Key('book-details-sheet'),
            padding: EdgeInsets.fromLTRB(
              InkSpace.lg,
              0,
              InkSpace.lg,
              InkSpace.lg + MediaQuery.paddingOf(context).bottom,
            ),
            child: Column(
              children: [for (final row in rows) _DetailRow(row: row)],
            ),
          ),
        ),
        child: Row(
          children: [
            const ExcludeSemantics(child: Icon(InkIcons.info, size: 24)),
            const SizedBox(width: InkSpace.md),
            Expanded(child: LText('Publication details')),
            const SizedBox(width: InkSpace.sm),
            const ExcludeSemantics(child: Icon(InkIcons.caretRight, size: 18)),
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.row});
  final _Row row;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final label = LText(
      row.label,
      style: theme.textTheme.bodyMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    final value = row.translated
        ? LText(row.values.join(', '), style: theme.textTheme.bodyMedium)
        : Text(row.values.join(', '), style: theme.textTheme.bodyMedium);
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: InkSpace.sm),
        child: LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < 320 || scale > 1.3) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [label, const SizedBox(height: 2), value],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 2, child: label),
                const SizedBox(width: InkSpace.md),
                Expanded(flex: 3, child: value),
              ],
            );
          },
        ),
      ),
    );
  }
}
