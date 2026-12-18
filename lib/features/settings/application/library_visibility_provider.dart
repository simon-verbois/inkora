import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connection/application/session_controller.dart';
import '../../library/application/catalogue_providers.dart';
import '../../library/data/catalogue_store.dart';
import '../../library/data/komga_catalogue_remote.dart';
import '../../library/data/library_visibility_store.dart';
import '../../library/domain/catalogue.dart';

final libraryVisibilityStoreProvider =
    FutureProvider.autoDispose<LibraryVisibilityStore?>((ref) async {
      final repository = await ref.watch(catalogueRepositoryProvider.future);
      return repository?.store.visibility;
    });

final libraryVisibilityProvider = StreamProvider.autoDispose<Set<String>?>((
  ref,
) async* {
  final store = await ref.watch(libraryVisibilityStoreProvider.future);
  if (store == null) {
    yield null;
    return;
  }
  yield* store.watch();
});

// Read the authenticated snapshot without the display filter so hidden
// libraries can always be selected again. Never include historical tombstones.
final accessibleLibrariesProvider =
    StreamProvider.autoDispose<List<CatalogueItem>>((ref) async* {
      final repository = await ref.watch(catalogueRepositoryProvider.future);
      if (repository == null) {
        yield [];
        return;
      }
      final store = CatalogueStore(
        repository.store.database,
        repository.store.accountId,
        applyLibraryVisibility: false,
      );
      yield* store.watchAvailableLibraries();
    });

final accountVisibilityStoreProvider = FutureProvider.autoDispose
    .family<LibraryVisibilityStore, String>(
      (ref, account) async =>
          LibraryVisibilityStore(await ref.watch(databaseProvider), account),
    );
final accountVisibilityProvider = StreamProvider.autoDispose
    .family<Set<String>?, String>((ref, account) async* {
      yield* (await ref.watch(accountVisibilityStoreProvider(account).future))
          .watch();
    });
final accountLibrariesProvider = StreamProvider.autoDispose
    .family<List<CatalogueItem>, String>((ref, account) async* {
      final database = await ref.watch(databaseProvider);
      final store = CatalogueStore(
        database,
        account,
        applyLibraryVisibility: false,
      );
      List<CatalogueItem>? remoteLibraries;
      await for (final cached in store.watchAvailableLibraries()) {
        if (!ref.mounted) return;
        if (cached.isNotEmpty) {
          yield cached;
          continue;
        }
        if (remoteLibraries == null) {
          final saved = (await ref.read(savedSessionsProvider.future))
              .where((s) => s.accountId == account)
              .firstOrNull;
          if (!ref.mounted) return;
          if (saved == null) {
            yield const [];
            return;
          }
          final client = ref.read(komgaClientFactoryProvider)(
            saved.endpoint,
            saved.credentials,
          );
          ref.onDispose(client.close);
          try {
            remoteLibraries = (await client.catalogueLibraries(
              (json) => parseCatalogueItem(json, CatalogueKind.library),
            )).where((item) => item.available).toList(growable: false);
          } finally {
            client.close();
          }
          if (!ref.mounted) return;
        }
        yield remoteLibraries;
      }
    }, retry: (_, _) => null);
