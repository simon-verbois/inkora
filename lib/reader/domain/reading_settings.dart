import 'dart:math' as math;

import 'ebook_settings.dart';
import 'image_quality.dart';
import 'spread_pairing.dart';
import 'webtoon_quality.dart';

export 'ebook_settings.dart';
export 'image_quality.dart';
export 'spread_pairing.dart';
export 'webtoon_quality.dart';

enum ReadingMode {
  comics,
  manga,
  webtoon,
  ebook;

  // Compatibility for earlier callers; persisted "paged" maps to comics.
  static const paged = comics;
}

enum ReadingLayout { single, doublePage, automatic }

enum ReadingDirection { leftToRight, rightToLeft, vertical }

enum ReadingFit { page, width, comfort, content }

enum ReadingBackground {
  black,
  white,
  sepia,
  // Retained IDs accept old scoped settings/transfers; no longer offered.
  ivory,
  sage,
  mist,
  slate,
  paper,
  gray;

  ReadingBackground get current => switch (this) {
    ivory || paper => white,
    sage || mist => gray,
    _ => this,
  };
}

/// Resolution layers from broadest to narrowest. A library's reading profile
/// sits between the global defaults and the library's own overrides.
enum SettingsScope { global, profile, library, series, book }

final class ReadingOverrides {
  const ReadingOverrides({
    this.mode,
    this.direction,
    this.fit,
    this.background,
    this.spacing,
    this.spreads,
    this.layout,
    this.libraryDefaults = false,
    this.profileId,
    this.profileName,
    this.webtoonQuality,
    this.webtoonSharpness,
    this.webtoonPreload,
    this.webtoonMemoryMiB,
    this.spreadOffset,
    this.spreadPairing,
    this.spreadAnalysis,
    this.imageQuality,
    this.deepenBlacks,
    this.ebook,
  });
  final ReadingMode? mode;
  final Map<String, dynamic>? ebook;
  final ReadingDirection? direction;
  final ReadingFit? fit;
  final ReadingBackground? background;
  final double? spacing;
  final bool? spreads;
  final ReadingLayout? layout;
  final bool libraryDefaults;

  /// Library layer only: the reading profile applied under these overrides.
  final String? profileId;

  /// Profile layer only: the name the user gave a custom profile.
  final String? profileName;

  /// Webtoon image quality: preset, plus the custom slider values. These are
  /// independent of the reading profile and survive mode changes.
  final WebtoonQuality? webtoonQuality;
  final double? webtoonSharpness;
  final int? webtoonPreload;
  final int? webtoonMemoryMiB;

  /// Shift double-page pairing by one page (the first page stands alone).
  final bool? spreadOffset;
  final SpreadPairing? spreadPairing;

