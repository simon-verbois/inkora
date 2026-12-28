import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../core/errors/failure_kind.dart';
import '../domain/reader_manifest.dart';

const maximumEncodedPageBytes = 32 * 1024 * 1024;
const maximumDocumentBytes = 512 * 1024 * 1024;

/// Smaller payloads are hashed inline; larger ones on a worker isolate.
const rasterInlineHashBytes = 256 * 1024;

Future<String> rasterChecksum(Uint8List bytes) async {
  if (bytes.length < rasterInlineHashBytes) {
    return sha256.convert(bytes).toString();
  }
  return Isolate.run(() => sha256.convert(bytes).toString());
}

void validateRaster(Uint8List bytes, String mediaType) {
  if (bytes.isEmpty || bytes.length > maximumEncodedPageBytes) {
    throw const ReaderFailure(
      FailureKind.corruptContent,
      'Image exceeds the encoded page budget.',
    );
  }
  bool starts(List<int> prefix) =>
      bytes.length >= prefix.length &&
      List.generate(
        prefix.length,
        (i) => bytes[i] == prefix[i],
      ).every((v) => v);
  final valid = switch (mediaType) {
    'image/png' => starts([137, 80, 78, 71, 13, 10, 26, 10]),
    'image/jpeg' => starts([255, 216, 255]),
    'image/gif' => starts([71, 73, 70, 56]),
    'image/webp' =>
      starts([82, 73, 70, 70]) &&
          bytes.length >= 12 &&
          ascii.decode(bytes.sublist(8, 12), allowInvalid: true) == 'WEBP',
    // ISO container: a box size, then `ftyp` and the brand. Decoded by the
    // platform (Android 12 and later).
    'image/avif' =>
      bytes.length >= 12 &&
          const {
            'ftypavif',
            'ftypavis',
          }.contains(ascii.decode(bytes.sublist(4, 12), allowInvalid: true)),
    _ => false,
  };
  if (!valid) {
    throw const ReaderFailure(
      FailureKind.corruptContent,
      'Invalid or unsupported page image.',
    );
  }
}

final class DownloadAsset {
  const DownloadAsset(
    this.file,
    this.checksum,
    this.mediaType,
    this.byteLength,
  );
  final File file;
  final String checksum;
  final String mediaType;
  final int byteLength;
}

/// Hash file streams off the UI isolate; inspections retain at most one chunk.
Future<DownloadAsset> inspectDownloadAsset(
  File file,
  String mediaType, {
  int maximumBytes = maximumEncodedPageBytes,
}) async {
  final path = file.path;
  final document =
      mediaType == 'application/epub+zip' || mediaType == 'application/pdf';
  final hardLimit = document ? maximumDocumentBytes : maximumEncodedPageBytes;
  final result = await Isolate.run(() async {
    final source = File(path);
    final length = await source.length();
    if (length < 1 || length > maximumBytes || length > hardLimit) {
      throw const FileSystemException('Invalid download length');
    }
    final handle = await source.open();
    try {
      final header = await handle.read(12);
      if (document) {
        final prefix = mediaType == 'application/pdf'
            ? [37, 80, 68, 70, 45]
            : [80, 75, 3, 4];
        if (header.length < prefix.length ||
            !List.generate(
              prefix.length,
              (i) => header[i] == prefix[i],
            ).every((v) => v)) {
          throw const FormatException('Invalid document signature');
        }
      } else {
        validateRaster(header, mediaType);
      }
    } finally {
      await handle.close();
    }
    var count = 0;
    final digest = await sha256
        .bind(
          source.openRead().map((chunk) {
            count += chunk.length;
            if (count > maximumBytes || count > hardLimit) {
              throw const FileSystemException(
                'Download exceeds byte reservation',
              );
            }
            return chunk;
          }),
        )
        .first;
    if (count != length) {
      throw const FileSystemException('Download changed during verification');
    }
    return (count, digest.toString());
  });
  return DownloadAsset(file, result.$2, mediaType, result.$1);
}
