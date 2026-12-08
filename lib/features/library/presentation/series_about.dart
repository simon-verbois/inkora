import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import 'book_about.dart';
import 'genre_style.dart';

/// Names shown under the series title and in the key facts: the writers, or
/// every credit when the series lists no writer.
List<String> bylineNames(CatalogueMetadata metadata) {
  final credits = metadata.authors;
  final writers = credits.where(
    (author) => author.role.toLowerCase() == 'writer',
  );
  return (writers.isEmpty ? credits : writers)
      .map((author) => author.name)
      .toSet()
      .toList();
}

/// Opens the catalogue filtered by [genre], from a series page or from the
/// series page of the reader.
void openGenre(
  BuildContext context,
  String genre, {
  CatalogueKind kind = CatalogueKind.series,
}) {
  final route = GoRouterState.of(context);
  final fromReader = route.name?.startsWith('reader-parent') == true;
  context.pushNamed(
    fromReader ? 'reader-parent-catalogue' : 'catalogue',
    pathParameters: fromReader
        ? {'id': route.pathParameters['id']!}
        : {'kind': kind.name},
    queryParameters: {
      if (fromReader) ...route.uri.queryParameters,
      'genre': genre,
    },
  );
}

/// "About" content: genre chips (tapping one opens the catalogue filtered by
/// it), the key facts, then the full synopsis. A book (a focused volume or
/// the standalone book page) gets the same layout from [BookAbout].
class SeriesAbout extends StatelessWidget {
  const SeriesAbout({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context) {
    if (item.kind == CatalogueKind.book) return BookAbout(item: item);
    final metadata = item.metadata;
    final facts = SeriesKeyFacts.from(metadata);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (metadata.genres.isNotEmpty) ...[
          GenreRow(
            key: const Key('series-genres'),
            genres: metadata.genres,
            onTap: (genre) => openGenre(context, genre),
          ),
          const SizedBox(height: InkSpace.sm),
        ],
        if (facts.isNotEmpty) ...[
          SeriesKeyFacts(key: const Key('series-key-facts'), entries: facts),
          const SizedBox(height: InkSpace.lg),
        ],
        if (item.summary.isNotEmpty)
          SeriesSynopsis(key: ValueKey(item.id), summary: item.summary),
      ],
    );
  }
}

/// Genre pills on a single line. Long lists scroll sideways, with a fade at
/// each edge that still has pills beyond it, instead of taking a row per few
/// genres.
class GenreRow extends StatefulWidget {
  const GenreRow({super.key, required this.genres, required this.onTap});
  final List<String> genres;
  final ValueChanged<String> onTap;

  @override
  State<GenreRow> createState() => _GenreRowState();
}

class _GenreRowState extends State<GenreRow> {
  static const _fade = 28.0;
  bool _before = false, _after = false;

