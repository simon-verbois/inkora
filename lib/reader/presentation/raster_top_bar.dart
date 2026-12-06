import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/l10n/app_strings.dart';
import '../../features/library/data/catalogue_store.dart';
import '../../features/library/domain/catalogue.dart';
import '../../features/library/presentation/progress_format.dart';
import '../data/reader_repository.dart';
import '../domain/reader_manifest.dart';
import 'reader_chrome.dart';
import 'reader_details.dart';

/// Series title and volume number for the top bar.
typedef ReaderHeading = ({String? series, String title, double number});

/// One local catalogue lookup per opened book (titles do not change while
/// reading): no per-page or per-frame query, and no network request.
Future<ReaderHeading> loadReaderHeading(
  ReaderRepository repository,
  ReaderManifest manifest,
) async {
  try {
    final store = CatalogueStore(
      repository.store.database,
      manifest.accountId,
      applyLibraryVisibility: false,
    );
    final seriesId = manifest.seriesId;
    final (book, series) = await (
      store.item(CatalogueKind.book, manifest.bookId).first,
      seriesId == null || seriesId.isEmpty
          ? Future<CatalogueItem?>.value()
          : store.item(CatalogueKind.series, seriesId).first,
    ).wait;
    return (
      series: series?.title,
      title: book?.title ?? manifest.title,
      number: book?.number ?? 0.0,
    );
  } catch (_) {
    return (series: null, title: manifest.title, number: 0.0);
  }
}

/// Series (or book) title with the volume/page subtitle.
class RasterTopBar extends StatelessWidget {
  const RasterTopBar({
    super.key,
    required this.manifest,
    required this.heading,
    required this.page,
    required this.onBack,
    required this.onDetails,
    required this.onSeries,
  });
  final ReaderManifest manifest;
  final Future<ReaderHeading>? heading;
  final ValueListenable<int> page;
  final VoidCallback onBack, onDetails, onSeries;

  @override
  Widget build(BuildContext context) => FutureBuilder<ReaderHeading>(
    future: heading,
    builder: (context, snapshot) {
      final seriesTitle = snapshot.data?.series;
      final volume = seriesTitle == null ? 0.0 : snapshot.data!.number;
      final count = manifest.pages.length;
      return ReaderTopBar(
        title: seriesTitle ?? manifest.title,
        onBack: onBack,
        subtitle: ValueListenableBuilder<int>(
          valueListenable: page,
          builder: (context, index, _) => Text(
            readerPositionLabel(
              AppStrings.of(context),
              index: index,
              count: count,
              volume: volume,
              lead: seriesTitle == null
                  ? null
                  : snapshot.data?.title ?? manifest.title,
            ),
            key: const Key('reader-subtitle'),
          ),
        ),
        actions: [
          ReaderSeriesButton(manifest: manifest, onPressed: onSeries),
          ReaderDetailsButton(manifest: manifest, onPressed: onDetails),
        ],
      );
    },
  );
}
