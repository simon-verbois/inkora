import 'reading_settings.dart';

/// A reading profile: a named set of reading overrides a library can use as
/// its template. Built-in profiles ship with the app and never change; custom
/// profiles belong to the account and can be renamed, edited and deleted.
final class ReadingProfile {
  const ReadingProfile({
    required this.id,
    required this.name,
    required this.overrides,
    this.builtIn = false,
  });

  /// Prefix reserved for the profiles defined in code.
  static const builtInPrefix = 'builtin-';

  /// Longest name a custom profile accepts.
  static const maxNameLength = 60;

  final String id;
  final String name;
  final ReadingOverrides overrides;
  final bool builtIn;

  /// The reading mode the profile selects, which is what built-ins differ by.
  ReadingMode get mode => ReadingSettings.resolve([overrides]).mode;

  /// Whether [id] names a profile defined in code.
  static bool isBuiltInId(String id) => id.startsWith(builtInPrefix);

  /// The built-in profile for [mode].
  static ReadingProfile forMode(ReadingMode mode) =>
      builtInProfiles.firstWhere((profile) => profile.mode == mode);

  /// Custom profile read from its stored layer.
  factory ReadingProfile.custom(String id, ReadingOverrides overrides) =>
      ReadingProfile(
        id: id,
        name: overrides.profileName ?? id,
        overrides: overrides,
      );

  // Built-in names double as the localized message keys.
  static final builtInProfiles = List<ReadingProfile>.unmodifiable([
    for (final (mode, name) in [
      (ReadingMode.manga, 'Manga'),
      (ReadingMode.comics, 'Comics'),
      (ReadingMode.webtoon, 'Webtoon'),
      (ReadingMode.ebook, 'Ebooks'),
    ])
      ReadingProfile(
        id: '$builtInPrefix${mode.name}',
        name: name,
        overrides: ReadingOverrides(mode: mode),
        builtIn: true,
      ),
  ]);

  /// Looks a built-in profile up by id; null for custom or unknown ids.
  static ReadingProfile? builtInById(String id) =>
      builtInProfiles.where((profile) => profile.id == id).firstOrNull;
}
