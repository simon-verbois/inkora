import 'package:material_ui/material_ui.dart';

import '../../app/widgets/image_enhancement.dart';
import '../domain/image_quality.dart';

FilterQuality samplingQuality(ImageSampling sampling) => switch (sampling) {
  ImageSampling.nearest => FilterQuality.none,
  ImageSampling.smooth => FilterQuality.low,
  ImageSampling.high => FilterQuality.high,
};

const _filterMatrices = {
  VisualFilter.original: <double>[
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ],
  VisualFilter.grayscale: <double>[
    .2126,
    .7152,
    .0722,
    0,
    0,
    .2126,
    .7152,
    .0722,
    0,
    0,
    .2126,
    .7152,
    .0722,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ],
  VisualFilter.sepia: <double>[
    .393,
    .769,
    .189,
    0,
    0,
    .349,
    .686,
    .168,
    0,
    0,
    .272,
    .534,
    .131,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ],
  VisualFilter.inverted: <double>[
    -1,
    0,
    0,
    0,
    255,
    0,
    -1,
    0,
    0,
    255,
    0,
    0,
    -1,
    0,
    255,
    0,
    0,
    0,
    1,
    0,
  ],
};

final _visualTransforms = {
  for (final entry in _filterMatrices.entries)
    if (entry.key != VisualFilter.original)
      entry.key: ImageColorTransform(entry.value),
};

final _deepBlackTransforms = {
  for (final entry in _filterMatrices.entries)
    entry.key: ImageColorTransform(_deepenBlacks(entry.value)),
};

List<double> _deepenBlacks(List<double> matrix) {
  // Map a dark scan's black point to zero and keep 255 and alpha fixed.
  // Compose after the visual filter so this acts on the displayed colours.
  const blackPoint = 36.0;
  const gain = 255 / (255 - blackPoint);
  final result = List<double>.of(matrix);
  for (var row = 0; row < 15; row += 5) {
    for (var column = 0; column < 4; column++) {
      result[row + column] *= gain;
    }
    result[row + 4] = (matrix[row + 4] - blackPoint) * gain;
  }
  return result;
}

/// Reuse the display colour transform for the decoded image in every rendering
/// path. The sharpening shader applies its matrix itself; plain images paint
/// its filter directly, so neither path needs an offscreen layer.
ImageColorTransform? visualColorTransform(
  VisualFilter filter, {
  bool deepenBlacks = false,
}) => deepenBlacks ? _deepBlackTransforms[filter] : _visualTransforms[filter];

/// Paint-time filter equivalent of [visualColorTransform].
ColorFilter? visualColorFilter(
  VisualFilter filter, {
  bool deepenBlacks = false,
}) => visualColorTransform(filter, deepenBlacks: deepenBlacks)?.filter;

class ReaderFilteredImage extends StatelessWidget {
  const ReaderFilteredImage({
    required this.raw,
    required this.filter,
    super.key,
  });
  final RawImage raw;
  final ColorFilter filter;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: raw.width,
    height: raw.height,
    child: CustomPaint(painter: _ImagePainter(raw, filter)),
  );
}

class _ImagePainter extends CustomPainter {
  _ImagePainter(this.raw, this.filter);
  final RawImage raw;
  final ColorFilter filter;
  @override
  void paint(Canvas canvas, Size size) {
    final image = raw.image;
    if (image == null) return;
    paintImage(
      canvas: canvas,
      rect: Offset.zero & size,
      image: image,
      scale: raw.scale,
      fit: raw.fit,
      filterQuality: raw.filterQuality,
      colorFilter: filter,
      invertColors: raw.invertColors,
    );
  }

  @override
  bool shouldRepaint(_ImagePainter oldDelegate) =>
      oldDelegate.raw.image != raw.image ||
      oldDelegate.filter != filter ||
      oldDelegate.raw.fit != raw.fit ||
      oldDelegate.raw.scale != raw.scale ||
      oldDelegate.raw.filterQuality != raw.filterQuality ||
      oldDelegate.raw.invertColors != raw.invertColors;
}
