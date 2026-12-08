import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/info_card.dart';
import 'book_about.dart';
import 'catalogue_detail_widgets.dart' show humanizeMetadata;
import 'series_about.dart' show bylineNames;
import 'series_header.dart' show seriesStatusIcon, seriesStatusLabel;

/// One resolved fact: icon, label source key and value. A [translated] value
/// is a source key; any other is server text.
typedef InfoValue = ({
  IconData icon,
  String label,
  String value,
  bool translated,
});

final _year = RegExp(r'(?:^|\D)(\d{4})(?:\D|$)');

/// The four-digit year of a release date, or null when there is none or it is
/// a placeholder such as `0101-01-01`.
String? yearOf(String releaseDate) {
  final year = _year.firstMatch(releaseDate)?.group(1);
  return year != null && int.parse(year) >= 1000 ? year : null;
}

/// The artists (pencillers) when they differ from the writers shown in the
/// byline.
List<String> artistsOf(CatalogueMetadata metadata) {
  final artists = metadata.authors
      .where((author) => author.role.toLowerCase() == 'penciller')
      .map((author) => author.name)
      .toSet();
  final writers = bylineNames(metadata).toSet();
  return artists.isEmpty ||
          (artists.length == writers.length && artists.containsAll(writers))
      ? const []
      : artists.toList();
}

/// Name of a language from its code: the app's own name when it is one of the
/// supported languages, the upper-cased code otherwise.
String languageOf(String code) {
  final primary = code.toLowerCase().split(RegExp(r'[-_]')).first;
  return languageNames[primary] ?? primary.toUpperCase();
}

/// Icon of [fact] in the card and in the settings preview.
IconData infoFactIcon(InfoFact fact) => switch (fact) {
  InfoFact.none => InkIcons.x,
  InfoFact.writer => InkIcons.user,
  InfoFact.penciller => InkIcons.pencilLine,
  InfoFact.publisher => InkIcons.buildings,
  InfoFact.year || InfoFact.releaseDate => InkIcons.calendarBlank,
  InfoFact.language => InkIcons.globe,
  InfoFact.ageRating => InkIcons.shieldCheck,
  InfoFact.status => InkIcons.arrowClockwise,
  InfoFact.bookCount => InkIcons.books,
  InfoFact.pageCount => InkIcons.bookOpen,
  InfoFact.isbn => InkIcons.bookmarkSimple,
  InfoFact.direction => InkIcons.arrowsLeftRight,
  InfoFact.tags => InkIcons.tag,
  InfoFact.websites => InkIcons.shareNetwork,
};

/// Source message naming [fact] in lists and cells.
String infoFactLabel(InfoFact fact) => switch (fact) {
  InfoFact.none => 'Nothing',
  InfoFact.writer => 'Writer',
  InfoFact.penciller => 'Penciller',
  InfoFact.publisher => 'Publisher',
  InfoFact.year => 'Year',
  InfoFact.releaseDate => 'Release date',
  InfoFact.language => 'Language',
  InfoFact.ageRating => 'Age rating',
  InfoFact.status => 'Publication status',
  InfoFact.bookCount => 'Books',
  InfoFact.pageCount => 'Pages',
  InfoFact.isbn => 'ISBN',
  InfoFact.direction => 'Direction',
  InfoFact.tags => 'Tags',
  InfoFact.websites => 'Websites',
};

/// The value of [fact] for [item], or null when the server has none (or the
/// fact is [InfoFact.none] or [InfoFact.websites], which have no text).
InfoValue? infoValue(AppStrings strings, CatalogueItem item, InfoFact fact) {
  final metadata = item.metadata;
  InfoValue? text(String value, {bool translated = false, IconData? icon}) =>
      value.isEmpty
      ? null
      : (
          icon: icon ?? infoFactIcon(fact),
          label: infoFactLabel(fact),
          value: value,
          translated: translated,
        );
  return switch (fact) {
    InfoFact.none || InfoFact.websites => null,
    InfoFact.writer => text(
      metadata.authors
          .where((author) => author.role.toLowerCase() == 'writer')
          .map((author) => author.name)
          .toSet()
          .join(', '),
    ),
    InfoFact.penciller => text(artistsOf(metadata).join(', ')),
    InfoFact.publisher => text(metadata.publisher),
    InfoFact.year => text(yearOf(metadata.releaseDate) ?? ''),
    InfoFact.releaseDate => text(
      yearOf(metadata.releaseDate) == null ? '' : metadata.releaseDate.trim(),
    ),
    InfoFact.language => text(
      metadata.language.isEmpty ? '' : languageOf(metadata.language),
    ),
    InfoFact.ageRating => text(
      metadata.ageRating == null ? '' : '${metadata.ageRating}+',
    ),
    InfoFact.status => text(
      metadata.status.isEmpty ? '' : seriesStatusLabel(metadata.status),
      translated: true,
      icon: seriesStatusIcon(metadata.status),
    ),
    InfoFact.bookCount => text(
      item.itemCount > 0 ? strings.quantity(item.itemCount, 'book') : '',
    ),
    InfoFact.pageCount => text(
      item.pageCount > 0 ? strings.quantity(item.pageCount, 'page') : '',
    ),
    InfoFact.isbn => text(metadata.isbn),
    InfoFact.direction => text(
      metadata.readingDirection.isEmpty
          ? ''
          : humanizeMetadata(metadata.readingDirection),
      translated: true,
    ),
    InfoFact.tags => text(metadata.tags.join(', ')),
  };
}

/// The information card of a series or book page: the user's template, each
/// cell filled with its chosen fact. A cell whose fact has no value disappears
/// and its row neighbour takes the whole width; an empty row disappears.
class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.item, required this.config});
  final CatalogueItem item;
  final InfoCardConfig config;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final colors = InkoraColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final rule = colors.border.withValues(alpha: .5);

    Widget? cell(InfoFact fact) {
      if (fact == InfoFact.websites) {
        final links = item.metadata.links;
        return links.isEmpty ? null : WebsiteIcons(links: links);
      }
      final info = infoValue(strings, item, fact);
      if (info == null) return null;
      return MergeSemantics(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: InkSpace.md,
            vertical: InkSpace.md,
          ),
          child: Row(
            children: [
              Icon(
                info.icon,
                size: 22,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: InkSpace.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    LText(
                      info.label,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    info.translated
                        ? LText(
                            info.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          )
                        : Text(
                            info.value,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    final rows = <List<Widget>>[];
    var next = 0;
    for (final count in config.template.rows) {
      final cells = [
        for (var i = 0; i < count; i++) ?cell(config.facts[next + i]),
      ];
      next += count;
      if (cells.isNotEmpty) rows.add(cells);
    }
    if (rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(bottom: InkSpace.lg),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.raised.withValues(alpha: .55),
          borderRadius: InkRadius.medium,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final single = constraints.maxWidth < 300 || scale > 1.5;
            final lines = <Widget>[
              for (final row in rows)
                if (row.length == 2 && !single)
                  IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(child: row[0]),
                        VerticalDivider(width: 1, thickness: 1, color: rule),
                        Expanded(child: row[1]),
                      ],
                    ),
                  )
                else
                  ...row,
            ];
            return Column(
              children: [
                for (var i = 0; i < lines.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: rule),
                  lines[i],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
