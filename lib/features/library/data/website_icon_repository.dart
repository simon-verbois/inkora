import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Downloads [uri] (the first 96 KB of the page when [page] is set), or returns
/// null when the site has nothing there. Network failures are thrown.
typedef WebsiteIconFetch = Future<Uint8List?> Function(Uri uri, {bool page});

/// Icons of the websites a book links to, kept on disk so each site is asked
/// for its icon at most once per [freshFor] (once per [missingFor] when it has
/// none).
///
/// Only the linked site itself is asked: its home page is read for the best
/// icon it declares (a touch icon of 180 px when it has one, else the largest
/// `<link rel="icon">`), then `/favicon.ico`. No favicon service, no
/// credentials, no cookies. Hosts that are not public names (IP addresses,
/// `localhost`, `.local`, single labels) are never contacted. Anything that is
/// not a small image is discarded.
class WebsiteIconRepository {
  WebsiteIconRepository(
    this._directory, {
    WebsiteIconFetch? fetch,
    DateTime Function()? now,
  }) : _fetch = fetch ?? _download,
       _now = now ?? DateTime.now;

  static const freshFor = Duration(days: 30);
  static const missingFor = Duration(days: 3);
  static const maxBytes = 128 * 1024;
  static const pageBytes = 96 * 1024;

  final Directory _directory;
  final WebsiteIconFetch _fetch;
  final DateTime Function() _now;
  final _loads = <String, Future<Uint8List?>>{};

