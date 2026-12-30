import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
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

/// The synopsis of a series, then its genre chips (tapping one opens the
/// catalogue filtered by it). A [collapsible] synopsis shows three lines until
/// asked for the rest.
class SeriesSummary extends StatefulWidget {
  const SeriesSummary({
    super.key,
    required this.item,
    this.collapsible = false,
  });
  final CatalogueItem item;
  final bool collapsible;

  @override
  State<SeriesSummary> createState() => _SeriesSummaryState();
}

class _SeriesSummaryState extends State<SeriesSummary> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final summary = widget.item.summary;
    final genres = widget.item.metadata.genres;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (summary.isNotEmpty)
          widget.collapsible
              ? _collapsible(summary)
              : SeriesSynopsis(summary: summary),
        if (genres.isNotEmpty) ...[
          const SizedBox(height: InkSpace.sm),
          GenreRow(
            key: const Key('series-genres'),
            genres: genres,
            onTap: (genre) => openGenre(context, genre),
          ),
        ],
      ],
    );
  }

  Widget _collapsible(String summary) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        text: TextSpan(text: summary, style: SeriesSynopsis.styleOf(context)),
        maxLines: SeriesSynopsis.collapsedLines,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout(maxWidth: constraints.maxWidth);
      final long = painter.didExceedMaxLines;
      painter.dispose();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : InkoraMotion.fast,
            alignment: Alignment.topCenter,
            child: SeriesSynopsis(
              summary: summary,
              maxLines: _open ? null : SeriesSynopsis.collapsedLines,
            ),
          ),
          if (long)
            TextButton(
              key: const Key('series-synopsis-toggle'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(48, 48),
                alignment: AlignmentDirectional.centerStart,
              ),
              onPressed: () => setState(() => _open = !_open),
              child: LText(_open ? 'Show less' : 'Show more'),
            ),
        ],
      );
    },
  );
}

/// Genre pills on a single line. Long lists scroll sideways, with a fade at
/// each edge that still has pills beyond it, instead of taking a row per few
/// genres.
class GenreRow extends StatelessWidget {
  const GenreRow({super.key, required this.genres, required this.onTap});
  final List<String> genres;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => SidewaysRow(
    children: [
      for (final genre in genres) ...[
        GenreChip(genre: genre, onTap: () => onTap(genre)),
        const SizedBox(width: InkSpace.sm),
      ],
    ],
  );
}

/// Children on a single line that scrolls sideways, with a fade at each edge
/// that still has content beyond it.
class SidewaysRow extends StatefulWidget {
  const SidewaysRow({super.key, required this.children});
  final List<Widget> children;

  @override
  State<SidewaysRow> createState() => _SidewaysRowState();
}

class _SidewaysRowState extends State<SidewaysRow> {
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
            child: Row(children: widget.children),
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

/// A synopsis, in the muted body style.
class SeriesSynopsis extends StatelessWidget {
  const SeriesSynopsis({super.key, required this.summary, this.maxLines});
  final String summary;
  final int? maxLines;

  static const collapsedLines = 3;

  static TextStyle? styleOf(BuildContext context) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyMedium?.copyWith(
      height: 1.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
  }

  @override
  Widget build(BuildContext context) => Text(
    summary,
    key: const Key('series-synopsis'),
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: styleOf(context),
  );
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
