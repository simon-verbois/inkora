import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/raster_validation.dart';

void main() {
  Uint8List container(String brand) =>
      Uint8List.fromList([0, 0, 0, 32, ...'ftyp$brand'.codeUnits]);

  test('AVIF pages are recognised by their brand, not by the box size', () {
    validateRaster(container('avif'), 'image/avif');
    validateRaster(container('avis'), 'image/avif');
    expect(
      () => validateRaster(container('heic'), 'image/avif'),
      throwsA(isA<Object>()),
    );
    expect(
      () => validateRaster(container('avif'), 'image/webp'),
      throwsA(isA<Object>()),
    );
  });
}
