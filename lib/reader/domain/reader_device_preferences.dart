import 'dart:ui' show Offset, Size;

import 'reading_settings.dart' show ReadingDirection;

/// Device orientation applied only while a book is open.
enum ReaderOrientation { auto, portrait, landscape }

/// What a tap on the left or right edge of a raster page does.
enum ReaderEdgeTap {
  /// Any tap toggles the reading controls (the historical behavior).
  controls,

  /// Edge taps turn the page; the centre still toggles the controls.
  turnPage,
}

/// The effect of one deliberate tap on the reading surface.
enum ReaderTapResult { toggleControls, previous, next }

/// Device-owned reader behavior. Account-owned reading choices (direction,
/// fit, typography) stay in `ReadingSettings`; these follow the hardware and
/// the person holding it, so they live with the other device preferences.
final class ReaderDevicePreferences {
  const ReaderDevicePreferences({
    this.keepScreenOn = true,
    this.orientation = ReaderOrientation.auto,
    this.brightness,
    this.edgeTap = ReaderEdgeTap.controls,
    this.reverseEdgeTaps = false,
    this.doubleTapZoom = false,
  });

  /// Smallest accepted custom brightness; a black screen is never offered.
  static const minBrightness = .05;

  /// Prevent the screen from timing out while a book is open.
  final bool keepScreenOn;
  final ReaderOrientation orientation;

  /// Window brightness (0.05–1) used while reading; null follows the system.
  final double? brightness;
  final ReaderEdgeTap edgeTap;

  /// Swap which edge goes forward and which goes back.
  final bool reverseEdgeTaps;

  /// Double-tap a raster page to zoom in, and again to fit it back.
  final bool doubleTapZoom;

  /// True when the reader must change the window outside the Flutter surface.
  bool get customizesDisplay => brightness != null;

  ReaderDevicePreferences copyWith({
    bool? keepScreenOn,
    ReaderOrientation? orientation,
    double? brightness,
    bool systemBrightness = false,
    ReaderEdgeTap? edgeTap,
    bool? reverseEdgeTaps,
    bool? doubleTapZoom,
  }) => ReaderDevicePreferences(
    keepScreenOn: keepScreenOn ?? this.keepScreenOn,
    orientation: orientation ?? this.orientation,
    brightness: systemBrightness ? null : brightness ?? this.brightness,
    edgeTap: edgeTap ?? this.edgeTap,
    reverseEdgeTaps: reverseEdgeTaps ?? this.reverseEdgeTaps,
    doubleTapZoom: doubleTapZoom ?? this.doubleTapZoom,
  );

  Map<String, Object?> toJson() => {
    'keepScreenOn': keepScreenOn,
    'orientation': orientation.name,
    'brightness': brightness,
    'edgeTap': edgeTap.name,
    'reverseEdgeTaps': reverseEdgeTaps,
    'doubleTapZoom': doubleTapZoom,
  };

  /// Malformed or missing fields fall back to the defaults one by one.
  factory ReaderDevicePreferences.fromJson(Object? json) {
    if (json is! Map) return const ReaderDevicePreferences();
    T choice<T extends Enum>(List<T> values, String key, T fallback) =>
        values.where((v) => v.name == json[key]).firstOrNull ?? fallback;
    final brightness = json['brightness'];
    return ReaderDevicePreferences(
      keepScreenOn: json['keepScreenOn'] != false,
      orientation: choice(
        ReaderOrientation.values,
        'orientation',
        ReaderOrientation.auto,
      ),
      brightness:
          brightness is num &&
              brightness.isFinite &&
              brightness >= minBrightness &&
              brightness <= 1
          ? brightness.toDouble()
          : null,
      edgeTap: choice(ReaderEdgeTap.values, 'edgeTap', ReaderEdgeTap.controls),
      reverseEdgeTaps: json['reverseEdgeTaps'] == true,
      doubleTapZoom: json['doubleTapZoom'] == true,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ReaderDevicePreferences &&
      keepScreenOn == other.keepScreenOn &&
      orientation == other.orientation &&
      brightness == other.brightness &&
      edgeTap == other.edgeTap &&
      reverseEdgeTaps == other.reverseEdgeTaps &&
      doubleTapZoom == other.doubleTapZoom;
  @override
  int get hashCode => Object.hash(
    keepScreenOn,
    orientation,
    brightness,
    edgeTap,
    reverseEdgeTaps,
    doubleTapZoom,
  );
}

/// Maps a tap at [position] inside [size] to its effect. Pure and constant
/// time: it runs once per tap, never per frame.
///
/// Horizontal readers use the outer 30 % on each side; vertical ones (webtoon
/// and top-to-bottom paging) use the top and bottom 25 %. Right-to-left
/// content advances on the left edge. [reverse] swaps the two edges.
ReaderTapResult readerTapResult({
  required Offset position,
  required Size size,
  required ReaderEdgeTap edgeTap,
  required ReadingDirection direction,
  bool reverse = false,
  bool zoomed = false,
}) {
  if (edgeTap == ReaderEdgeTap.controls ||
      zoomed ||
      size.isEmpty ||
      !position.dx.isFinite ||
      !position.dy.isFinite) {
    return ReaderTapResult.toggleControls;
  }
  if (direction == ReadingDirection.vertical) {
    return _pick(
      position.dy / size.height,
      .25,
      ReaderTapResult.previous,
      ReaderTapResult.next,
      reverse,
    );
  }
  final rtl = direction == ReadingDirection.rightToLeft;
  return _pick(
    position.dx / size.width,
    .30,
    rtl ? ReaderTapResult.next : ReaderTapResult.previous,
    rtl ? ReaderTapResult.previous : ReaderTapResult.next,
    reverse,
  );
}

ReaderTapResult _pick(
  double fraction,
  double band,
  ReaderTapResult start,
  ReaderTapResult end,
  bool reverse,
) {
  if (fraction < band) return reverse ? end : start;
  if (fraction > 1 - band) return reverse ? start : end;
  return ReaderTapResult.toggleControls;
}
