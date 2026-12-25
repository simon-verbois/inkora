/// Optional display processing. Source files and decode budgets never change.
enum ImageEnhancement {
  off(0),
  gentle(.2),
  balanced(.45),
  strong(.7);

  const ImageEnhancement(this.strength);
  final double strength;

  static ImageEnhancement parse(Object? value) =>
      values.where((level) => level.name == value).firstOrNull ?? balanced;
}

/// How the sharpening shader treats edges. Device setting, independent of the
/// strength level; PDF viewports and EPUB images keep the standard method.
enum ImageEnhancementMethod {
  /// Luminance unsharp mask with noise coring.
  standard,

  /// Experimental: steepens real edges toward their local extremes.
  edgeAdaptive;

  static ImageEnhancementMethod parse(Object? value) =>
      values.where((method) => method.name == value).firstOrNull ?? standard;
}
