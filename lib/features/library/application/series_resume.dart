import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/resume_entry.dart';
import '../domain/volume_progress.dart';
import 'catalogue_providers.dart';

/// The series' Continue reading entries: the in-progress one (`reading`) and
/// the server's next volume (`next`, On Deck).
({ResumeEntry? reading, ResumeEntry? next}) seriesResume(
  List<ResumeEntry> entries,
  String seriesId,
) {
  ResumeEntry? reading, next;
  for (final entry in entries) {
    if (!entry.item.canOpen || entry.item.seriesId != seriesId) continue;
    if (entry.onDeck) {
      next ??= entry;
    } else {
      reading ??= entry;
    }
  }
  return (reading: reading, next: next);
}

/// Book ids of the series' resume entries; a value (record) so widgets
/// rebuild only when the series' own choice changes, not on page saves.
final seriesResumeIdsProvider = Provider.autoDispose
    .family<({String? reading, String? next}), String>(
      (ref, seriesId) => ref.watch(
        resumeEntriesProvider.select((state) {
          final resume = seriesResume(
            state.asData?.value ?? const [],
            seriesId,
          );
          return (reading: resume.reading?.item.id, next: resume.next?.item.id);
        }),
      ),
    );

/// The volume a series continues with, or null when the series is finished.
SeriesVolume? currentVolume(
  SeriesProgress progress,
  ({String? reading, String? next}) resume,
) {
  final index = progress.currentIndex(
    resumeBookId: resume.reading,
    nextBookId: resume.next,
  );
  return index == null ? null : progress.volumes[index];
}
