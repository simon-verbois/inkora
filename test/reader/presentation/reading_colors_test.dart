import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/reading_colors.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('comic and webtoon pages sit on true white, ebooks keep warm paper', () {
    expect(ReadingBackground.white.artworkColor, const Color(0xffffffff));
    expect(ReadingBackground.white.paperColor, const Color(0xfffaf8f4));
    // Retired aliases of white follow it.
    expect(ReadingBackground.ivory.artworkColor, const Color(0xffffffff));
    expect(ReadingBackground.paper.artworkColor, const Color(0xffffffff));
  });

  test('other backgrounds are identical for pages and ebooks', () {
    for (final background in [
      ReadingBackground.black,
      ReadingBackground.sepia,
      ReadingBackground.gray,
      ReadingBackground.slate,
    ]) {
      expect(
        background.artworkColor,
        background.paperColor,
        reason: '$background',
      );
    }
  });
}
