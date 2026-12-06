import 'package:material_ui/material_ui.dart';

import '../domain/reading_settings.dart';

extension ReadingPaperColors on ReadingBackground {
  Color get paperColor => Color(switch (current) {
    ReadingBackground.black => 0xff000000,
    ReadingBackground.white => 0xfffaf8f4,
    ReadingBackground.sepia => 0xfff4ecd8,
    ReadingBackground.gray => 0xffd8d8d6,
    ReadingBackground.slate => 0xff242424,
    _ => throw StateError('Retired paper color'),
  });

  /// Background behind comic, manga and webtoon pages. "White" is true white
  /// there, because the artwork itself is printed on pure white and a warm
  /// surround next to it reads as a yellow cast. Ebooks keep [paperColor].
  Color get artworkColor =>
      current == ReadingBackground.white ? const Color(0xffffffff) : paperColor;

  Color get inkColor => Color(switch (current) {
    ReadingBackground.black => 0xffe8e4dc,
    ReadingBackground.slate => 0xffe2e7eb,

    _ => 0xff252320,
  });
}

/// Hue wheel for the Custom color swatches and the hue slider ramp.
const customColorHues = <Color>[
  Colors.red,
  Colors.yellow,
  Colors.green,
  Colors.cyan,
  Colors.blue,
  Colors.purple,
  Colors.red,
];

/// Select whichever opaque ink has the greater contrast against the chosen fill.
Color automaticEbookInk(Color background) {
  final luminance = background.computeLuminance();
  return (luminance + .05) / .05 >= 1.05 / (luminance + .05)
      ? Colors.black
      : Colors.white;
}

extension CustomEbookColors on ReadingSettings {
  Color get ebookPaperColor => ebook.customColors
      ? Color(0xff000000 | ebook.backgroundColor)
      : background.paperColor;
  Color get ebookInkColor => ebook.customColors
      ? ebook.textColor == null
            ? automaticEbookInk(ebookPaperColor)
            : Color(0xff000000 | ebook.textColor!)
      : background.inkColor;
}
