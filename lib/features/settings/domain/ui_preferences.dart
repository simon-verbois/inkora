import '../../../core/images/image_enhancement.dart';
import '../../../reader/domain/gesture_zones.dart';
import '../../../reader/domain/reader_device_preferences.dart';
import '../../library/domain/catalogue.dart' show CatalogueSort;
import '../../library/domain/info_card.dart';

enum AppAppearance {
  system,
  light,
  inkora,
  dark,
  amoled,
  sepia,
  ocean,
  forest,
  pearl,
  rose,
  midnight,
  plum,
  mint,
  lavender;

  bool get isLight => switch (this) {
    light || sepia || pearl || rose || mint || lavender => true,
    _ => false,
  };
  bool get isDark => this != system && !isLight;
}

final class UiPreferences {
  static const setupVersion = 6;
  static const minTextScale = .85;
  static const maxTextScale = 1.3;
  const UiPreferences({
    this.appearance = AppAppearance.system,
    this.systemLightTheme = AppAppearance.light,
    this.systemDarkTheme = AppAppearance.inkora,
    this.homePortraitColumns = 2,
    this.homeLandscapeColumns = 6,
    this.catalogueListView = false,
    this.textScale = 1,
    this.reduceMotion = false,
    this.locale,
    this.setupCompleted = false,
    this.setupStep = 0,
    this.gestures = const GestureZones(),
    this.imageEnhancement = ImageEnhancement.balanced,
    this.imageEnhancementMethod = ImageEnhancementMethod.standard,
    this.seriesInfoCard = InfoCardConfig.series,
    this.bookInfoCard = InfoCardConfig.book,
    this.defaultCatalogueSort = CatalogueSort.title,
    this.reader = const ReaderDevicePreferences(),
    this.highContrast = false,
    this.largeTouchTargets = false,
  });

  final AppAppearance appearance;
  final AppAppearance systemLightTheme, systemDarkTheme;
  AppAppearance get lightTheme =>
      systemLightTheme.isLight ? systemLightTheme : AppAppearance.light;
  AppAppearance get darkTheme =>
      systemDarkTheme.isDark ? systemDarkTheme : AppAppearance.inkora;
  final int homePortraitColumns, homeLandscapeColumns;
  final bool catalogueListView;

  int homeColumnsFor(double width, double height) =>
      width > height ? homeLandscapeColumns : homePortraitColumns;
  final double textScale;
  final bool reduceMotion, setupCompleted;
  // `showGenres` and `showPublicationDetails` are retired: genres and key
  // facts are always shown and publication details never are on the series
  // page. Saved values and backup keys are ignored.
  final String? locale;
  final int setupStep;
  final GestureZones gestures;
  final ImageEnhancement imageEnhancement;
  final ImageEnhancementMethod imageEnhancementMethod;

  /// What the information card of a series page and of a book page shows.
  final InfoCardConfig seriesInfoCard, bookInfoCard;

  /// Order a library list opens in (Home and the series browser). A sort
  /// picked in the filters sheet applies to the open list only.
  final CatalogueSort defaultCatalogueSort;

  /// Sorts a library list can open in; Book number and List order only make
  /// sense inside a series or a collection.
  static const catalogueSortChoices = [
    CatalogueSort.title,
    CatalogueSort.titleDescending,
    CatalogueSort.recentlyUpdated,
  ];

  /// Screen, orientation, brightness and tap behavior while a book is open.
  final ReaderDevicePreferences reader;

  /// Stronger text, border and divider contrast; larger minimum touch targets.
  final bool highContrast, largeTouchTargets;

  UiPreferences copyWith({
    AppAppearance? appearance,
    AppAppearance? systemLightTheme,
    AppAppearance? systemDarkTheme,
    int? homePortraitColumns,
    int? homeLandscapeColumns,
    bool? catalogueListView,
    double? textScale,
    bool? reduceMotion,
    String? locale,
    bool systemLocale = false,
    bool? setupCompleted,
    int? setupStep,
    GestureZones? gestures,
    ImageEnhancement? imageEnhancement,
    ImageEnhancementMethod? imageEnhancementMethod,
    InfoCardConfig? seriesInfoCard,
    InfoCardConfig? bookInfoCard,
    CatalogueSort? defaultCatalogueSort,
    ReaderDevicePreferences? reader,
    bool? highContrast,
    bool? largeTouchTargets,
  }) => UiPreferences(
    appearance: appearance ?? this.appearance,
    systemLightTheme: systemLightTheme ?? this.systemLightTheme,
    systemDarkTheme: systemDarkTheme ?? this.systemDarkTheme,
    homePortraitColumns: homePortraitColumns ?? this.homePortraitColumns,
    homeLandscapeColumns: homeLandscapeColumns ?? this.homeLandscapeColumns,
    catalogueListView: catalogueListView ?? this.catalogueListView,
    textScale: textScale ?? this.textScale,
    reduceMotion: reduceMotion ?? this.reduceMotion,
    locale: systemLocale ? null : locale ?? this.locale,
    setupCompleted: setupCompleted ?? this.setupCompleted,
    setupStep: setupStep ?? this.setupStep,
    gestures: gestures ?? this.gestures,
    imageEnhancement: imageEnhancement ?? this.imageEnhancement,
    imageEnhancementMethod:
        imageEnhancementMethod ?? this.imageEnhancementMethod,
    seriesInfoCard: seriesInfoCard ?? this.seriesInfoCard,
    bookInfoCard: bookInfoCard ?? this.bookInfoCard,
    defaultCatalogueSort: defaultCatalogueSort ?? this.defaultCatalogueSort,
    reader: reader ?? this.reader,
    highContrast: highContrast ?? this.highContrast,
    largeTouchTargets: largeTouchTargets ?? this.largeTouchTargets,
  );

