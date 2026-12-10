import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_theme.dart';
import '../domain/catalogue.dart';
import '../domain/resume_entry.dart';
import 'catalogue_card.dart';
import 'catalogue_presentation.dart';
import 'progress_format.dart';

class CatalogueShelf extends StatefulWidget {
  static const maxItems = 10;

  /// Scroll distance over which the edge glow fades out at the end of the row.
  static const glowFade = 24.0;
  const CatalogueShelf({
    super.key,
    required this.items,
    this.cardWidth = 120,
    this.columns,
    this.resumeEntries = const {},
    this.onOpen,
    this.onViewAll,
    this.viewAllLabel = 'Browse all books',
    this.onMarkReading,
    this.bleedEnd = 0,
  });
  final List<CatalogueItem> items;
  final double cardWidth;
  final int? columns;
  final Map<String, ResumeEntry> resumeEntries;
  final ValueChanged<CatalogueItem>? onOpen;
  final VoidCallback? onViewAll;
  final String viewAllLabel;

  final void Function(CatalogueItem item, bool read)? onMarkReading;

  /// Width of the page margin the shelf runs under on its end side (the parent
  /// leaves that margin unpadded). Covers keep the size of the grids below;
  /// when more cards exist than columns, a soft glow lights that margin to show
  /// that the row scrolls.
  final double bleedEnd;

  @override
  State<CatalogueShelf> createState() => _CatalogueShelfState();
}

class _CatalogueShelfState extends State<CatalogueShelf> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// 1 while more cards wait beyond the edge, fading to 0 at the last one.
  double _edgeStrength() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) {
      return 1;
    }
    final position = _scroll.position;
    return ((position.maxScrollExtent - position.pixels) /
            CatalogueShelf.glowFade)
        .clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final items = widget.items;
      final columns = widget.columns;
      final bleed = widget.bleedEnd;
      final visible = items
          .take(CatalogueShelf.maxItems)
          .toList(growable: false);
      // The column that lines up with the page margins and the grids below.
      final extent = constraints.maxWidth - bleed;
      final grid = columns != null || extent >= 600;
      final gap = columns != null && extent + 32 >= 600 ? 12.0 : 10.0;
      // The end card leads to the full list only when the shelf is truncated.
      final viewAll =
          widget.onViewAll != null && items.length > CatalogueShelf.maxItems;
      final cards = visible.length + (viewAll ? 1 : 0);
      final count = catalogueColumnCount(extent + 32, columns: columns);
      final glowing = bleed > 0 && grid && cards > count;
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final width = grid
          ? catalogueCoverWidth(extent + 32, columns: columns)
          : scale > 1.3
          ? 160.0
          : math.min(widget.cardWidth, (extent - 30) / 3.2).clamp(72.0, 160.0);
      final resumeEntries = widget.resumeEntries;
      final onMarkReading = widget.onMarkReading;
      final theme = Theme.of(context);
      final strings = AppStrings.of(context);
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        ellipsis: '…',
      );
      double labelHeight = 0;
      for (final item in visible) {
        final resume = resumeEntries[item.identity] ?? resumeEntries[item.id];
        painter
          ..text = TextSpan(
            text: item.kind == CatalogueKind.book
                ? item.title
                : resume?.seriesTitle ?? item.title,
            style: catalogueTitleStyle(context, width),
          )
          ..maxLines = 1
          ..layout(maxWidth: width);
        final titleHeight = painter.height;
        painter
          ..text = TextSpan(
            text: resume == null
                ? catalogueDescription(item, context: context)
                : formatResumeProgress(strings, resume).label,
            style: theme.textTheme.meta,
          )
          ..maxLines = 1
          ..layout(maxWidth: width);
        labelHeight = math.max(labelHeight, titleHeight + painter.height);
      }
      painter.dispose();
      final list = ListView.separated(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        padding: EdgeInsetsDirectional.only(end: bleed),
        itemCount: cards,
        separatorBuilder: (_, _) => SizedBox(width: gap),
        itemBuilder: (_, index) => SizedBox(
          width: width,
          child: index == visible.length
              ? _ShelfViewAllCard(
                  label: widget.viewAllLabel,
                  onTap: widget.onViewAll!,
                )
              : InkCoverTile(
                  item: visible[index],
                  titleMaxLines: 1,
                  resume:
                      resumeEntries[visible[index].identity] ??
                      resumeEntries[visible[index].id],
                  onOpen: widget.onOpen,
                  onMarkReading: onMarkReading == null
                      ? null
                      : (read) => onMarkReading(visible[index], read),
                ),
        ),
      );
      return SizedBox(
        height:
            width / InkoraLayout.coverRatio +
            InkSpace.xs +
            labelHeight.ceilToDouble(),
        child: glowing
            ? Stack(
                children: [
                  // The cards stop at the grid's edge; the margin only glows.
                  Positioned.fill(
                    child: ClipRect(
                      clipper: _EndInsetClipper(
                        inset: bleed,
                        textDirection: Directionality.of(context),
                      ),
                      child: list,
                    ),
                  ),
                  PositionedDirectional(
                    end: 0,
                    top: 0,
                    // Only beside the covers, not the labels under them.
                    height: width / InkoraLayout.coverRatio,
                    width: bleed,
                    child: IgnorePointer(
                      child: ListenableBuilder(
                        listenable: _scroll,
                        builder: (context, _) =>
                            _EdgeGlow(strength: _edgeStrength()),
                      ),
                    ),
                  ),
                ],
              )
            : list,
      );
    },
  );
}

