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

class CatalogueShelf extends StatelessWidget {
  static const maxItems = 10;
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
    this.bleed = 0,
  });
  final List<CatalogueItem> items;
  final double cardWidth;
  final int? columns;
  final Map<String, ResumeEntry> resumeEntries;
  final ValueChanged<CatalogueItem>? onOpen;
  final VoidCallback? onViewAll;
  final String viewAllLabel;

  final void Function(CatalogueItem item, bool read)? onMarkReading;

  /// Width of the page margin the shelf runs under on both sides (the parent
  /// leaves those margins unpadded). Covers keep the size of the grids below
  /// and rest on the margins; scrolled cards show through them, so the part of
  /// the neighbouring cards at either screen edge tells that the row scrolls.
  final double bleed;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final visible = items
          .take(CatalogueShelf.maxItems)
          .toList(growable: false);
      // The column that lines up with the page margins and the grids below.
      final extent = constraints.maxWidth - 2 * bleed;
      final grid = columns != null || extent >= 600;
      final gap = columns != null && extent + 32 >= 600 ? 12.0 : 10.0;
      // The end card leads to the full list only when the shelf is truncated.
      final viewAll =
          onViewAll != null && items.length > CatalogueShelf.maxItems;
      final cards = visible.length + (viewAll ? 1 : 0);
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final width = grid
          ? catalogueCoverWidth(extent + 32, columns: columns)
          : scale > 1.3
          ? 160.0
          : math.min(cardWidth, (extent - 30) / 3.2).clamp(72.0, 160.0);
      final markReading = onMarkReading;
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
        scrollDirection: Axis.horizontal,
        padding: EdgeInsets.symmetric(horizontal: bleed),
        itemCount: cards,
        separatorBuilder: (_, _) => SizedBox(width: gap),
        itemBuilder: (_, index) => SizedBox(
          width: width,
          child: index == visible.length
              ? _ShelfViewAllCard(label: viewAllLabel, onTap: onViewAll!)
              : InkCoverTile(
                  item: visible[index],
                  titleMaxLines: 1,
                  resume:
                      resumeEntries[visible[index].identity] ??
                      resumeEntries[visible[index].id],
                  onOpen: onOpen,
                  onMarkReading: markReading == null
                      ? null
                      : (read) => markReading(visible[index], read),
                ),
        ),
      );
      return SizedBox(
        height:
            width / InkoraLayout.coverRatio +
            InkSpace.xs +
            labelHeight.ceilToDouble(),
        child: list,
      );
    },
  );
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