  /// The host to ask for an icon, or null when the link must not be fetched.
  static String? hostOf(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) return null;
    final host = uri.host.toLowerCase();
    final name = RegExp(
      r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$',
    );
    if (!name.hasMatch(host) ||
        host.endsWith('.local') ||
        host.endsWith('.localhost') ||
        host.endsWith('.internal') ||
        RegExp(r'^[0-9.]+$').hasMatch(host)) {
      return null;
    }
    return host;
  }

  /// Whether [bytes] start like a PNG, ICO, GIF, JPEG or WebP image.
  static bool looksLikeImage(Uint8List bytes) {
    bool starts(List<int> magic) =>
        bytes.length > magic.length &&
        [for (var i = 0; i < magic.length; i++) bytes[i] == magic[i]]
            .every((same) => same);
    return starts([0x00, 0x00, 0x01, 0x00]) ||
        starts([0x89, 0x50, 0x4E, 0x47]) ||
        starts([0x47, 0x49, 0x46, 0x38]) ||
        starts([0xFF, 0xD8, 0xFF]) ||
        (starts([0x52, 0x49, 0x46, 0x46]) &&
            bytes.length > 12 &&
            String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP');
  }

  /// The cached icon of [host], fetching it when it is missing or stale. The
  /// result is shared between callers asking at the same time.
  Future<Uint8List?> load(String host) =>
      _loads.putIfAbsent(host, () => _load(host));

  Future<Uint8List?> _load(String host) async {
    final icon = File('${_directory.path}/$host.icon');
    final none = File('${_directory.path}/$host.none');
    Uint8List? stale;
    try {
      for (final (file, limit) in [(icon, freshFor), (none, missingFor)]) {
        if (!await file.exists()) continue;
        final age = _now().difference(await file.lastModified());
        if (file == icon) {
          final bytes = await file.readAsBytes();
          if (age < limit) return bytes;
          stale = bytes;
        } else if (age < limit) {
          return null;
        }
      }
    } on FileSystemException {
      // An unreadable cache entry is treated as missing.
    }
    Uint8List? bytes;
    try {
      bytes = await _find(host);
    } on Object {
      // Offline or refused: keep what is cached.
      return stale;
    }
    try {
      await _directory.create(recursive: true);
      if (bytes != null) {
        await _write(icon, bytes);
        if (await none.exists()) await none.delete();
      } else if (stale == null) {
        await _write(none, Uint8List(0));
      }
    } on FileSystemException {
      // The icon is still shown for this session.
    }
    return bytes ?? stale;
  }

  /// The best icon of [host]: the declared ones by size, then `/favicon.ico`.
  /// Throws when a request failed and nothing was found, so that a connection
  /// problem is not remembered as "no icon".
  Future<Uint8List?> _find(String host) async {
    final home = Uri.https(host, '/');
    var failed = false;
    final candidates = <Uri>[];
    try {
      final page = await _fetch(home, page: true);
      if (page != null) {
        candidates.addAll(
          iconLinks(utf8.decode(page, allowMalformed: true), home),
        );
      }
    } on Object {
      failed = true;
    }
    candidates.add(Uri.https(host, '/favicon.ico'));
    for (final uri in candidates.take(3)) {
      try {
        final bytes = await _fetch(uri);
        if (bytes != null &&
            bytes.length <= maxBytes &&
            looksLikeImage(bytes)) {
          return bytes;
        }
      } on Object {
        failed = true;
      }
    }
    if (failed) throw const SocketException('Website icon unavailable');
    return null;
  }

  static final _tag = RegExp(r'<link\b[^>]*>', caseSensitive: false);
  static final _attribute = RegExp(
    r'''([a-zA-Z][\w-]*)\s*=\s*("[^"]*"|'[^']*')''',
  );

  /// The https icons a page declares, best first: touch icons, then icons by
  /// their largest declared size (PNG before others on a tie). SVG icons are
  /// skipped.
  static List<Uri> iconLinks(String html, Uri base) {
    final scored = <(int, Uri)>[];
    for (final tag in _tag.allMatches(html)) {
      final attributes = {
        for (final match in _attribute.allMatches(tag.group(0)!))
          match.group(1)!.toLowerCase(): match
              .group(2)!
              .substring(1, match.group(2)!.length - 1),
      };
      final rel = (attributes['rel'] ?? '').toLowerCase();
      final href = attributes['href'];
      if (href == null || !rel.contains('icon') || rel.contains('mask')) {
        continue;
      }
      final uri = base.resolve(href.trim());
      if (uri.path.toLowerCase().endsWith('.svg') ||
          hostOf(uri.toString()) == null) {
        continue;
      }
      var size = rel.contains('apple-touch-icon') ? 180 : 32;
      final sizes = attributes['sizes'];
      if (sizes != null) {
        final widths = RegExp(
          r'(\d+)x\d+',
          caseSensitive: false,
        ).allMatches(sizes).map((match) => int.parse(match.group(1)!));
        size = widths.isEmpty ? 0 : widths.reduce((a, b) => a > b ? a : b);
      }
      final png = uri.path.toLowerCase().endsWith('.png') ? 1 : 0;
      scored.add((size * 2 + png, uri));
    }
    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return [for (final entry in scored) entry.$2];
  }

  Future<void> _write(File file, Uint8List bytes) async {
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(file.path);
  }

  static Future<Uint8List?> _download(Uri uri, {bool page = false}) async {
    final client = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 6),
        maxRedirects: 3,
        responseType: ResponseType.stream,
        validateStatus: (status) => status == 200,
        headers: {'Accept': page ? 'text/html' : 'image/*'},
      ),
    );
    try {
      final response = await client.getUri<ResponseBody>(uri);
      // A redirect must stay on https.
      if (response.realUri.scheme != 'https') return null;
      final limit = page ? pageBytes : maxBytes;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.data!.stream) {
        bytes.add(chunk);
        // A page's head comes first: stop reading rather than reject it.
        if (bytes.length > limit) return page ? bytes.takeBytes() : null;
      }
      return bytes.takeBytes();
    } on DioException catch (error) {
      // No icon at that address: remember it. Network failures are thrown so
      // that being offline is not cached as "no icon".
      if (error.type == DioExceptionType.badResponse) return null;
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