/// Clips [inset] off the end side, so a list that runs under the page margin
/// still shows its cards only up to the grid's edge.
class _EndInsetClipper extends CustomClipper<Rect> {
  const _EndInsetClipper({required this.inset, required this.textDirection});
  final double inset;
  final TextDirection textDirection;

  @override
  Rect getClip(Size size) => textDirection == TextDirection.rtl
      ? Rect.fromLTRB(inset, 0, size.width, size.height)
      : Rect.fromLTRB(0, 0, size.width - inset, size.height);

  @override
  bool shouldReclip(_EndInsetClipper old) =>
      old.inset != inset || old.textDirection != textDirection;
}

/// Soft accent glow on the screen edge: more cards wait beyond it. Decorative
/// only, so it never takes touches and stays out of the semantics tree.
class _EdgeGlow extends StatelessWidget {
  const _EdgeGlow({required this.strength});
  final double strength;

  @override
  Widget build(BuildContext context) {
    if (strength < .01) return const SizedBox.shrink();
    final accent = Theme.of(context).colorScheme.primary;
    return ExcludeSemantics(
      child: Opacity(
        opacity: strength,
        // Fades out toward the top and bottom, so it reads as light, not a bar.
        child: ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Color(0x00000000),
              Color(0xFF000000),
              Color(0xFF000000),
              Color(0x00000000),
            ],
            stops: [0, .3, .7, 1],
          ).createShader(bounds),
          child: DecoratedBox(
            key: const Key('shelf-edge-glow'),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: AlignmentDirectional.centerStart,
                end: AlignmentDirectional.centerEnd,
                // Nothing next to the card, then a faint rise to the edge.
                colors: [
                  accent.withValues(alpha: 0),
                  accent.withValues(alpha: 0),
                  accent.withValues(alpha: .07),
                  accent.withValues(alpha: .2),
                ],
                stops: const [0, .35, .7, 1],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The final carousel destination shares cover geometry without loading artwork.
class _ShelfViewAllCard extends StatelessWidget {
  const _ShelfViewAllCard({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: context.tr(label),
        excludeSemantics: true,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: ValueKey('shelf-view-all-$label'),
            borderRadius: InkRadius.small,
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: InkoraLayout.coverRatio,
                  child: Ink(
                    decoration: BoxDecoration(
                      color: InkoraColors.of(context).raised
                          .withValues(alpha: .5),
                      border: Border.all(
                        color: InkoraColors.of(context).border,
                      ),
                      borderRadius: InkRadius.small,
                    ),
                    child: Center(
                      child: Icon(
                        InkIcons.squaresFour,
                        size: 32,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: InkSpace.xs),
                LText(
                  'View all',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: catalogueTitleStyle(context, constraints.maxWidth),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
