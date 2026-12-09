import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../data/website_icon_repository.dart';

final websiteIconCacheDirectoryProvider = Provider<Future<Directory>>((
  ref,
) async {
  final cache = await getApplicationCacheDirectory();
  return Directory('${cache.path}/website-icons');
});

final websiteIconRepositoryProvider = FutureProvider<WebsiteIconRepository>(
  (ref) async =>
      WebsiteIconRepository(await ref.watch(websiteIconCacheDirectoryProvider)),
  retry: (_, _) => null,
);

/// The icon of the site at [host], or null while it is unknown, missing or the
/// cache is unavailable. Kept alive so a page revisited shows it at once.
final websiteIconProvider = FutureProvider.family<Uint8List?, String>((
  ref,
  host,
) async {
  try {
    final repository = await ref.watch(websiteIconRepositoryProvider.future);
    return await repository.load(host);
  } on Object {
    return null;
  }
}, retry: (_, _) => null);
