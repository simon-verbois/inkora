import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../diagnostics/diagnostic_log.dart';
import '../../diagnostics/diagnostic_redactor.dart';
import '../../diagnostics/diagnostic_route.dart';
import '../../errors/failure_kind.dart';
import '../credentials.dart';
import '../http_client.dart';
import '../server_endpoint.dart';
import 'api_failure.dart';
import 'komga_models.dart';
import 'komga_session_token.dart';
import 'komga_streams.dart';

final class KomgaClient {
  KomgaClient(this.endpoint, Credentials credentials, {Dio? dio})
    : _dio = dio ?? createHttpClient(endpoint) {
    _learnSecrets(endpoint, credentials);
    _dio.options.headers.addAll(credentials.headers);
    _dio.options.followRedirects = false;
    _dio.options.maxRedirects = 0;
    if (credentials.method == AuthenticationMethod.basic) {
      _dio.interceptors.add(KomgaSessionTokenInterceptor(_dio));
    }
  }

  /// Everything this client can send that must never appear in a log.
  static void _learnSecrets(ServerEndpoint endpoint, Credentials credentials) {
    final redactor = DiagnosticRedactor.shared..learnServer(endpoint.uri);
    redactor.learn(credentials.username, 'user');
    redactor.learn(credentials.secret, 'redacted');
    for (final value in credentials.headers.values) {
      redactor.learn(value, 'redacted');
      final basic = RegExp(r'^Basic (.+)$').firstMatch(value);
      if (basic != null) redactor.learn(basic[1], 'credentials');
    }
  }

  final ServerEndpoint endpoint;
  final Dio _dio;
  final _requests = <CancelToken>{};
  bool _closed = false;
  void Function()? onUnauthorized;

  Future<T> _request<T>(
    String path,
    FutureOr<T> Function(Object?) parse, {
    String method = 'GET',
    Object? data,
    Map<String, dynamic>? query,
    CancelToken? cancelToken,
    ResponseType? responseType,
    Map<String, dynamic>? headers,
    bool acceptNotModified = false,
    void Function(Response<Object?>)? onResponse,
  }) async {
    final token = cancelToken ?? CancelToken();
    if (_closed) {
      token.cancel();
    }
    _requests.add(token);
    final timer = Stopwatch()..start();
    try {
      final response = await _dio.request<Object?>(
        endpoint.resolveApiPath(path).toString(),
        data: data,
        queryParameters: query,
        options: Options(
          method: method,
          responseType: responseType,
          headers: headers,
          validateStatus: acceptNotModified
              ? (status) =>
                    status != null &&
                    (status >= 200 && status < 300 || status == 304)
              : null,
        ),
        cancelToken: token,
      );
      onResponse?.call(response);
      final parsed = await parse(response.data);
      if (timer.elapsed > _slowRequest) {
        DiagnosticLog.shared.info(
          'network',
          'slow_request',
          fields: {
            ..._requestFields(method, path),
            'status': response.statusCode,
            'elapsed_ms': timer.elapsedMilliseconds,
          },
        );
      }
      return parsed;
    } on DioException catch (error) {
      final failure = ApiFailure.fromDio(error);
      _logFailure(method, path, timer, failure, error);
      if (failure.kind == FailureKind.authentication) onUnauthorized?.call();
      throw failure;
    } on FormatException catch (error) {
      final failure = ApiFailure(
        FailureKind.corruptContent,
        'Invalid server response.',
        cause: 'format: ${error.message}',
      );
      _logFailure(method, path, timer, failure, error);
      throw failure;
    } on TypeError catch (error) {
      final failure = const ApiFailure(
        FailureKind.corruptContent,
        'Invalid server response.',
        cause: 'type_error',
      );
      _logFailure(method, path, timer, failure, error);
      throw failure;
    } on ApiFailure {
      rethrow;
    } catch (error) {
      // Raw transport errors raised while streaming a body keep their type for
      // callers; the log records what actually broke the connection.
      _logFailure(method, path, timer, null, error);
      rethrow;
    } finally {
      _requests.remove(token);
    }
  }

  static const _slowRequest = Duration(seconds: 10);

