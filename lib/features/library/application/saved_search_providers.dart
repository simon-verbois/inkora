import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../connection/application/session_controller.dart';
import '../data/saved_search_store.dart';

/// Saved catalogue searches of the signed-in account, or null without one.
final savedSearchStoreProvider = FutureProvider.autoDispose<SavedSearchStore?>((
  ref,
) async {
  final account = ref.watch(
    sessionProvider.select((state) => state.session?.accountId),
  );
  if (account == null) return null;
  final database = await ref.watch(databaseProvider);
  return SavedSearchStore(database, account);
});
