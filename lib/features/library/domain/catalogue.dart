import 'catalogue_filters.dart';
import 'catalogue_metadata.dart';

enum CatalogueKind { library, series, book, collection, readlist }

enum CatalogueSort { title, titleDescending, recentlyUpdated, sequence }

/// Download eligibility shared by every download entry point (volume rows,
/// grid tiles, cover menus, selection and series downloads): an available
/// book that is an ebook (Komga reports no pages for EPUB) or has pages.
bool isDownloadableBook({
  required bool available,
  required bool ebook,
  required int pageCount,
}) => available && (ebook || pageCount > 0);

/// Metadata only. Credentials and local reader/outbox state never enter snapshots.
final class CatalogueItem {
  const CatalogueItem({
    required this.kind,
    required this.id,
    required this.title,
    this.readingStatus = ReadingStatus.unread,
    this.readPage,
    this.readModified,
    this.sortTitle = '',
    this.summary = '',
    this.metadata = const CatalogueMetadata(),
    this.searchText = '',
    this.libraryId,
    this.seriesId,
    this.number = 0,
    this.itemCount = 0,
    this.pageCount = 0,
    this.modified = 0,
    this.deleted = false,
    this.available = true,
    this.ordered = false,
    this.members = const [],
    this.membershipRemoved = false,
  });
  final CatalogueKind kind;
  final String id;
  final String title;
  final ReadingStatus readingStatus;

  /// Zero-based server page of an in-progress book in the catalogue snapshot
  /// and the server's progress version (`readProgress.lastModified`). Both
  /// are snapshot data: local reader/outbox state is layered on top.
  final int? readPage;
  final String? readModified;
  final String sortTitle;
  final String summary;
  final CatalogueMetadata metadata;
  final String searchText;
  final String? libraryId;
  final String? seriesId;
  final double number;
  final int itemCount;
  final int pageCount;
  final int modified;
  final bool deleted;
  final bool available;
  final bool ordered;
  final List<String> members;
  final bool membershipRemoved;
  bool get isEbook =>
      kind == CatalogueKind.book &&
      (metadata.mediaType == 'application/epub+zip' ||
          metadata.mediaType == 'application/pdf');

  /// Kind namespaces prevent book and series IDs from colliding in mixed shelves.
  String get identity => '${kind.name}:$id';

  bool get canOpen => available && !deleted && !membershipRemoved;

  /// Whether this book can be queued for download ([isDownloadableBook]).
  bool get canDownload =>
      kind == CatalogueKind.book &&
      isDownloadableBook(
        available: canOpen,
        ebook: isEbook,
        pageCount: pageCount,
      );
}

final class CatalogueQuery {
  const CatalogueQuery({
    required this.kind,
    this.libraryId,
    this.seriesId,
    this.groupKind,
    this.groupId,
    this.readingUnits = false,
    this.search = '',
    this.sort = CatalogueSort.title,
    this.showUnavailable = true,
    this.filters = const MetadataFilters(),
    this.page = 0,
    this.pageSize = 30,
    this.initialWindowSize = 60,
  });
  final CatalogueKind kind;
  final String? libraryId;
  final String? seriesId;
  final CatalogueKind? groupKind;
  final String? groupId;

  /// Project ebook books alongside comic series without changing server identity.
  final bool readingUnits;
  final String search;
  final CatalogueSort sort;
  final bool showUnavailable;
  final MetadataFilters filters;
  final int page;
  final int pageSize;

  /// Retained feed prefix requested when changing sort without moving the view.
  final int initialWindowSize;

  @override
  bool operator ==(Object other) =>
      other is CatalogueQuery &&
      kind == other.kind &&
      readingUnits == other.readingUnits &&
      libraryId == other.libraryId &&
      seriesId == other.seriesId &&
      groupKind == other.groupKind &&
      groupId == other.groupId &&
      search == other.search &&
      sort == other.sort &&
      showUnavailable == other.showUnavailable &&
      filters == other.filters &&
      page == other.page &&
      pageSize == other.pageSize &&
      initialWindowSize == other.initialWindowSize;
  @override
  int get hashCode => Object.hash(
    kind,
    readingUnits,
    libraryId,
    seriesId,
    groupKind,
    groupId,
    search,
    sort,
    showUnavailable,
    filters,
    page,
    pageSize,
    initialWindowSize,
  );
}

final class LocalCataloguePage {
  const LocalCataloguePage(this.items, this.total, this.lastUpdated);
  final List<CatalogueItem> items;
  final int total;
  final DateTime? lastUpdated;
}

final class RemoteCataloguePage {
  const RemoteCataloguePage({
    required this.items,
    required this.number,
    required this.totalElements,
    required this.totalPages,
    required this.last,
  });
  final List<CatalogueItem> items;
  final int number;
  final int totalElements;
  final int totalPages;
  final bool last;
}

abstract interface class CatalogueRemote {
  Future<RemoteCataloguePage> fetch(CatalogueKind kind, int page);
  void cancel();
}

/// What one kind of the catalogue looks like at a glance: how many items it
/// has and when the most recently modified one changed.
final class KindSignature {
  const KindSignature(this.total, this.latest);
  final int total;
  final int latest;

  @override
  bool operator ==(Object other) =>
      other is KindSignature && other.total == total && other.latest == latest;

  @override
  int get hashCode => Object.hash(total, latest);

  @override
  String toString() => 'KindSignature($total, $latest)';
}

/// A cheap fingerprint of the account's catalogue, built the same way from the
/// server (a handful of one-item requests) and from the local snapshot. Equal
/// fingerprints mean a full refresh would download exactly what is stored.
final class CatalogueProbe {
  const CatalogueProbe({
    required this.libraries,
    required this.kinds,
    required this.progress,
  });

  /// `id|title|available` of every library, sorted.
  final List<String> libraries;

  /// Series, books, collections and read lists.
  final Map<CatalogueKind, KindSignature> kinds;

  /// Books with reading progress, and when that progress last changed.
  final KindSignature progress;

  bool matches(CatalogueProbe other) =>
      libraries.length == other.libraries.length &&
      [for (var i = 0; i < libraries.length; i++) libraries[i]]
          .every((library) => other.libraries.contains(library)) &&
      progress == other.progress &&
      kinds.length == other.kinds.length &&
      kinds.entries.every((entry) => other.kinds[entry.key] == entry.value);
}

/// `id|title` of the libraries that are currently available, sorted.
List<String> libraryFingerprints(Iterable<CatalogueItem> libraries) => [
  for (final library in libraries)
    if (library.available) '${library.id}|${library.title}',
]..sort();

/// Milliseconds of a Komga progress timestamp; 0 when absent or unparsable.
int readTimestamp(String? value) => value == null
    ? 0
    : DateTime.tryParse(value)?.toUtc().millisecondsSinceEpoch ?? 0;

/// Remotes that can fingerprint the catalogue without downloading it.
abstract interface class CatalogueProbeSource {
  Future<CatalogueProbe> probe();
}

final class CatalogueRefreshState {
  const CatalogueRefreshState({this.busy = false, this.message});
  final bool busy;
  final String? message;
}
