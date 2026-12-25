import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/storage/app_database.dart';
import 'package:inkora/features/library/data/catalogue_store.dart';
import 'package:inkora/features/library/data/home_shelf_repository.dart';
import 'package:inkora/features/library/domain/catalogue.dart';
import 'package:inkora/features/library/domain/home_shelf.dart';

import '../../../support/connection_fakes.dart';

Map<String, dynamic> _json(String name) =>
    jsonDecode(File('test/fixtures/komga/1.28.1/$name').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  late AppDatabase database;
  late CatalogueStore catalogue;
  late HomeShelfRepository repository;
  late FixtureAdapter adapter;
  var fail = false;
  String? renamed;
  setUp(() {
    renamed = null;
    fail = false;
    database = AppDatabase(NativeDatabase.memory());
    catalogue = CatalogueStore(database, 'account');
    adapter = FixtureAdapter((options) {
      if (fail) return jsonResponse({'error': 'down'}, status: 503);
      final series = options.uri.path.contains('/series');
      final body = series
          ? _json('catalogue/deployed-library-series.json')
          : _json('resume-books.json');
      if (series && renamed != null) {
        final content = body['content'] as List;
        final first = content.first as Map<String, dynamic>;
        (first['metadata'] as Map<String, dynamic>)['title'] = renamed;
      }
      return jsonResponse(body);
    });
    repository = HomeShelfRepository(
      catalogue,
      fixtureClient(savedSession.endpoint, savedSession.credentials, adapter),
      isCurrent: () => true,
    );
  });
  tearDown(() async {
    repository.close();
    repository.client.close();
    await database.close();
  });

  test(
    'fetches Komga\'s five dashboard lists with their own sorting',
    () async {
      await repository.refresh();
      final requests = {
        for (final request in adapter.requests)
          request.uri.path.split('/api/v1/').last: request.uri.queryParameters,
      };
      expect(requests.keys, {'books', 'series/new', 'series/updated'});
      expect(requests['series/new']!['size'], '$homeShelfSize');
      final books = adapter.requests
          .where((request) => request.uri.path.endsWith('/books'))
          .map((request) => request.uri.queryParameters)
          .toList();
      expect(
        books.map((query) => query['sort']),
        unorderedEquals([
          'metadata.releaseDate,desc',
          // Recently added follows creation, not the `latest` endpoint's
          // last-modified order.
          'createdDate,desc',
          'readProgress.readDate,desc',
        ]),
      );
      expect(
        books.singleWhere(
          (query) => query['sort'] == 'readProgress.readDate,desc',
        )['read_status'],
        'READ',
      );
      final shelves = await repository.watch().first;
      expect(shelves.keys, unorderedEquals(HomeShelf.serverLists));
      expect(
        shelves[HomeShelf.addedSeries]!.every(
          (item) => item.kind == CatalogueKind.series,
        ),
        isTrue,
      );
      expect(
        shelves[HomeShelf.readBooks]!.every(
          (item) => item.kind == CatalogueKind.book,
        ),
        isTrue,
      );
    },
  );

  test('a failed refresh keeps the last complete lists offline', () async {
    await repository.refresh();
    final before = await repository.watch().first;
    expect(before[HomeShelf.addedBooks], isNotEmpty);
    fail = true;
    await repository.refresh(force: true);
    final after = await repository.watch().first;
    expect(
      after[HomeShelf.addedBooks]!.map((item) => item.id),
      before[HomeShelf.addedBooks]!.map((item) => item.id),
    );
  });

  test('a list that was never fetched is absent', () async {
    expect(await repository.watch().first, isEmpty);
  });

  test('library visibility filters every list', () async {
    await repository.refresh();
    await catalogue.visibility.save({});
    final hidden = await repository.watch().first;
    expect(hidden.values.every((items) => items.isEmpty), isTrue);
    await catalogue.visibility.save(null);
    final shown = await repository.watch().first;
    expect(shown[HomeShelf.releasedBooks], isNotEmpty);
  });

  test('refreshes at most once per interval unless forced', () async {
    await repository.refresh();
    final count = adapter.requests.length;
    await repository.refresh();
    expect(adapter.requests, hasLength(count));
    await repository.refresh(force: true);
    expect(adapter.requests.length, count * 2);
  });

  test('a title edited on the server reaches an open Home', () async {
    await repository.refresh();
    final emissions = <String>[];
    final subscription = repository.watch().listen(
      (shelves) => emissions.add(shelves[HomeShelf.addedSeries]!.first.title),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    renamed = 'Renamed on the server';
    await repository.refresh(force: true);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await subscription.cancel();
    expect(emissions.last, 'Renamed on the server');
    expect(emissions.first, isNot('Renamed on the server'));
  });
}
