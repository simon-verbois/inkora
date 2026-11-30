import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../errors/failure_kind.dart';
import 'api_failure.dart';
import 'komga_models.dart';

/// Lower-cased media type of a streamed response, without parameters.
String responseMediaType(ResponseBody body) =>
    (body.headers['content-type']?.firstOrNull ?? '')
        .split(';')
        .first
        .trim()
        .toLowerCase();

/// The declared body length, or null when it is absent or cannot describe
/// the bytes received: Dart's HTTP client transparently inflates a compressed
/// body, so Content-Length then gives the encoded size. Only an identity body
/// can be checked against it.
int? responseLength(ResponseBody body) {
  final encoding = (body.headers['content-encoding']?.firstOrNull ?? '')
      .trim()
      .toLowerCase();
  if (encoding.isNotEmpty && encoding != 'identity') return null;
  return int.tryParse(body.headers['content-length']?.firstOrNull ?? '');
}

/// Reads a bounded poster body; the Content-Length, when verifiable, must
/// match the bytes received.
Future<Uint8List> readPosterBody(
  ResponseBody value, {
  required CancelToken cancelToken,
  required int maximumBytes,
}) async {
  final media = responseMediaType(value);
  if (!const {
    'image/jpeg',
    'image/png',
    'image/webp',
    'image/gif',
  }.contains(media)) {
    throw const FormatException('Unsupported poster media');
  }
  final length = responseLength(value);
  if (length != null && length > maximumBytes) {
    cancelToken.cancel();
    throw const FormatException('Poster exceeds byte budget');
  }
  final bytes = BytesBuilder(copy: false);
  final chunks = StreamIterator(value.stream);
  final cancelled = cancelToken.whenCancel.then<bool>((error) => throw error);
  try {
    while (await Future.any([chunks.moveNext(), cancelled])) {
      final chunk = chunks.current;
      if (cancelToken.isCancelled) {
        throw const ApiFailure(FailureKind.cancelled, 'Poster cancelled.');
      }
      if (bytes.length + chunk.length > maximumBytes) {
        cancelToken.cancel();
        throw const FormatException('Poster exceeds byte budget');
      }
      bytes.add(chunk);
    }
  } finally {
    await chunks.cancel();
  }
  if (cancelToken.isCancelled) {
    throw const ApiFailure(FailureKind.cancelled, 'Poster cancelled.');
  }
  if (bytes.length == 0 || (length != null && length != bytes.length)) {
    throw const FormatException('Incomplete poster');
  }
  return bytes.takeBytes();
}

/// Reads a bounded page image body and its first-byte/transfer timing.
Future<KomgaImage> readPageImageBody(
  ResponseBody value, {
  required CancelToken cancelToken,
  required int maximumBytes,
  required Stopwatch timer,
}) async {
  final mediaType = responseMediaType(value);
  final length = responseLength(value);
  if (length != null && length > maximumBytes) {
    cancelToken.cancel();
    throw const FormatException('Page exceeds encoded byte budget');
  }
  final builder = BytesBuilder(copy: false);
  Duration? firstByte;
  await for (final chunk in value.stream) {
    if (cancelToken.isCancelled) {
      throw const ApiFailure(FailureKind.cancelled, 'Request cancelled.');
    }
    if (builder.length + chunk.length > maximumBytes) {
      cancelToken.cancel();
      throw const FormatException('Page exceeds encoded byte budget');
    }
    firstByte ??= timer.elapsed;
    builder.add(chunk);
  }
  if (cancelToken.isCancelled) {
    throw const ApiFailure(FailureKind.cancelled, 'Request cancelled.');
  }
  return KomgaImage(
    builder.takeBytes(),
    mediaType,
    firstByte: firstByte ?? timer.elapsed,
    transfer: timer.elapsed - (firstByte ?? timer.elapsed),
  );
}

/// Streams a page or document body into [file] within its byte reservation.
Future<({String mediaType, int byteLength})> writeBodyToFile(
  ResponseBody value,
  File file, {
  required CancelToken cancelToken,
  required int maximumBytes,
  void Function(int received, int total)? onProgress,
}) async {
  // A compressed body is inflated by the HTTP client: see [responseLength].
  final length = responseLength(value);
  if (length != null && length > maximumBytes) {
    cancelToken.cancel();
    throw const FormatException('Download exceeds its byte reservation');
  }
  final sink = await file.open(mode: FileMode.write);
  var count = 0;
  try {
    await for (final chunk in value.stream) {
      if (cancelToken.isCancelled) {
        throw const ApiFailure(FailureKind.cancelled, 'Download cancelled.');
      }
      count += chunk.length;
      if (count > maximumBytes) {
        cancelToken.cancel();
        throw const FormatException('Download exceeds its byte reservation');
      }
      await sink.writeFrom(chunk);
      onProgress?.call(count, length ?? 0);
    }
    if (cancelToken.isCancelled) {
      throw const ApiFailure(FailureKind.cancelled, 'Download cancelled.');
    }
    if (count == 0 || (length != null && count != length)) {
      throw const FormatException('Incomplete download');
    }
    await sink.flush();
    return (mediaType: responseMediaType(value), byteLength: count);
  } finally {
    await sink.close();
  }
}

/// Top-level so the worker closure captures only the body and parser (never
/// the client, its Dio instance or sockets). UTF-8, JSON and DTO mapping all
/// run in the worker; the parsed page returns without a copy (Isolate.exit).
Future<CataloguePage<T>> parsePageInBackground<T>(
  Object? body,
  T Function(Object?) parse,
) {
  // A transformer that already decoded JSON leaves only the mapping.
  if (body is! List<int>) {
    return Future.value(CataloguePage<T>.fromJson(body, parse));
  }
  return Isolate.run(() {
    try {
      return CataloguePage<T>.fromJson(jsonDecode(utf8.decode(body)), parse);
    } on TypeError {
      throw const FormatException('Invalid catalogue page');
    }
  });
}

Future<List<Map<String, dynamic>>> parseEbookPositions(List<int> bytes) =>
    Isolate.run(() {
      final positions = jsonObject(jsonDecode(utf8.decode(bytes)))['positions'];
      if (positions is! List || positions.isEmpty || positions.length > 20000) {
        throw const FormatException('Invalid ebook positions');
      }
      return positions.map(jsonObject).toList(growable: false);
    });

String nextProgressionTimestamp(String? observed) {
  final now = DateTime.now().toUtc();
  final previous = observed == null
      ? null
      : DateTime.tryParse(observed)?.toUtc();
  // Komga demands a newer protocol timestamp. Server read-back, rather than
  // ordering device clocks, remains the authority for conflict decisions.
  return (previous != null && !now.isAfter(previous)
          ? previous.add(const Duration(milliseconds: 1))
          : now)
      .toIso8601String();
}