  static Map<String, Object?> _requestFields(String method, String path) {
    final route = describeRoute(path);
    return {
      'method': method,
      'route': route.route,
      'book': route.book,
      'page': route.page,
    };
  }

  static void _logFailure(
    String method,
    String path,
    Stopwatch timer,
    ApiFailure? failure,
    Object error,
  ) {
    if (failure?.kind == FailureKind.cancelled) return;
    String? contentType, serverMessage;
    if (error is DioException) {
      contentType = error.response?.headers.value('content-type');
      final data = error.response?.data;
      if (data is Map) {
        final message = data['message'] ?? data['error'];
        if (message is String) serverMessage = message;
      }
    }
    DiagnosticLog.shared.warning(
      'network',
      'request_failed',
      fields: {
        ..._requestFields(method, path),
        'elapsed_ms': timer.elapsedMilliseconds,
        if (failure != null) ...failure.diagnosticFields,
        'content_type': contentType,
        'server_message': serverMessage,
        if (failure == null) 'unexpected': true,
      },
      error: failure == null ? error : null,
    );
  }

  Future<KomgaUser> currentUser() => _request('api/v2/users/me', parseUser);

  Future<KomgaCapabilities> negotiateCapabilities(KomgaUser user) async {
    try {
      return await _request(
        'v3/api-docs',
        (json) => KomgaCapabilities.fromOpenApi(json, user),
      );
    } on ApiFailure catch (error) {
      if (error.kind == FailureKind.authentication ||
          error.kind == FailureKind.cancelled) {
        rethrow;
      }
      return const KomgaCapabilities();
    }
  }

  Future<List<T>> catalogueLibraries<T>(
    T Function(Object?) parse, {
    CancelToken? cancelToken,
  }) => _request('api/v1/libraries', (json) {
    if (json is! List) throw const FormatException('Invalid libraries');
    return json.map(parse).toList(growable: false);
  }, cancelToken: cancelToken);

  Future<CataloguePage<T>> cataloguePage<T>(
    String kind,
    T Function(Object?) parse, {
    int page = 0,
    int size = 200,
    CancelToken? cancelToken,
    bool inProgress = false,
    bool onDeck = false,
    bool history = false,
    bool parseInBackground = false,

    /// Overrides the default `id,asc` order (probes sort by modification).
    String? sort,
  }) async {
    final resource = switch (kind) {
      'series' => 'series',
      'book' => 'books',
      'collection' => 'collections',
      'readlist' => 'readlists',
      _ => throw ArgumentError('Unsupported catalogue kind'),
    };
    if (page < 0 || size < 1 || size > 500) {
      throw ArgumentError('Invalid pagination');
    }
    if (onDeck && (kind != 'book' || inProgress)) {
      throw ArgumentError('Invalid on-deck query');
    }
    if (history && (kind != 'book' || inProgress || onDeck)) {
      throw ArgumentError('Invalid reading-history query');
    }
    final result = await _request<CataloguePage<T>>(
      'api/v1/$resource${onDeck ? '/ondeck' : ''}',
      parseInBackground
          ? (body) => parsePageInBackground(body, parse)
          : (json) => CataloguePage<T>.fromJson(json, parse),
      // Bytes: Dio forces JSON decoding for non-String result types otherwise.
      responseType: parseInBackground ? ResponseType.bytes : null,
      query: {
        'page': page,
        'size': size,
        if (!onDeck)
          'sort':
              sort ??
              (inProgress || history
                  ? 'readProgress.lastModified,desc'
                  : 'id,asc'),
        if (inProgress) 'read_status': 'IN_PROGRESS',
        // Verified 1.28.1 (2026-10-20): repeated read_status values select
        // their union; Dio's default list format repeats the parameter.
        if (history) 'read_status': const ['IN_PROGRESS', 'READ'],
      },
      cancelToken: cancelToken,
    );
    if (result.number != page) {
      throw const ApiFailure(
        FailureKind.corruptContent,
        'Unexpected catalogue page.',
      );
    }
    return result;
  }

