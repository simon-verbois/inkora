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
  });
  final List<CatalogueItem> items;
  final double cardWidth;
  final int? columns;
  final Map<String, ResumeEntry> resumeEntries;
  final ValueChanged<CatalogueItem>? onOpen;
  final VoidCallback? onViewAll;
  final String viewAllLabel;

  final void Function(CatalogueItem item, bool read)? onMarkReading;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final visible = items.take(maxItems).toList(growable: false);
      final scale = MediaQuery.textScalerOf(context).scale(1);
      final width = columns != null || constraints.maxWidth >= 600
          ? catalogueCoverWidth(constraints.maxWidth + 32, columns: columns)
          : scale > 1.3
          ? 160.0
          : math
                .min(cardWidth, (constraints.maxWidth - 30) / 3.2)
                .clamp(72.0, 160.0);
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
      final gap = columns != null && constraints.maxWidth + 32 >= 600
          ? 12.0
          : 10.0;
      // The end card leads to the full list only when the shelf is truncated.
      final viewAll = onViewAll != null && items.length > maxItems;
      return SizedBox(
        height:
            width / InkoraLayout.coverRatio +
            InkSpace.xs +
            labelHeight.ceilToDouble(),
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: visible.length + (viewAll ? 1 : 0),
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
                    onMarkReading: onMarkReading == null
                        ? null
                        : (read) => onMarkReading!(visible[index], read),
                  ),
          ),
        ),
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
