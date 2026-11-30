import 'package:dio/dio.dart';

/// Komga verifies a Basic password with a deliberately slow hash on every
/// request (measured ~70 ms server time per request on 1.28.1 versus ~3 ms
/// with a session token). Password accounts therefore request a session with
/// an empty `X-Auth-Token` header and then send only the token. An expired or
/// revoked token (401) is replayed once with Basic, which also renews it; a
/// Basic 401 remains a real authentication failure. The token lives only in
/// memory for this client and is never logged or persisted.
final class KomgaSessionTokenInterceptor extends Interceptor {
  KomgaSessionTokenInterceptor(this._dio);
  final Dio _dio;
  String? _token;
  static const _header = 'X-Auth-Token';
  static const _sentToken = 'inkora.sessionToken';
  static const _replayed = 'inkora.sessionReplay';

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final token = _token;
    if (token != null && options.extra[_replayed] != true) {
      // A valid token with a wrong/stale Basic header is rejected: send one.
      options.headers.remove('Authorization');
      options.headers[_header] = token;
      options.extra[_sentToken] = token;
    } else {
      options.headers[_header] = '';
    }
    handler.next(options);
  }

  void _capture(Headers headers) {
    final token = headers.value(_header);
    if (token != null &&
        token.isNotEmpty &&
        token.length <= 256 &&
        !token.contains(RegExp(r'[\r\n]'))) {
      _token = token;
    }
  }

  @override
  void onResponse(
    Response<dynamic> response,
    ResponseInterceptorHandler handler,
  ) {
    _capture(response.headers);
    handler.next(response);
  }

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    final sent = err.requestOptions.extra[_sentToken];
    if (err.response?.statusCode != 401 || sent == null) {
      return handler.next(err);
    }
    if (_token == sent) _token = null;
    final options = err.requestOptions
      ..extra[_replayed] = true
      ..extra.remove(_sentToken)
      ..headers.remove(_header)
      ..headers['Authorization'] = _dio.options.headers['Authorization'];
    try {
      handler.resolve(await _dio.fetch<dynamic>(options));
    } on DioException catch (replay) {
      handler.next(replay);
    }
  }
}