  Map<String, Object?> toJson() => {
    'appearance': appearance.name,
    'systemLightTheme': lightTheme.name,
    'systemDarkTheme': darkTheme.name,
    'homePortraitColumns': homePortraitColumns,
    'homeLandscapeColumns': homeLandscapeColumns,
    'catalogueListView': catalogueListView,
    'textScale': textScale,
    'reduceMotion': reduceMotion,
    'locale': locale,
    'setupCompleted': setupCompleted,
    'setupStep': setupStep,
    'setupVersion': setupVersion,
    'gestures': gestures.toJson(),
    'imageEnhancement': imageEnhancement.name,
    'imageEnhancementMethod': imageEnhancementMethod.name,
    'seriesInfoCard': seriesInfoCard.toJson(),
    'bookInfoCard': bookInfoCard.toJson(),
    'defaultCatalogueSort': defaultCatalogueSort.name,
    'reader': reader.toJson(),
    'highContrast': highContrast,
    'largeTouchTargets': largeTouchTargets,
  };

  factory UiPreferences.fromJson(Map<String, dynamic> json) {
    final scale = json['textScale'];
    final legacyCompact = json['density'] == 'compact';
    int columns(String key, int min, int max, int fallback) {
      final value =
          json[key] ??
          json[key == 'homePortraitColumns'
              ? 'homePhoneColumns'
              : 'homeTabletColumns'];
      return value is int && value >= min && value <= max ? value : fallback;
    }

    final savedStep = json['setupStep'] is int
        ? (json['setupStep'] as int).clamp(0, 8)
        : 0;
    // Retired Language resumes at Appearance; other configuration stages keep
    // their meaning, including the historic introduction and Quality changes.
    final step = switch (json['setupVersion']) {
      6 => savedStep.clamp(0, 7),
      5 => const [0, 1, 1, 2, 3, 4, 5, 6, 7][savedStep],
      4 => savedStep.clamp(1, 7),
      3 => const [1, 1, 1, 2, 3, 4, 5, 6, 7][savedStep],
      2 => const [1, 1, 1, 2, 3, 5, 6, 7, 7][savedStep],
      _ => const [1, 1, 2, 2, 3, 5, 6, 6, 7][savedStep],
    };
    return UiPreferences(
      appearance:
          AppAppearance.values
              .where((value) => value.name == json['appearance'])
              .firstOrNull ??
          AppAppearance.system,
      systemLightTheme:
          AppAppearance.values
              .where(
                (value) =>
                    value.isLight && value.name == json['systemLightTheme'],
              )
              .firstOrNull ??
          AppAppearance.light,
      systemDarkTheme:
          AppAppearance.values
              .where(
                (value) =>
                    value.isDark && value.name == json['systemDarkTheme'],
              )
              .firstOrNull ??
          AppAppearance.inkora,
      homePortraitColumns: columns(
        'homePortraitColumns',
        2,
        4,
        legacyCompact ? 4 : 2,
      ),
      homeLandscapeColumns: columns(
        'homeLandscapeColumns',
        5,
        7,
        legacyCompact ? 7 : 6,
      ),
      textScale:
          scale is num &&
              scale.isFinite &&
              scale >= minTextScale &&
              scale <= maxTextScale
          ? scale.toDouble()
          : 1,
      catalogueListView: json['catalogueListView'] == true,
      reduceMotion: json['reduceMotion'] == true,
      imageEnhancement: ImageEnhancement.parse(json['imageEnhancement']),
      imageEnhancementMethod: ImageEnhancementMethod.parse(
        json['imageEnhancementMethod'],
      ),
      seriesInfoCard: InfoCardConfig.fromJson(
        json['seriesInfoCard'],
        InfoCardConfig.series,
      ),
      bookInfoCard: InfoCardConfig.fromJson(
        json['bookInfoCard'],
        InfoCardConfig.book,
      ),
      reader: ReaderDevicePreferences.fromJson(json['reader']),
      highContrast: json['highContrast'] == true,
      largeTouchTargets: json['largeTouchTargets'] == true,
      defaultCatalogueSort:
          catalogueSortChoices
              .where((sort) => sort.name == json['defaultCatalogueSort'])
              .firstOrNull ??
          CatalogueSort.title,
      locale: json['locale'] is String ? json['locale'] as String : null,
      setupCompleted: json['setupCompleted'] == true,
      setupStep: step,
      gestures: json['gestures'] is Map<String, dynamic>
          ? GestureZones.fromJson(json['gestures'] as Map<String, dynamic>)
          : const GestureZones(),
    );
  }
}