  /// One Home dashboard list (the first [size] entries). [resource] is
  /// `series` or `books`; [path] selects Komga's own list (`new`, `updated`,
  /// `latest`) and [sort]/[readStatus] a filtered, sorted listing. All are
  /// verified GETs on 1.28.1 (2026-12-23).
  Future<CataloguePage<T>> homeShelfPage<T>(
    String resource,
    T Function(Object?) parse, {
    String? path,
    String? sort,
    String? readStatus,
    int size = 20,
    CancelToken? cancelToken,
  }) async {
    if (resource != 'series' && resource != 'books') {
      throw ArgumentError('Unsupported shelf resource');
    }
    return _request<CataloguePage<T>>(
      'api/v1/$resource${path == null ? '' : '/$path'}',
      (json) => CataloguePage<T>.fromJson(json, parse),
      query: {
        'page': 0,
        'size': size,
        'sort': ?sort,
        'read_status': ?readStatus,
      },
      cancelToken: cancelToken,
    );
  }

  static String _bookPath(String bookId) {
    if (bookId.isEmpty || bookId == '.' || bookId == '..') {
      throw ArgumentError('Invalid book ID');
    }
    return 'api/v1/books/${Uri.encodeComponent(bookId)}';
  }

  /// Poster contracts verified in the pinned Komga 1.28.1 OpenAPI. With
  /// [etag], a 304 answer returns no bytes and keeps the cached poster.
  Future<({Uint8List? bytes, String? etag})> thumbnailResult(
    String kind,
    String id, {
    required CancelToken cancelToken,
    int maximumBytes = 2 * 1024 * 1024,
    String? etag,
  }) {
    final resource = switch (kind) {
      'book' => 'books',
      'series' => 'series',
      _ => throw ArgumentError('Unsupported poster kind'),
    };
    if (id.isEmpty || id == '.' || id == '..' || maximumBytes < 1) {
      throw ArgumentError('Invalid poster request');
    }
    String? receivedEtag;
    var notModified = false;
    return _request(
      'api/v1/$resource/${Uri.encodeComponent(id)}/thumbnail',
      (value) async {
        if (notModified) {
          if (value is ResponseBody) await value.stream.drain<void>();
          return (bytes: null, etag: receivedEtag ?? etag);
        }
        if (value is! ResponseBody) {
          throw const FormatException('Invalid poster stream');
        }
        return (
          bytes: await readPosterBody(
            value,
            cancelToken: cancelToken,
            maximumBytes: maximumBytes,
          ),
          etag: receivedEtag,
        );
      },
      cancelToken: cancelToken,
      responseType: ResponseType.stream,
      headers: {
        'Accept': 'image/jpeg,image/png,image/webp,image/gif',
        'Cache-Control': 'no-cache',
        'If-None-Match': ?etag,
      },
      acceptNotModified: etag != null,
      onResponse: (response) {
        notModified = response.statusCode == 304;
        receivedEtag = response.headers.value('etag');
      },
    );
  }

  Future<T> bookDetails<T>(
    String id,
    T Function(Object?) parse, {
    CancelToken? cancelToken,
  }) => _request(_bookPath(id), parse, cancelToken: cancelToken);

  Future<List<KomgaPage>> pages(String id, {CancelToken? cancelToken}) =>
      _request('${_bookPath(id)}/pages', (value) {
        if (value is! List) throw const FormatException('Invalid pages');
        final pages = value.map(KomgaPage.fromJson).toList(growable: false);
        for (var i = 0; i < pages.length; i++) {
          if (pages[i].index != i) {
            throw const FormatException('Unexpected page numbering');
          }
        }
        return pages;
      }, cancelToken: cancelToken);

  /// Formats a page may arrive in; posters are always one of the first four.
  static const _pageAccept =
      'image/jpeg,image/png,image/webp,image/gif,image/avif';

  Future<KomgaImage> pageImage(
    String id,
    int index, {
    required CancelToken cancelToken,
    int maximumBytes = 32 * 1024 * 1024,
  }) {
    if (index < 0 || maximumBytes < 1) {
      throw ArgumentError('Invalid page request');
    }
    final timer = Stopwatch()..start();
    return _request(
      '${_bookPath(id)}/pages/${index + 1}',
      (value) async {
        if (value is! ResponseBody) {
          throw const FormatException('Invalid image stream');
        }
        return readPageImageBody(
          value,
          cancelToken: cancelToken,
          maximumBytes: maximumBytes,
          timer: timer,
        );
      },
      responseType: ResponseType.stream,
      headers: {'Accept': _pageAccept},
      cancelToken: cancelToken,
    );
  }