  /// Derived book/revision evidence; never overrides an explicit user choice.
  final SpreadPairingAnalysis? spreadAnalysis;
  final Map<RasterFormat, RasterQuality>? imageQuality;
  final bool? deepenBlacks;
  ReadingLayout? get effectiveLayout =>
      layout ??
      (spreads == null
          ? null
          : spreads!
          ? ReadingLayout.automatic
          : ReadingLayout.single);
  Map<String, Object?> toJson() => {
    'mode': mode?.name,
    if (ebook != null) 'ebook': ebook,
    'direction': direction?.name,
    'fit': fit?.name,
    'background': background?.name,
    'spacing': spacing,
    'spreads': spreads,
    'layout': layout?.name,
    'libraryDefaults': libraryDefaults,
    if (profileId != null) 'profileId': profileId,
    if (profileName != null) 'profileName': profileName,
    'webtoonQuality': webtoonQuality?.name,
    'webtoonSharpness': webtoonSharpness,
    'webtoonPreload': webtoonPreload,
    'webtoonMemoryMiB': webtoonMemoryMiB,
    'spreadOffset': spreadOffset,
    'spreadPairing': spreadPairing?.name,
    if (spreadAnalysis != null) 'spreadAnalysis': spreadAnalysis!.toJson(),
    if (deepenBlacks != null) 'deepenBlacks': deepenBlacks,
    'imageQuality': imageQuality == null
        ? null
        : {
            for (final entry in imageQuality!.entries)
              entry.key.name: entry.value.toJson(),
          },
  };
  factory ReadingOverrides.fromJson(Map<String, dynamic> json) {
    T? parse<T extends Enum>(List<T> values, String key) => json[key] == null
        ? null
        : values.firstWhere((v) => v.name == json[key]);
    final spacing = (json['spacing'] as num?)?.toDouble();
    if (spacing != null && (!spacing.isFinite || spacing < 0 || spacing > 64)) {
      throw const FormatException('Invalid page spacing');
    }
    final sharpness = (json['webtoonSharpness'] as num?)?.toDouble();
    final preload = (json['webtoonPreload'] as num?)?.toInt();
    final memory = (json['webtoonMemoryMiB'] as num?)?.toInt();
    WebtoonQualityProfile.validate(
      sharpness: sharpness,
      preload: preload,
      memoryMiB: memory,
    );
    final ebook = json['ebook'] as Map<String, dynamic>?;
    if (ebook != null) EbookSettings.fromJson(ebook);
    final profileId = json['profileId'] as String?;
    final profileName = json['profileName'] as String?;
    if (profileId != null && (profileId.isEmpty || profileId.length > 64)) {
      throw const FormatException('Invalid reading profile id');
    }
    if (profileName != null &&
        (profileName.trim().isEmpty || profileName.length > 60)) {
      throw const FormatException('Invalid reading profile name');
    }
    return ReadingOverrides(
      ebook: ebook,
      mode: json['mode'] == 'paged'
          ? ReadingMode.comics
          : parse(ReadingMode.values, 'mode'),
      direction: parse(ReadingDirection.values, 'direction'),
      fit: parse(ReadingFit.values, 'fit'),
      // Adopt the removed dynamic background without losing other preferences.
      background: json['background'] == 'page'
          ? ReadingBackground.white
          : parse(ReadingBackground.values, 'background'),
      spacing: spacing,
      spreads: json['spreads'] as bool?,
      layout: parse(ReadingLayout.values, 'layout'),
      libraryDefaults: json['libraryDefaults'] as bool? ?? false,
      profileId: profileId,
      profileName: profileName,
      webtoonQuality: parse(WebtoonQuality.values, 'webtoonQuality'),
      webtoonSharpness: sharpness,
      webtoonPreload: preload,
      webtoonMemoryMiB: memory,
      spreadOffset: json['spreadOffset'] as bool?,
      spreadPairing: parse(SpreadPairing.values, 'spreadPairing'),
      spreadAnalysis: SpreadPairingAnalysis.fromJson(json['spreadAnalysis']),
      deepenBlacks: json['deepenBlacks'] as bool?,
      imageQuality: json['imageQuality'] is Map
          ? Map.unmodifiable({
              for (final format in RasterFormat.values)
                if ((json['imageQuality'] as Map)[format.name]
                    is Map<String, dynamic>)
                  format: RasterQuality.fromJson(
                    (json['imageQuality'] as Map)[format.name]
                        as Map<String, dynamic>,
                  ),
            })
          : null,
    );
  }
}

