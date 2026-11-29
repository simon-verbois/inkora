import 'dart:convert';

enum LogLevel {
  debug('D'),
  info('I'),
  warning('W'),
  error('E');

  const LogLevel(this.code);
  final String code;

  static LogLevel fromCode(Object? code) => values.firstWhere(
    (level) => level.code == code,
    orElse: () => LogLevel.info,
  );
}

/// One recorded event. Field values are already redacted and bounded.
final class DiagnosticEntry {
  const DiagnosticEntry(
    this.time,
    this.level,
    this.category,
    this.event,
    this.fields,
  );

  /// Milliseconds since the epoch, UTC.
  final int time;
  final LogLevel level;
  final String category, event;
  final Map<String, Object> fields;

  String get line => jsonEncode({
    't': time,
    'l': level.code,
    'c': category,
    'e': event,
    if (fields.isNotEmpty) 'f': fields,
  });

  /// Returns null for a damaged line: a crash can truncate the last write.
  static DiagnosticEntry? parse(String line) {
    try {
      final json = jsonDecode(line);
      if (json is! Map) return null;
      final time = json['t'];
      final category = json['c'];
      final event = json['e'];
      if (time is! int || category is! String || event is! String) return null;
      final raw = json['f'];
      final fields = <String, Object>{};
      if (raw is Map) {
        for (final MapEntry(:key, :value) in raw.entries) {
          if (key is String &&
              (value is num || value is bool || value is String)) {
            fields[key] = value as Object;
          }
        }
      }
      return DiagnosticEntry(
        time,
        LogLevel.fromCode(json['l']),
        category,
        event,
        fields,
      );
    } on FormatException {
      return null;
    }
  }
}
