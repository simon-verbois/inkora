/// Stable persisted identities; font files and renderer declarations live in UI.
enum EbookFont {
  publisher('publisher', 'Publisher font'),
  serif('serif', 'Serif'),
  sansSerif('sans-serif', 'Sans serif'),
  baskerville('baskerville', 'Libre Baskerville'),
  atkinson('atkinson', 'Atkinson Hyperlegible'),
  crimson('crimson', 'Crimson Text'),
  gentium('gentium', 'Gentium Book Plus'),
  lato('lato', 'Lato'),
  ptSerif('pt-serif', 'PT Serif');

  const EbookFont(this.id, this.label);
  final String id, label;
}

/// Persisted ebook typography; no dependency on a rendering toolkit.
final class EbookSettings {
  const EbookSettings({
    this.font = 'publisher',
    this.textScale = 1.0,
    this.lineHeight = 1.5,
    this.margins = 1.0,
    this.pageInsets,
    this.scroll = false,
    this.columns = 'auto',
    this.publisherStyles = true,
    this.justify = false,
    this.columnSeparator = false,
    this.pageNumbers = true,
    this.tapToTurnPages = false,
    this.paperTexture,
    this.customColors = false,
    this.backgroundColor = 0xf4ecd8,
    this.textColor,
  });

  /// Null retains the textured legacy Paper background until explicitly set.
  final bool? paperTexture;

  /// Opaque RGB values; null text uses automatic contrast. Values are retained
  /// while a standard background is selected so Custom can be reopened.
  final bool customColors;
  final int backgroundColor;
  final int? textColor;
  final EbookPageInsets? pageInsets;
  final String font, columns;

  /// Reflowable text size as a fraction of the publication's own size
  /// (0.8–2.0, 1.0 = 100 %). Inherited like every other ebook setting. The
  /// legacy `fontSize` key (a retired 0.7–2.5 zoom that is no longer applied)
  /// is validated when read but never becomes the text size.
  final double textScale;
  static const minTextScale = .8, maxTextScale = 2.0;
  final double lineHeight, margins;
  EbookFont get fontChoice => EbookFont.values.firstWhere((v) => v.id == font);
  final bool scroll, publisherStyles, justify, columnSeparator, tapToTurnPages;
  final bool pageNumbers;
  Map<String, dynamic> toJson() => {
    'font': font,
    'textScale': textScale,
    'lineHeight': lineHeight,
    'margins': margins,
    if (pageInsets != null) 'pageInsets': pageInsets!.toJson(),
    'scroll': scroll,
    'columns': columns,
    'publisherStyles': publisherStyles,
    'justify': justify,
    'columnSeparator': columnSeparator,
    'pageNumbers': pageNumbers,
    'tapToTurnPages': tapToTurnPages,
    if (paperTexture != null) 'paperTexture': paperTexture,
    'customColors': customColors,
    'backgroundColor': backgroundColor,
    'textColor': textColor,
  };
  factory EbookSettings.fromJson(Map<String, dynamic> json) {
    double value(String key, double fallback, double min, double max) {
      final raw = json[key];
      if (raw == null) return fallback;
      if (raw is! num || !raw.isFinite || raw < min || raw > max) {
        throw const FormatException('Invalid ebook typography');
      }
      return raw.toDouble();
    }

    int? color(String key) {
      final raw = json[key];
      if (raw == null) return null;
      if (raw is! int || raw < 0 || raw > 0xffffff) {
        throw const FormatException('Invalid ebook color');
      }
      return raw;
    }

    final font = json['font'] as String? ?? 'publisher';
    final columns = json['columns'] as String? ?? 'auto';
    if (!EbookFont.values.any((choice) => choice.id == font) ||
        !['auto', 'one', 'two'].contains(columns)) {
      throw const FormatException('Invalid ebook layout');
    }
    // Retain validation for old settings/imports of the retired zoom key.
    value('fontSize', 1, .7, 2.5);
    return EbookSettings(
      font: font,
      textScale: value('textScale', 1, minTextScale, maxTextScale),
      columns: columns,
      lineHeight: value('lineHeight', 1.5, 1, 2.5),
      margins: value('margins', 1, .2, 2),
      pageInsets: json['pageInsets'] == null
          ? null
          : EbookPageInsets.fromJson(
              json['pageInsets'] as Map<String, dynamic>,
            ),
      scroll: json['scroll'] as bool? ?? false,
      publisherStyles: json['publisherStyles'] as bool? ?? true,
      justify: json['justify'] as bool? ?? false,
      columnSeparator: json['columnSeparator'] as bool? ?? false,
      pageNumbers: json['pageNumbers'] as bool? ?? true,
      tapToTurnPages: json['tapToTurnPages'] as bool? ?? false,
      paperTexture: json['paperTexture'] as bool?,
      customColors: json['customColors'] as bool? ?? false,
      backgroundColor: color('backgroundColor') ?? 0xf4ecd8,
      textColor: color('textColor'),
    );
  }
  @override
  bool operator ==(Object other) =>
      other is EbookSettings &&
      customColors == other.customColors &&
      backgroundColor == other.backgroundColor &&
      textColor == other.textColor &&
      paperTexture == other.paperTexture &&
      font == other.font &&
      columns == other.columns &&
      textScale == other.textScale &&
      lineHeight == other.lineHeight &&
      margins == other.margins &&
      pageInsets == other.pageInsets &&
      scroll == other.scroll &&
      publisherStyles == other.publisherStyles &&
      justify == other.justify &&
      columnSeparator == other.columnSeparator &&
      pageNumbers == other.pageNumbers &&
      tapToTurnPages == other.tapToTurnPages;
  @override
  int get hashCode => Object.hash(
    customColors,
    backgroundColor,
    textColor,
    paperTexture,
    font,
    columns,
    textScale,
    lineHeight,
    margins,
    pageInsets,
    scroll,
    publisherStyles,
    justify,
    columnSeparator,
    pageNumbers,
    tapToTurnPages,
  );
}

/// Extra publication space in logical pixels, inside the device safe area.
/// Absent values retain the legacy horizontal Readium margin and vertical scale.
final class EbookPageInsets {
  const EbookPageInsets({
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });
  final double left, top, right, bottom;
  static const maximum = 160.0;

  factory EbookPageInsets.preset({
    required bool tablet,
    required double scale,
  }) => EbookPageInsets(
    left: (tablet ? 32 : 16) * scale,
    right: (tablet ? 32 : 16) * scale,
    top: (tablet ? 32 : 24) * scale,
    bottom: (tablet ? 32 : 24) * scale,
  );

  Map<String, double> toJson() => {
    'left': left,
    'top': top,
    'right': right,
    'bottom': bottom,
  };
  factory EbookPageInsets.fromJson(Map<String, dynamic> json) {
    double edge(String key) {
      final value = json[key];
      if (value is! num || !value.isFinite || value < 0 || value > maximum) {
        throw const FormatException('Invalid ebook page inset');
      }
      return value.toDouble();
    }

    return EbookPageInsets(
      left: edge('left'),
      top: edge('top'),
      right: edge('right'),
      bottom: edge('bottom'),
    );
  }
  @override
  bool operator ==(Object other) =>
      other is EbookPageInsets &&
      left == other.left &&
      top == other.top &&
      right == other.right &&
      bottom == other.bottom;
  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}