final class ReadingSettings {
  const ReadingSettings({
    this.mode = ReadingMode.comics,
    ReadingDirection? direction,
    ReadingFit? fit,
    ReadingBackground? background,
    double? spacing,
    ReadingLayout? layout,
    bool? spreads,
    this.webtoonQuality = WebtoonQuality.sharp,
    this.customWebtoon = WebtoonQualityProfile.balanced,
    bool? spreadOffset,
    SpreadPairing? spreadPairing,
    bool? automaticSpreadOffset,
    this.imageQuality = const {},
    this.deepenBlacks = false,
    this.ebook = const EbookSettings(),
  }) : background =
           background ??
           (mode == ReadingMode.ebook
               ? ReadingBackground.sepia
               : mode == ReadingMode.manga
               ? ReadingBackground.white
               : ReadingBackground.black),
       direction =
           direction ??
           (mode == ReadingMode.manga
               ? ReadingDirection.rightToLeft
               : ReadingDirection.leftToRight),
       fit =
           fit ??
           (mode == ReadingMode.webtoon
               ? ReadingFit.comfort
               : mode == ReadingMode.manga
               ? ReadingFit.content
               : ReadingFit.page),
       spreadPairing =
           spreadPairing ??
           (spreadOffset == null
               ? SpreadPairing.automatic
               : spreadOffset
               ? SpreadPairing.shifted
               : SpreadPairing.unshifted),
       spreadOffset = spreadPairing == SpreadPairing.shifted
           ? true
           : spreadPairing == SpreadPairing.unshifted
           ? false
           : spreadPairing == SpreadPairing.automatic
           ? automaticSpreadOffset ?? mode == ReadingMode.manga
           : spreadOffset ?? automaticSpreadOffset ?? mode == ReadingMode.manga,
       spacing = spacing ?? 0,
       layout =
           layout ??
           (spreads != null
               ? (spreads ? ReadingLayout.automatic : ReadingLayout.single)
               : mode == ReadingMode.manga || mode == ReadingMode.comics
               // Two pages only where they stay legible (see useDoublePages).
               ? ReadingLayout.automatic
               : ReadingLayout.single);
  final ReadingMode mode;
  final EbookSettings ebook;
  bool get paperTexture =>
      ebook.paperTexture ??
      (background == ReadingBackground.paper ||
          background == ReadingBackground.ivory);
  final ReadingDirection direction;
  final ReadingFit fit;
  final ReadingBackground background;
  final double spacing;
  final ReadingLayout layout;
  final WebtoonQuality webtoonQuality;
  final bool spreadOffset;
  final SpreadPairing spreadPairing;
  final Map<RasterFormat, RasterQuality> imageQuality;
  final bool deepenBlacks;

  /// One quality applies to every raster format (the editor writes all).
  RasterQuality get rasterQuality =>
      imageQuality[RasterFormat.jpeg] ??
      imageQuality.values.firstOrNull ??
      const RasterQuality();

  /// Slider values used when [webtoonQuality] is custom (kept otherwise so
  /// switching back to custom restores them).
  final WebtoonQualityProfile customWebtoon;
  WebtoonQualityProfile get webtoonProfile =>
      webtoonQuality == WebtoonQuality.custom
      ? customWebtoon
      : WebtoonQualityProfile.preset(webtoonQuality);
  bool get spreads => layout != ReadingLayout.single;
  bool useDoublePages(double width, double height) => switch (layout) {
    ReadingLayout.single => false,
    ReadingLayout.doublePage => true,
    ReadingLayout.automatic => automaticSpreads(width, height),
  };

  /// Default two-page rule: a landscape window at least 600 wide, or a
  /// tablet-sized window (shortest side at least 600) in either orientation.
  /// Phone portrait windows, including split screens, show single pages.
  static bool automaticSpreads(double width, double height) =>
      (width >= 600 && width > height) || math.min(width, height) >= 600;

  @override
  bool operator ==(Object other) =>
      other is ReadingSettings &&
      mode == other.mode &&
      ebook == other.ebook &&
      direction == other.direction &&
      fit == other.fit &&
      background == other.background &&
      spacing == other.spacing &&
      layout == other.layout &&
      webtoonQuality == other.webtoonQuality &&
      customWebtoon == other.customWebtoon &&
      spreadOffset == other.spreadOffset &&
      spreadPairing == other.spreadPairing &&
      deepenBlacks == other.deepenBlacks &&
      RasterFormat.values.every(
        (format) =>
            (imageQuality[format] ?? const RasterQuality()) ==
            (other.imageQuality[format] ?? const RasterQuality()),
      );
  @override
  int get hashCode => Object.hash(
    mode,
    ebook,
    direction,
    fit,
    background,
    spacing,
    layout,
    webtoonQuality,
    customWebtoon,
    spreadOffset,
    spreadPairing,
    deepenBlacks,
    Object.hashAll(
      RasterFormat.values.map(
        (format) => imageQuality[format] ?? const RasterQuality(),
      ),
    ),
  );

