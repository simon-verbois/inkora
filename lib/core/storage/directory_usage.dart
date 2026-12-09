import 'dart:io';
import 'dart:isolate';

/// Size and removal of an evictable cache directory. Both walk the directory
/// on a worker isolate with asynchronous I/O, so a cache of thousands of small
/// files never costs the UI isolate more than the final result. A missing or
/// unreadable directory counts as empty.
Future<int> directoryBytes(String path) => Isolate.run(() async {
  var total = 0;
  try {
    await for (final entity in Directory(
      path,
    ).list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      try {
        total += await entity.length();
      } on FileSystemException {
        // Removed while counting.
      }
    }
  } on FileSystemException {
    // No directory yet.
  }
  return total;
});

/// Deletes every file below [path] (the directory itself is kept) and returns
/// the bytes freed. A file that cannot be deleted stays and is not counted.
Future<int> clearDirectory(String path) => Isolate.run(() async {
  var freed = 0;
  try {
    await for (final entity in Directory(path).list(followLinks: false)) {
      try {
        if (entity is File) {
          final length = await entity.length();
          await entity.delete();
          freed += length;
        } else if (entity is Directory) {
          var size = 0;
          await for (final inner in entity.list(
            recursive: true,
            followLinks: false,
          )) {
            if (inner is File) size += await inner.length();
          }
          await entity.delete(recursive: true);
          freed += size;
        }
      } on FileSystemException {
        // Keep what cannot be removed.
      }
    }
  } on FileSystemException {
    // No directory yet.
  }
  return freed;
});
