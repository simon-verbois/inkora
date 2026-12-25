import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import '../data/reader_store.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';

/// A preference row: scope and its identifier ('' for global).
typedef ReaderSettingsTarget = (SettingsScope, String);

/// Stored layers plus the overrides the editor shows for one scope.
typedef ReaderSettingsLoad = ({
  Map<SettingsScope, ReadingOverrides> layers,
  ReadingOverrides overrides,
  ReadingOverrides? stored,
});

/// Reads every layer and chooses the overrides edited for [scope]. Documents
/// without a stored row start as ebooks, on sepia unless any layer already
/// configured ebooks.
Future<ReaderSettingsLoad> loadReaderSettings(
  ReaderStore store,
  SettingsScope scope, {
  String? libraryId,
  String? profileId,
  ReaderManifest? manifest,
}) async {
  final layers = await store.preferenceLayers(
    libraryId: libraryId ?? manifest?.libraryId,
    seriesId: manifest?.seriesId,
    bookId: manifest?.bookId,
  );
  if (scope == SettingsScope.profile) {
    // A profile is edited on top of the global defaults only.
    final profile = await store.overrides(scope, profileId!);
    return (
      layers: layers,
      overrides: profile,
      stored: profile.profileName == null ? null : profile,
    );
  }
  final ebookConfigured = layers.values.any(
    (layer) => layer.mode == ReadingMode.ebook,
  );
  final stored = layers[scope];
  final overrides =
      stored ??
      (manifest?.isDocument == true
          ? ReadingOverrides(
              mode: ReadingMode.ebook,
              background: ebookConfigured ? null : ReadingBackground.sepia,
            )
          : const ReadingOverrides());
  return (layers: layers, overrides: overrides, stored: stored);
}

/// [overrides] with [key] set to [value], clearing the fields that depend on
/// it (paired spreads, and the raster geometry of a different mode).
ReadingOverrides changeReaderOverride(
  ReadingOverrides overrides,
  String key,
  Object? value,
) {
  final values = {...overrides.toJson(), key: value};
  if (key == 'layout') values['spreads'] = null;
  if (key == 'spreadPairing') values['spreadOffset'] = null;
  if (key == 'mode' && value != overrides.mode?.name) {
    if (value == 'ebook') values['background'] = 'sepia';
    for (final field in [
      'direction',
      'fit',
      'spacing',
      'spreads',
      'layout',
      'spreadOffset',
      'spreadPairing',
    ]) {
      values[field] = null;
    }
  }
  return ReadingOverrides.fromJson(values);
}

/// Effective settings for the edited scope, recomputed only when one of its
/// inputs changes instead of on every control that reads it.
final class ReaderSettingsResolver {
  ({
    SettingsScope scope,
    Map<SettingsScope, ReadingOverrides> layers,
    ReadingOverrides overrides,
    bool document,
  })?
  _inputs;
  ReadingSettings? _value;
  int _resolutions = 0;

  @visibleForTesting
  int get resolutions => _resolutions;

  ReadingSettings resolve({
    required SettingsScope scope,
    required Map<SettingsScope, ReadingOverrides> layers,
    required ReadingOverrides overrides,
    required bool document,
  }) {
    final inputs = _inputs;
    final value = _value;
    if (value != null &&
        inputs != null &&
        inputs.scope == scope &&
        identical(inputs.layers, layers) &&
        identical(inputs.overrides, overrides) &&
        inputs.document == document) {
      return value;
    }
    _resolutions++;
    _inputs = (
      scope: scope,
      layers: layers,
      overrides: overrides,
      document: document,
    );
    return _value = ReadingSettings.resolveScopes({
      for (final layer in SettingsScope.values)
        if (layer.index < scope.index && layers[layer] != null)
          layer: layers[layer]!,
      scope: document
          ? ReadingOverrides.fromJson({...overrides.toJson(), 'mode': 'ebook'})
          : overrides,
    });
  }
}

/// Live persistence: one writer, the latest value per change, and no write
/// for a value already stored. A value queued while a write fails is still
/// written; [failed] reflects the latest attempt.
final class ReaderSettingsWriter {
  ReaderSettingsWriter(this._save, {this.onFailure, this.onSaved});

  final Future<void> Function(
    SettingsScope scope,
    String id,
    ReadingOverrides overrides,
  )
  _save;

  /// Called after each failed write.
  final void Function()? onFailure;

  /// Called after each successful write.
  final void Function()? onSaved;

  final _persisted = <ReaderSettingsTarget, String>{};
  (ReaderSettingsTarget, ReadingOverrides)? _queued;
  Future<void>? _writer;
  bool _failed = false;

  /// Whether the latest write failed.
  bool get failed => _failed;

  /// Records [overrides] as already stored for [target].
  void remember(ReaderSettingsTarget target, ReadingOverrides overrides) =>
      _persisted[target] = jsonEncode(overrides.toJson());

  /// Queues [value] for [target], replacing any value not yet written.
  void apply(ReaderSettingsTarget target, ReadingOverrides value) {
    _queued = (target, value);
    _writer ??= _drain();
  }

  Future<void> _drain() async {
    // Suspend first: a drain that skips only unchanged values would otherwise
    // finish before [apply] stores it, leaving [_writer] set forever and
    // making [flush] spin.
    await null;
    try {
      while (_queued != null) {
        final (target, value) = _queued!;
        _queued = null;
        final encoded = jsonEncode(value.toJson());
        if (_persisted[target] == encoded) continue;
        try {
          await _save(target.$1, target.$2, value);
        } catch (_) {
          // Keep draining: a newer queued value supersedes this one.
          _failed = true;
          onFailure?.call();
          continue;
        }
        _persisted[target] = encoded;
        _failed = false;
        onSaved?.call();
      }
    } finally {
      _writer = null;
    }
  }

  /// Completes once every queued value reached the store or failed.
  Future<void> flush() async {
    while (_writer != null) {
      await _writer;
    }
  }
}
