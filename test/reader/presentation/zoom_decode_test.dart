import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reader_manifest.dart';
import 'package:inkora/reader/presentation/reader_page_image.dart';

void main() {
  test('pinch scales settle into coarse decode steps', () {
    expect(zoomDecodeStep(1), 1);
    expect(zoomDecodeStep(1.4), 1);
    expect(zoomDecodeStep(1.6), 2);
    expect(zoomDecodeStep(2.4), 2);
    expect(zoomDecodeStep(3.6), 4);
    expect(zoomDecodeStep(6), 4);
  });

  test(
    'zoomed decodes add detail up to the source within their own budget',
    () {
      final page = PageDimensions(1600, 2400);
      // Phone fit: 400 logical px at 3x.
      final fit = readerDecodeSize(page, 1200);
      final zoomed = readerDecodeSize(
        page,
        1200 * 2,
        budgetBytes: zoomDecodeBudget,
        maximumWidth: 4096,
      );
      expect(zoomed.width, greaterThan(fit.width));
      expect(zoomed.width, lessThanOrEqualTo(page.width));
      expect(
        zoomed.width * zoomed.height * 4,
        lessThanOrEqualTo(zoomDecodeBudget),
      );
      final max = readerDecodeSize(
        page,
        1200 * 4,
        budgetBytes: zoomDecodeBudget,
        maximumWidth: 4096,
      );
      expect(max.width, page.width, reason: 'never upscales beyond the source');
    },
  );

  test('paged decode budget follows the slot between 8 and 16 MiB', () {
    const mib = 1024 * 1024;
    // Phone slot: below the floor, the historical 8 MiB stays.
    expect(pagedDecodeBudget(1080, 1800), 8 * mib);
    // Tablet slot: one RGBA bitmap of the slot.
    expect(pagedDecodeBudget(1600, 2300), 1600 * 2300 * 4);
    // Very dense screens stay bounded so three pages fit the image cache.
    expect(pagedDecodeBudget(3000, 4000), 16 * mib);
  });

  test('a tablet slot decodes at slot resolution instead of downscaling', () {
    final page = PageDimensions(2000, 3000);
    const slotWidth = 1600.0, slotHeight = 2400.0;
    final fixed = readerDecodeSize(page, slotWidth);
    final adaptive = readerDecodeSize(
      page,
      slotWidth,
      budgetBytes: pagedDecodeBudget(slotWidth, slotHeight),
    );
    expect(fixed.width, lessThan(slotWidth), reason: 'the 8 MiB cap bites');
    expect(adaptive.width, slotWidth.toInt());
    expect(
      adaptive.width * adaptive.height * 4,
      lessThanOrEqualTo(16 * 1024 * 1024),
    );
  });
}
