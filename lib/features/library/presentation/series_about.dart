import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import '../domain/info_card.dart';
import 'book_about.dart';
import 'genre_style.dart';
import 'info_card.dart';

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
/// it), the information card the user configured, then the full synopsis. A
/// book (a focused volume or the standalone book page) gets the same layout
/// from [BookAbout].
class SeriesAbout extends ConsumerWidget {
  const SeriesAbout({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (item.kind == CatalogueKind.book) return BookAbout(item: item);
    final config = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.seriesInfoCard ?? InfoCardConfig.series,
      ),
    );
    final metadata = item.metadata;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (config.genres && metadata.genres.isNotEmpty) ...[
          GenreRow(
            key: const Key('series-genres'),
            genres: metadata.genres,
            onTap: (genre) => openGenre(context, genre),
          ),
          const SizedBox(height: InkSpace.sm),
        ],
        InfoCard(
          key: const Key('series-key-facts'),
          item: item,
          config: config,
        ),
        if (item.summary.isNotEmpty)
          SeriesSynopsis(key: ValueKey(item.id), summary: item.summary),
      ],
    );
  }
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
