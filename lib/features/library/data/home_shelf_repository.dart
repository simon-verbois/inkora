import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show listEquals;

import '../../../core/network/komga/komga_client.dart';
import '../../../core/network/komga/komga_models.dart';
import '../../../core/storage/app_database.dart';
import '../domain/catalogue.dart';
import '../domain/home_shelf.dart';
import 'catalogue_store.dart';
import 'komga_catalogue_remote.dart';

/// Number of entries kept per Home server list (Keep reading and On deck are
/// not limited by it).
const homeShelfSize = 10;

/// What a shelf card shows. Comparing identities alone hid edited titles, new
/// book counts and progress until the set of entries changed.
String _shelfSignature(CatalogueItem item) => [
  item.identity,
  item.title,
  item.modified,
  item.itemCount,
  item.pageCount,
  item.readingStatus.name,
  item.readPage,
  item.readModified,
  item.libraryId,
  item.seriesId,
  item.number,
  item.available,
].join('|');

bool _sameShelves(
  Map<HomeShelf, List<CatalogueItem>> a,
  Map<HomeShelf, List<CatalogueItem>> b,
) =>
    a.length == b.length &&
    a.keys.every(
      (shelf) =>
          b.containsKey(shelf) &&
          listEquals(
            [for (final item in a[shelf]!) _shelfSignature(item)],
            [for (final item in b[shelf]!) _shelfSignature(item)],
          ),
    );

/// The server lists of Home (recently added, released, updated and read).
/// Each is an independent durable snapshot: a failed or partial fetch never
/// replaces the last complete list, so Home keeps them offline.
final class HomeShelfRepository {
  HomeShelfRepository(this.catalogue, this.client, {required this.isCurrent});
  final CatalogueStore catalogue;
  final KomgaClient client;
  final bool Function() isCurrent;
  AppDatabase get database => catalogue.database;
  String get accountId => catalogue.accountId;
  bool _closed = false;
  CancelToken? _token;
  Future<void>? _refresh;
  DateTime? _lastAttempt;

  Future<void> refresh({bool force = false}) {
    if (_closed || !isCurrent()) return Future.value();
    if (_refresh != null) return _refresh!;
    if (!force &&
        _lastAttempt != null &&
        DateTime.now().difference(_lastAttempt!) <
            const Duration(seconds: 30)) {
      return Future.value();
    }
    _lastAttempt = DateTime.now();
    return _refresh = _fetch().whenComplete(() => _refresh = null);
  }

  Future<void> _fetch() async {
    final token = _token = CancelToken();
    try {
      await Future.wait([
        for (final shelf in HomeShelf.serverLists) _fetchShelf(shelf, token),
      ]);
    } finally {
      if (identical(_token, token)) _token = null;
    }
  }

  Future<void> _fetchShelf(HomeShelf shelf, CancelToken token) async {
    try {
      final kind = shelf.kind;
      final page = await switch (shelf) {
        HomeShelf.releasedBooks => client.homeShelfPage<Map<String, dynamic>>(
          'books',
          jsonObject,
          sort: 'metadata.releaseDate,desc',
          size: homeShelfSize,
          cancelToken: token,
        ),
        HomeShelf.addedBooks => client.homeShelfPage<Map<String, dynamic>>(
          'books',
          jsonObject,
          // Komga's web UI sorts by creation date. The `latest`
          // endpoint sorts by last modification, so a metadata refresh of one
          // series would push all its books ahead of the newly added ones.
          sort: 'createdDate,desc',
          size: homeShelfSize,
          cancelToken: token,
        ),
        HomeShelf.addedSeries => client.homeShelfPage<Map<String, dynamic>>(
          'series',
          jsonObject,
          path: 'new',
          size: homeShelfSize,
          cancelToken: token,
        ),
        HomeShelf.updatedSeries => client.homeShelfPage<Map<String, dynamic>>(
          'series',
          jsonObject,
          path: 'updated',
          size: homeShelfSize,
          cancelToken: token,
        ),
        HomeShelf.readBooks => client.homeShelfPage<Map<String, dynamic>>(
          'books',
          jsonObject,
          sort: 'readProgress.readDate,desc',
          readStatus: 'READ',
          size: homeShelfSize,
          cancelToken: token,
        ),
        _ => throw ArgumentError('Not a server list'),
      };
      // Reject a malformed entry before it replaces the stored list.
      for (final item in page.items) {
        parseCatalogueItem(item, kind);
      }
      if (_closed || !isCurrent()) return;
      final payload = jsonEncode(page.items);
      final stored =
          await (database.select(database.homeShelfSnapshots)..where(
                (row) =>
                    row.accountId.equals(accountId) &
                    row.shelf.equals(shelf.name),
              ))
              .getSingleOrNull();
      // An unchanged list must not wake every Home watcher.
      if (stored?.payload == payload) return;
      await database
          .into(database.homeShelfSnapshots)
          .insertOnConflictUpdate(
            HomeShelfSnapshotsCompanion.insert(
              accountId: accountId,
              shelf: shelf.name,
              payload: payload,
              updatedAt: DateTime.now().toUtc(),
            ),
          );
    } catch (_) {
      // Offline, authentication (owned by KomgaClient/session) and malformed
      // responses keep the last complete list.
    }
  }

  /// The visible entries of each list, in server order. A list that was never
  /// fetched is absent.
  Stream<Map<HomeShelf, List<CatalogueItem>>> watch() =>
      Stream<void>.multi((controller) {
        final publications = catalogue.watchPublications().listen(
          controller.add,
          onError: controller.addError,
        );
        final snapshots = watchTables(database, {
          database.homeShelfSnapshots,
        }).listen(controller.add, onError: controller.addError);
        controller.onCancel = () async {
          await publications.cancel();
          await snapshots.cancel();
        };
      }).asyncMap((_) => _read()).distinct(_sameShelves);

  Future<Map<HomeShelf, List<CatalogueItem>>> _read() async {
    final rows = await (database.select(
      database.homeShelfSnapshots,
    )..where((row) => row.accountId.equals(accountId))).get();
    final visible = await catalogue.libraryVisibility();
    final shelves = <HomeShelf, List<CatalogueItem>>{};
    for (final row in rows) {
      final shelf = HomeShelf.serverLists
          .where((value) => value.name == row.shelf)
          .firstOrNull;
      if (shelf == null) continue;
      final items = <CatalogueItem>[];
      try {
        for (final json in jsonDecode(row.payload) as List) {
          try {
            final item = parseCatalogueItem(json, shelf.kind);
            if (!item.deleted && visible(item.libraryId)) items.add(item);
          } on Object {
            // One unparsable cached entry never hides the whole list.
          }
        }
      } on Object {
        continue;
      }
      shelves[shelf] = List.unmodifiable(items);
    }
    return shelves;
  }

  void close() {
    _closed = true;
    _token?.cancel();
  }
}
