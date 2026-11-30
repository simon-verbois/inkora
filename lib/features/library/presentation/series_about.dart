import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../settings/application/ui_preferences_provider.dart';
import '../domain/catalogue.dart';
import '../domain/catalogue_metadata.dart';
import 'catalogue_detail_widgets.dart';
import 'catalogue_link_button.dart';

/// "About" content: synopsis with a fade and Read more, tappable genres
/// (opening the catalogue filtered by genre), tags and publication facts.
class SeriesAbout extends ConsumerWidget {
  const SeriesAbout({super.key, required this.item});
  final CatalogueItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:showGenres, :showDetails) = ref.watch(
      uiPreferencesProvider.select(
        (value) => (
          showGenres: value.asData?.value.showGenres ?? false,
          showDetails: value.asData?.value.showPublicationDetails ?? false,
        ),
      ),
    );
    final metadata = item.metadata;
    final theme = Theme.of(context);
    Widget section(String label) => Padding(
      padding: const EdgeInsets.only(top: InkSpace.xl, bottom: InkSpace.sm),
      child: Semantics(
        header: true,
        child: LText(label, style: theme.textTheme.sectionTitle),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.summary.isNotEmpty)
          SeriesSynopsis(key: ValueKey(item.id), summary: item.summary),
        if (showGenres && metadata.genres.isNotEmpty) ...[
          section('Genres'),
          Wrap(
            spacing: InkSpace.sm,
            runSpacing: InkSpace.sm,
            children: [
              for (final genre in metadata.genres)
                ActionChip(
                  key: ValueKey('genre-$genre'),
                  shape: const RoundedRectangleBorder(
                    borderRadius: InkRadius.medium,
                  ),
                  side: BorderSide.none,
                  backgroundColor: Theme.of(context)
                      .colorScheme
                      .surfaceContainer,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  label: Text(genre, softWrap: true),
                  onPressed: () {
                    final route = GoRouterState.of(context);
                    final fromReader =
                        route.name?.startsWith('reader-parent') == true;
                    context.pushNamed(
                      fromReader ? 'reader-parent-catalogue' : 'catalogue',
                      pathParameters: fromReader
                          ? {'id': route.pathParameters['id']!}
                          : {'kind': CatalogueKind.series.name},
                      queryParameters: {
                        if (fromReader) ...route.uri.queryParameters,
                        'genre': genre,
                      },
                    );
                  },
                ),
            ],
          ),
        ],
        if (showDetails &&
            (SeriesFacts.hasFacts(metadata) ||
                metadata.tags.isNotEmpty ||
                metadata.links.isNotEmpty)) ...[
          section('Publication details'),
          if (SeriesFacts.hasFacts(metadata)) SeriesFacts(metadata: metadata),
          if (metadata.tags.isNotEmpty) ...[
            section('Tags'),
            Wrap(
              spacing: InkSpace.sm,
              runSpacing: InkSpace.sm,
              children: [
                for (final tag in metadata.tags) SeriesChip(label: tag),
              ],
            ),
          ],
          if (metadata.links.isNotEmpty) ...[
            section('Links'),
            CatalogueLinks(links: metadata.links),
          ],
        ],
      ],
    );
  }
}

/// Collapsible synopsis: text alpha fades across the last three lines, then
/// Read more / Show less. Overflow is measured once per width/text scale.
class SeriesSynopsis extends ConsumerStatefulWidget {
  const SeriesSynopsis({super.key, required this.summary});
  final String summary;
  static const lines = 6;
  static const portraitLines = 8;
  @override
  ConsumerState<SeriesSynopsis> createState() => _SeriesSynopsisState();
}

class _SeriesSynopsisState extends ConsumerState<SeriesSynopsis> {
  bool _expanded = false;
  ({
    double width,
    double scale,
    int lines,
    TextStyle? style,
    String text,
    bool overflow,
  })?
  _measured;

