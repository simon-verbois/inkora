import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/connection/application/session_controller.dart';
import '../data/mobile_data_mode_store.dart';
import '../domain/mobile_data_mode.dart';

final mobileDataModeStoreProvider = Provider<Future<MobileDataModeStore>>(
  (ref) async => MobileDataModeStore(await ref.watch(databaseProvider)),
);

/// The saved reading-data choice; [MobileDataMode.limited] until one is saved.
final mobileDataModeProvider = StreamProvider<MobileDataMode>((ref) async* {
  yield* (await ref.watch(mobileDataModeStoreProvider)).watch();
}, retry: (_, _) => null);
