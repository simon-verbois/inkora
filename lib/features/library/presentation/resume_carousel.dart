import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_motion.dart';
import '../domain/catalogue.dart';
import '../domain/resume_entry.dart';
import 'catalogue_card.dart';

/// Shelf card of a saved position: the book itself for ebooks, its series
/// for comics (series title plus the shared progress label, never a file
/// name). Null for comic books without a series.
CatalogueItem? resumeShelfItem(ResumeEntry entry) {
  if (entry.isEbook) return entry.item;
  final id = entry.item.seriesId;
  if (id == null || id.isEmpty) return null;
  return CatalogueItem(
    kind: CatalogueKind.series,
    id: id,
    title: entry.seriesTitle,
    libraryId: entry.item.libraryId,
    modified: entry.item.modified,
    available: entry.item.available,
    deleted: entry.item.deleted,
    membershipRemoved: entry.item.membershipRemoved,
  );
}

/// One entry per reading unit (series or ebook), first entry wins.
Map<String, ResumeEntry> _byReadingUnit(List<ResumeEntry> entries) {
  final reading = <String, ResumeEntry>{};
  for (final entry in entries) {
    if (resumeShelfItem(entry) != null) {
      reading.putIfAbsent(entry.readingIdentity, () => entry);
    }
  }
  return reading;
}

/// Cover-led saved positions, with the next book peeking into the viewport.
/// Every card opens its saved book directly; Back returns Home.
class ResumeCarousel extends StatelessWidget {
  const ResumeCarousel({
    super.key,
    required this.entries,
    this.onViewAll,
    this.columns,
    this.onMarkReading,
    this.bleed = 0,
  });
  final List<ResumeEntry> entries;

  /// Page margin the carousel runs under on both sides (see
  /// [CatalogueShelf.bleed]); the caller leaves those margins unpadded.
  final double bleed;
  final int? columns;
  final void Function(ResumeEntry entry, bool read)? onMarkReading;

  /// Destination of the end card shown when more than
  /// [CatalogueShelf.maxItems] positions exist (reading history on Home).
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final reading = _byReadingUnit(entries);
    return CatalogueShelf(
      key: const PageStorageKey('resume-carousel'),
      onViewAll: onViewAll,
      columns: columns,
      bleed: bleed,
      viewAllLabel: 'Reading history',
      items: [for (final entry in reading.values) resumeShelfItem(entry)!],
      resumeEntries: reading,
      onMarkReading: onMarkReading == null
          ? null
          : (item, read) {
              final entry = reading[item.identity];
              if (entry != null && entry.item.canOpen && !entry.onDeck) {
                onMarkReading!(entry, read);
              }
            },
      onOpen: (item) {
        final book = reading[item.identity]?.item;
        if (book == null || !book.canOpen) return;
        context.pushNamed(
          'reader',
          pathParameters: {'id': book.id},
          extra: book.isEbook ? null : InkoraRouteMotion.slide,
        );
      },
    );
  }
}