  bool _overflows(double width, TextStyle? style) {
    final window = MediaQuery.sizeOf(context);
    final lines = window.width <= window.height
        ? SeriesSynopsis.portraitLines
        : SeriesSynopsis.lines;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final cached = _measured;
    if (cached != null &&
        cached.width == width &&
        cached.scale == scale &&
        cached.lines == lines &&
        cached.style == style &&
        cached.text == widget.summary) {
      return cached.overflow;
    }
    final painter = TextPainter(
      text: TextSpan(text: widget.summary, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: lines,
    )..layout(maxWidth: width);
    final overflow = painter.didExceedMaxLines;
    painter.dispose();
    _measured = (
      width: width,
      scale: scale,
      lines: lines,
      style: style,
      text: widget.summary,
      overflow: overflow,
    );
    return overflow;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      height: 1.5,
      color: theme.colorScheme.onSurfaceVariant,
    );
    final collapsible = ref.watch(
      uiPreferencesProvider.select(
        (value) => value.asData?.value.hasOptionalMetadata ?? false,
      ),
    );
    if (!collapsible) {
      return Text(
        widget.summary,
        key: const Key('series-synopsis'),
        style: style,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final overflow = _overflows(constraints.maxWidth, style);
        final collapsed = Text(
          widget.summary,
          key: const Key('series-synopsis'),
          style: style,
          maxLines: _measured!.lines,
          overflow: TextOverflow.clip,
        );
        final fadeStart = (_measured!.lines - 3) / _measured!.lines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_expanded)
              SelectableText(widget.summary, style: style)
            else if (overflow)
              // One cached detail header, outside list/grid items or reader pages.
              RepaintBoundary(
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (bounds) => LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0, fadeStart, (fadeStart + 1) / 2, 1],
                    colors: const [
                      Colors.white,
                      Colors.white,
                      Color(0x66FFFFFF),
                      Colors.transparent,
                    ],
                  ).createShader(bounds),
                  child: collapsed,
                ),
              )
            else
              collapsed,
            if (overflow)
              Align(
                alignment: Alignment.center,
                child: TextButton(
                  key: const Key('detail-summary-toggle'),
                  onPressed: () {
                    if (_expanded) {
                      // Keep a visible synopsis in place. Only reveal its start
                      // when it has scrolled above the pane before shrinking.
                      Scrollable.ensureVisible(
                        context,
                        alignmentPolicy:
                            ScrollPositionAlignmentPolicy.keepVisibleAtStart,
                      );
                    }
                    setState(() => _expanded = !_expanded);
                  },
                  child: LText(_expanded ? 'Show less' : 'Read more'),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Publication facts as label/value rows; credits keep server names and
/// localize only known roles.
class SeriesFacts extends StatelessWidget {
  const SeriesFacts({super.key, required this.metadata});
  final CatalogueMetadata metadata;
  static bool hasFacts(CatalogueMetadata metadata) =>
      metadata.authors.isNotEmpty ||
      metadata.publisher.isNotEmpty ||
      metadata.language.isNotEmpty ||
      metadata.releaseDate.isNotEmpty ||
      metadata.isbn.isNotEmpty ||
      metadata.mediaType.isNotEmpty ||
      metadata.readingDirection.isNotEmpty ||
      metadata.ageRating != null;

  @override
  Widget build(BuildContext context) {
    final roles = <String, List<String>>{};
    for (final author in metadata.authors) {
      roles.putIfAbsent(author.role, () => []).add(author.name);
    }
    final facts = <(String, String, bool)>[
      for (final role in roles.entries)
        (
          role.key.isEmpty ? 'Authors' : humanizeMetadata(role.key),
          role.value.join(', '),
          false,
        ),
      if (metadata.publisher.isNotEmpty)
        ('Publisher', metadata.publisher, false),
      if (metadata.releaseDate.isNotEmpty)
        ('Release date', metadata.releaseDate, false),
      if (metadata.language.isNotEmpty) ('Language', metadata.language, false),
      if (metadata.isbn.isNotEmpty) ('ISBN', metadata.isbn, false),
      if (metadata.mediaType.isNotEmpty)
        ('Format', catalogueFormatLabel(metadata.mediaType), false),
      if (metadata.readingDirection.isNotEmpty)
        ('Direction', humanizeMetadata(metadata.readingDirection), true),
      if (metadata.ageRating != null)
        ('Age rating', '${metadata.ageRating}', false),
    ];
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final valueStyle = theme.textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1);
        final stacked = constraints.maxWidth < 320 * scale;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (label, value, translated) in facts)
              Padding(
                padding: const EdgeInsets.only(bottom: InkSpace.sm),
                child: MergeSemantics(
                  child: stacked
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            LText(label, style: labelStyle),
                            translated
                                ? LText(value, style: valueStyle)
                                : Text(value, style: valueStyle),
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 120 * scale.clamp(1, 1.4),
                              child: LText(label, style: labelStyle),
                            ),
                            const SizedBox(width: InkSpace.md),
                            Expanded(
                              child: translated
                                  ? LText(value, style: valueStyle)
                                  : Text(value, style: valueStyle),
                            ),
                          ],
                        ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Small label on the hero backdrop (book count, status, tags).
class SeriesChip extends StatelessWidget {
  const SeriesChip({
    super.key,
    required this.label,
    this.color,
    this.dot = false,
  });
  final String label;
  final Color? color;
  final bool dot;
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
          if (dot) ...[
            DecoratedBox(
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              child: const SizedBox.square(dimension: 6),
            ),
            const SizedBox(width: InkSpace.xs + 2),
          ],
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color),
            ),
          ),
        ],
      ),
    ),
  );
}
