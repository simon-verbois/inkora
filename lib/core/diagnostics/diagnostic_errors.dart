import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';

/// Implemented by domain exceptions that know their own diagnostic fields.
/// Values must be free of credentials; the log redacts strings regardless.
abstract interface class DiagnosticDescribable {
  Map<String, Object?> get diagnosticFields;
}

/// Reduce an exception to a bounded set of facts. Never use `toString()` on a
/// [DioException]: it embeds the request URL and the response body.
Map<String, Object?> describeError(Object error) {
  final fields = <String, Object?>{'error_type': error.runtimeType.toString()};
  switch (error) {
    case DiagnosticDescribable():
      fields.addAll(error.diagnosticFields);
    case DioException():
      fields['dio_type'] = error.type.name;
      fields['status'] = error.response?.statusCode;
      final inner = error.error;
      if (inner != null) {
        fields['cause_type'] = inner.runtimeType.toString();
        if (inner is! DioException) fields.addAll(_ioFields(inner));
      }
    case SocketException() ||
        HttpException() ||
        TlsException() ||
        FileSystemException() ||
        TimeoutException():
      fields.addAll(_ioFields(error));
    case FormatException():
      fields['message'] = error.message;
    case Error():
      fields['message'] = error.toString();
    default:
      fields['message'] = error.toString();
  }
  return fields;
}

Map<String, Object?> _ioFields(Object error) => switch (error) {
  SocketException() => {
    'message': error.message,
    'os_code': error.osError?.errorCode,
    'os_message': error.osError?.message,
  },
  HttpException() => {'message': error.message},
  TlsException() => {
    'message': error.message,
    'os_code': error.osError?.errorCode,
    'os_message': error.osError?.message,
  },
  FileSystemException() => {
    'message': error.message,
    'os_code': error.osError?.errorCode,
    'os_message': error.osError?.message,
    'file': _tail(error.path),
  },
  TimeoutException() => {
    'message': 'timeout',
    'timeout_ms': error.duration?.inMilliseconds,
  },
  _ => {'message': error.toString()},
};

/// Last two path components: enough to tell a staging file from a library.
String? _tail(String? path) {
  if (path == null || path.isEmpty) return null;
  final parts = path.split(RegExp(r'[\\/]')).where((p) => p.isNotEmpty);
  return parts.length <= 2
      ? parts.join('/')
      : parts.skip(parts.length - 2).join('/');
}

/// The first frames of a trace, one per line.
String describeStack(StackTrace stack, {int frames = 12}) => stack
    .toString()
    .split('\n')
    .where((line) => line.trim().isNotEmpty)
    .take(frames)
    .map((line) => line.trim())
    .join('\n');