  void _measure(ScrollMetrics metrics) {
    final before = metrics.extentBefore > 0.5;
    final after = metrics.extentAfter > 0.5;
    if (before == _before && after == _after) return;
    // Metrics arrive during layout; apply them once the frame is done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _before = before;
        _after = after;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        _measure(notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) _measure(notification.metrics);
          return false;
        },
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) {
            final fade = (_fade / bounds.width).clamp(0.0, .5);
            return LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: const [
                Color(0x00000000),
                Color(0xFF000000),
                Color(0xFF000000),
                Color(0x00000000),
              ],
              stops: [0, _before ? fade : 0, _after ? 1 - fade : 1, 1],
            ).createShader(bounds, textDirection: direction);
          },
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final genre in widget.genres) ...[
                  GenreChip(genre: genre, onTap: () => widget.onTap(genre)),
                  const SizedBox(width: InkSpace.sm),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tappable genre pill: a tinted fill and border with an icon, identified by
/// the genre name ([genreStyle]).
class GenreChip extends StatelessWidget {
  const GenreChip({super.key, required this.genre, required this.onTap});
  final String genre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = genreStyle(genre);
    final color = style.foreground(Theme.of(context).brightness);
    // The pill is 36 dp tall; the touch target (ripple included) is 44 dp.
    return Material(
      key: ValueKey('genre-$genre'),
      type: MaterialType.transparency,
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: InkSpace.xs),
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: color.withValues(alpha: .14),
              shape: StadiumBorder(
                side: BorderSide(color: color.withValues(alpha: .5)),
              ),
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 36),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: InkSpace.md,
                  vertical: InkSpace.xs + 2,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(style.icon, size: 18, color: color),
                    const SizedBox(width: InkSpace.sm - 2),
                    Text(
                      genre,
                      maxLines: 1,
                      softWrap: false,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One key fact of a series: icon, label source key, value and whether the
/// value is a source key to translate (a series type) or server text.
typedef SeriesKeyFact = ({
  IconData icon,
  String label,
  String value,
  bool translated,
});

/// Artist (or language, or age rating), publisher, year and type as a compact
/// two-column card; facts the server does not provide are left out.
class SeriesKeyFacts extends StatelessWidget {
  const SeriesKeyFacts({super.key, required this.entries, this.footer});
  final List<SeriesKeyFact> entries;

  /// Full-width last row of the card (a book's website icons).
  final Widget? footer;

  static final _year = RegExp(r'(?:^|\D)(\d{4})(?:\D|$)');

  /// The four-digit year of a release date, or null when there is none or
  /// it is a placeholder such as `0101-01-01`.
  static String? yearOf(String releaseDate) {
    final year = _year.firstMatch(releaseDate)?.group(1);
    return year != null && int.parse(year) >= 1000 ? year : null;
  }

  /// "Manga", "Comic" or "Webtoon" from the reading direction; null for
  /// ebooks and unknown directions.
  static String? typeOf(CatalogueMetadata metadata) {
    final media = metadata.mediaType.toLowerCase();
    if (media.contains('epub') || media.contains('pdf')) return null;
    return switch (metadata.readingDirection.toUpperCase()) {
      'RIGHT_TO_LEFT' => 'Manga',
      'LEFT_TO_RIGHT' => 'Comic',
      'WEBTOON' => 'Webtoon',
      _ => null,
    };
  }

  /// The artists (pencillers) when they differ from the writers shown in the
  /// byline.
  static List<String> artistsOf(CatalogueMetadata metadata) {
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

  /// Name of a language from its code: the app's own name when it is one of
  /// the supported languages, the upper-cased code otherwise.
  static String languageOf(String code) {
    final primary = code.toLowerCase().split(RegExp(r'[-_]')).first;
    return languageNames[primary] ?? primary.toUpperCase();
  }

  /// The first fact: the artist, else the language, else the age rating.
  static SeriesKeyFact? _lead(CatalogueMetadata metadata) {
    final artists = artistsOf(metadata);
    if (artists.isNotEmpty) {
      return (
        icon: InkIcons.pencilLine,
        label: 'Penciller',
        value: artists.join(', '),
        translated: false,
      );
    }
    if (metadata.language.isNotEmpty) {
      return (
        icon: InkIcons.globe,
        label: 'Language',
        value: languageOf(metadata.language),
        translated: false,
      );
    }
    if (metadata.ageRating != null) {
      return (
        icon: InkIcons.shieldCheck,
        label: 'Age rating',
        value: '${metadata.ageRating}+',
        translated: false,
      );
    }
    return null;
  }

  static List<SeriesKeyFact> from(CatalogueMetadata metadata) {
    final lead = _lead(metadata);
    final year = yearOf(metadata.releaseDate);
    final type = typeOf(metadata);
    return [
      ?lead,
      if (metadata.publisher.isNotEmpty)
        (
          icon: InkIcons.buildings,
          label: 'Publisher',
          value: metadata.publisher,
          translated: false,
        ),
      if (year != null)
        (
          icon: InkIcons.calendarBlank,
          label: 'Year',
          value: year,
          translated: false,
        ),
      if (type != null)
        (
          icon: InkIcons.bookmarkSimple,
          label: 'Type',
          value: type,
          translated: true,
        ),
    ];
  }

  /// Publisher, year and language of a book, in that order, as far as the
  /// server provides them.
  static List<SeriesKeyFact> forBook(CatalogueMetadata metadata) {
    final year = yearOf(metadata.releaseDate);
    return [
      if (metadata.publisher.isNotEmpty)
        (
          icon: InkIcons.buildings,
          label: 'Publisher',
          value: metadata.publisher,
          translated: false,
        ),
      if (year != null)
        (
          icon: InkIcons.calendarBlank,
          label: 'Year',
          value: year,
          translated: false,
        ),
      if (metadata.language.isNotEmpty)
        (
          icon: InkIcons.globe,
          label: 'Language',
          value: languageOf(metadata.language),
          translated: false,
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = InkoraColors.of(context);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final rule = colors.border.withValues(alpha: .5);
    Widget cell(SeriesKeyFact fact) => MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: InkSpace.md,
          vertical: InkSpace.md,
        ),
        child: Row(
          children: [
            Icon(
              fact.icon,
              size: 22,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: InkSpace.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LText(
                    fact.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  fact.translated
                      ? LText(
                          fact.value,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall,
                        )
                      : Text(
                          fact.value,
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raised.withValues(alpha: .55),
        borderRadius: InkRadius.medium,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final single = constraints.maxWidth < 300 || scale > 1.5;
          final rows = <Widget>[];
          for (var i = 0; i < entries.length; i += single ? 1 : 2) {
            final pair = entries.skip(i).take(single ? 1 : 2).toList();
            rows.add(
              pair.length == 2
                  ? IntrinsicHeight(
                      child: Row(
                        children: [
                          Expanded(child: cell(pair[0])),
                          VerticalDivider(width: 1, thickness: 1, color: rule),
                          Expanded(child: cell(pair[1])),
                        ],
                      ),
                    )
                  : cell(pair[0]),
            );
          }
          if (footer != null) rows.add(footer!);
          return Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) Divider(height: 1, thickness: 1, color: rule),
                rows[i],
              ],
            ],
          );
        },
      ),
    );
  }
}

/// The full synopsis, in the muted body style.
class SeriesSynopsis extends StatelessWidget {
  const SeriesSynopsis({super.key, required this.summary});
  final String summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      summary,
      key: const Key('series-synopsis'),
      style: theme.textTheme.bodyMedium?.copyWith(
        height: 1.5,
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Small label on the hero backdrop (book count, status, tags).
class SeriesChip extends StatelessWidget {
  const SeriesChip({super.key, required this.label, this.icon});
  final String label;
  final IconData? icon;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: InkoraColors.of(context).raised.withValues(alpha: .85),
      borderRadius: InkRadius.small,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: InkSpace.sm,
        vertical: InkSpace.xs - 1,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16),
            const SizedBox(width: InkSpace.xs + 2),
          ],
          Flexible(
            child: Text(label, style: Theme.of(context).textTheme.labelMedium),
          ),
        ],
      ),
    ),
  );
}