  static ReadingSettings resolveScopes(
    Map<SettingsScope, ReadingOverrides> layers, {
    bool? automaticSpreadOffset,
  }) => resolve([
    for (final scope in SettingsScope.values)
      if (layers[scope] != null &&
          !(scope == SettingsScope.series &&
              layers[SettingsScope.book]?.libraryDefaults == true))
        layers[scope]!,
  ], automaticSpreadOffset: automaticSpreadOffset);

  static ReadingSettings resolve(
    Iterable<ReadingOverrides> layers, {
    bool? automaticSpreadOffset,
  }) {
    var mode = ReadingMode.comics;
    ReadingDirection? direction;
    ReadingFit? fit;
    ReadingBackground? background;
    double? spacing;
    ReadingLayout? layout;
    WebtoonQuality? quality;
    double? sharpness;
    int? preload;
    int? memory;
    bool? offset;
    SpreadPairing? pairing;
    var deepenBlacks = false;
    final ebook = <String, dynamic>{};
    final images = <RasterFormat, RasterQuality>{};
    for (final layer in layers) {
      final value = layer.spacing;
      if (value != null && (!value.isFinite || value < 0 || value > 64)) {
        throw ArgumentError('Spacing must be between 0 and 64');
      }
      // A different reading profile starts from its own defaults. Background
      // is shared; scoped customizations within the same profile still inherit.
      if (layer.mode != null && layer.mode != mode) {
        mode = layer.mode!;
        direction = null;
        fit = null;
        spacing = null;
        layout = null;
        offset = null;
        pairing = null;
      }
      direction = layer.direction ?? direction;
      fit = layer.fit ?? fit;
      background = layer.background ?? background;
      spacing = layer.spacing ?? spacing;
      layout = layer.effectiveLayout ?? layout;
      quality = layer.webtoonQuality ?? quality;
      sharpness = layer.webtoonSharpness ?? sharpness;
      preload = layer.webtoonPreload ?? preload;
      memory = layer.webtoonMemoryMiB ?? memory;
      if (layer.spreadPairing != null) {
        pairing = layer.spreadPairing;
        offset = null;
      } else if (layer.spreadOffset != null) {
        offset = layer.spreadOffset;
        pairing = null;
      }
      deepenBlacks = layer.deepenBlacks ?? deepenBlacks;
      ebook.addAll(layer.ebook ?? const {});
      final rendering = layer.imageQuality;
      if (rendering != null && rendering.isNotEmpty) {
        final value = rendering[RasterFormat.jpeg] ?? rendering.values.first;
        images.addAll({
          for (final format in RasterFormat.values) format: value,
        });
      }
    }
    return ReadingSettings(
      mode: mode,
      ebook: EbookSettings.fromJson(ebook),
      direction: direction,
      fit: fit,
      background: background,
      spacing: spacing,
      layout: layout,
      webtoonQuality: quality ?? WebtoonQuality.sharp,
      imageQuality: Map.unmodifiable(images),
      deepenBlacks: deepenBlacks,
      spreadOffset: offset,
      spreadPairing: pairing,
      automaticSpreadOffset: automaticSpreadOffset,
      customWebtoon: WebtoonQualityProfile(
        sharpness: sharpness ?? WebtoonQualityProfile.balanced.sharpness,
        preloadScreens:
            preload ?? WebtoonQualityProfile.balanced.preloadScreens,
        memoryMiB: memory ?? WebtoonQualityProfile.balanced.memoryMiB,
      ),
    );
  }
}