  Future<({String mediaType, int byteLength})> pageToFile(
    String id,
    int index,
    File file, {
    required CancelToken cancelToken,
    required int maximumBytes,
    bool original = false,
    void Function(int received, int total)? onProgress,
  }) => _request(
    original ? '${_bookPath(id)}/file' : '${_bookPath(id)}/pages/${index + 1}',
    (value) async {
      if (value is! ResponseBody) throw const FormatException('Invalid stream');
      return writeBodyToFile(
        value,
        file,
        cancelToken: cancelToken,
        maximumBytes: maximumBytes,
        onProgress: onProgress,
      );
    },
    responseType: ResponseType.stream,
    headers: {
      'Accept': original ? '*/*' : _pageAccept,
      // Images and archives are already compressed; asking for identity keeps
      // the advertised length verifiable through proxies that gzip everything.
      'Accept-Encoding': 'identity',
    },
    cancelToken: cancelToken,
  );

  Uri pageUri(String id, int pageIndex) => transferUri(endpoint, id, pageIndex);

  /// Absolute URL of a page (or of the original file, for a document) of
  /// [bookId] on [endpoint], for a native transfer that runs without a
  /// client; the same paths as [pageToFile].
  static Uri transferUri(
    ServerEndpoint endpoint,
    String bookId,
    int pageIndex, {
    bool original = false,
  }) {
    if (pageIndex < 0) throw ArgumentError('Invalid page index');
    return endpoint.resolveApiPath(
      original
          ? '${_bookPath(bookId)}/file'
          : '${_bookPath(bookId)}/pages/${pageIndex + 1}',
    );
  }

  Future<List<Map<String, dynamic>>> ebookPositions(
    String id, {
    CancelToken? cancelToken,
  }) => _request(
    '${_bookPath(id)}/positions',
    (value) async {
      if (value is! List<int>) {
        throw const FormatException('Invalid position response');
      }
      return parseEbookPositions(value);
    },
    responseType: ResponseType.bytes,
    headers: {'Accept': 'application/vnd.readium.position-list+json'},
    cancelToken: cancelToken,
  );

  Future<Map<String, dynamic>?> ebookProgression(
    String id, {
    CancelToken? cancelToken,
  }) => _request(
    '${_bookPath(id)}/progression',
    (value) => value == null || value == '' ? null : jsonObject(value),
    headers: {'Accept': 'application/vnd.readium.progression+json'},
    cancelToken: cancelToken,
  );

  Future<void> updateEbookProgression(
    String id,
    Map<String, dynamic> locator, {
    String? modifiedAfter,
    CancelToken? cancelToken,
  }) => _request(
    '${_bookPath(id)}/progression',
    (_) {},
    method: 'PUT',
    cancelToken: cancelToken,
    data: {
      'modified': nextProgressionTimestamp(modifiedAfter),
      'device': {'id': 'inkora', 'name': 'Inkora'},
      'locator': locator,
    },
  );

  Future<void> updateProgress(
    String id, {
    int? pageIndex,
    bool? completed,
    CancelToken? cancelToken,
  }) {
    if ((pageIndex == null && completed != true) ||
        (pageIndex != null && pageIndex < 0)) {
      throw ArgumentError('Progress requires a page index or completed=true');
    }
    return _request(
      '${_bookPath(id)}/read-progress',
      (_) {},
      method: 'PATCH',
      cancelToken: cancelToken,
      data: {
        if (pageIndex != null) 'page': pageIndex + 1,
        'completed': ?completed,
      },
    );
  }

  Future<void> resetProgress(String id, {CancelToken? cancelToken}) => _request(
    '${_bookPath(id)}/read-progress',
    (_) {},
    method: 'DELETE',
    cancelToken: cancelToken,
  );

  void close() {
    _closed = true;
    for (final token in _requests.toList()) {
      token.cancel();
    }
    _dio.close(force: true);
  }
}
