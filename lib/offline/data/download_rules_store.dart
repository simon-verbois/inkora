import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/storage/app_database.dart';

/// Device-wide defaults of the automatic download rules. A series follows them
/// until it has its own rule (see [DownloadAheadStore] and
/// [DownloadRetentionStore]); both rules are off by default, so nothing is
/// downloaded or removed without an explicit choice.
final class DownloadRules {
  const DownloadRules({
    this.keepAhead = 0,
    this.removeFinished = false,
    this.removeAfter = defaultRemovalDelay,
  });

  /// Delay before a finished volume is removed when no other is chosen.
  static const defaultRemovalDelay = Duration(hours: 24);

  /// Delays offered for removing finished volumes.
  static const removalDelays = [
    Duration(hours: 1),
    Duration(hours: 24),
    Duration(days: 7),
  ];

  /// Offered window sizes for keeping the next volumes offline (0 is off).
  static const keepAheadChoices = [0, 2, 3];

  final int keepAhead;
  final bool removeFinished;
  final Duration removeAfter;

  /// The delay applied to every removal rule: the chosen one while the
  /// default rule is on, otherwise [defaultRemovalDelay] (series that opted in
  /// on their own).
  Duration get effectiveRemoval =>
      removeFinished ? removeAfter : defaultRemovalDelay;

  DownloadRules copyWith({
    int? keepAhead,
    bool? removeFinished,
    Duration? removeAfter,
  }) => DownloadRules(
    keepAhead: keepAhead ?? this.keepAhead,
    removeFinished: removeFinished ?? this.removeFinished,
    removeAfter: removeAfter ?? this.removeAfter,
  );

  Map<String, Object?> toJson() => {
    'keepAhead': keepAhead,
    'removeFinished': removeFinished,
    'removeAfterHours': removeAfter.inHours,
  };

  /// Unknown or malformed values fall back to the defaults (rules off).
  factory DownloadRules.fromJson(Object? json) {
    if (json is! Map) return const DownloadRules();
    final ahead = json['keepAhead'];
    final hours = json['removeAfterHours'];
    final delay = removalDelays
        .where((value) => value.inHours == hours)
        .firstOrNull;
    return DownloadRules(
      keepAhead: keepAheadChoices.contains(ahead) ? ahead! as int : 0,
      removeFinished: json['removeFinished'] == true,
      removeAfter: delay ?? defaultRemovalDelay,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DownloadRules &&
      other.keepAhead == keepAhead &&
      other.removeFinished == removeFinished &&
      other.removeAfter == removeAfter;

  @override
  int get hashCode => Object.hash(keepAhead, removeFinished, removeAfter);
}

/// One small `app_preferences` row; no polling and no per-series data.
final class DownloadRulesStore {
  DownloadRulesStore(this.database);
  final AppDatabase database;
  static const key = 'download-rules';

  static DownloadRules _parse(String? payload) {
    if (payload == null) return const DownloadRules();
    try {
      return DownloadRules.fromJson(jsonDecode(payload));
    } on FormatException {
      return const DownloadRules();
    }
  }

  Future<DownloadRules> load() async => _parse(
    (await (database.select(
      database.appPreferences,
    )..where((row) => row.key.equals(key))).getSingleOrNull())?.payload,
  );

  Stream<DownloadRules> watch() =>
      (database.select(database.appPreferences)
            ..where((row) => row.key.equals(key)))
          .watchSingleOrNull()
          .map((row) => _parse(row?.payload))
          .distinct();

  /// Unchanged rules write nothing, so they never wake the watchers.
  Future<void> save(DownloadRules rules) async {
    final payload = jsonEncode(rules.toJson());
    await database.customUpdate(
      '''INSERT INTO app_preferences(key,payload) VALUES (?,?)
      ON CONFLICT(key) DO UPDATE SET payload=excluded.payload
      WHERE app_preferences.payload<>excluded.payload''',
      variables: [Variable(key), Variable(payload)],
      updates: {database.appPreferences},
    );
  }
}
