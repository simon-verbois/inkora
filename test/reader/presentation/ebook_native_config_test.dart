import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reading_settings.dart';
import 'package:inkora/reader/presentation/ebook_native_config.dart';
import 'package:inkora/reader/presentation/reading_colors.dart';

void main() {
  ReadingSettings settings({
    double margins = .5,
    String columns = 'auto',
    bool scroll = false,
    EbookPageInsets? pageInsets,
  }) => ReadingSettings(
    mode: ReadingMode.ebook,
    background: ReadingBackground.sepia,
    ebook: EbookSettings(
      margins: margins,
      columns: columns,
      scroll: scroll,
      pageInsets: pageInsets,
    ),
  );

  test('text size reaches the native preferences as a ratio', () {
    expect(epubPreferencesFor(settings()).fontSize, 1.0);
    for (final scale in [.8, 1.3, 2.0]) {
      final prefs = epubPreferencesFor(
        ReadingSettings(
          mode: ReadingMode.ebook,
          ebook: EbookSettings(textScale: scale),
        ),
      );
      expect(prefs.fontSize, scale);
    }
    // Equal settings give equal preferences, so a refresh skips the reflow.
    expect(
      epubPreferencesFor(settings()).toString(),
      epubPreferencesFor(settings()).toString(),
    );
  });

  test('spreads reserve a native gutter before pagination', () {
    expect(epubPreferencesFor(settings()).pageMargins, .8);
    expect(epubPreferencesFor(settings(margins: 1.2)).pageMargins, 1.2);
    expect(epubPreferencesFor(settings(columns: 'one')).pageMargins, .5);
    expect(epubPreferencesFor(settings(scroll: true)).pageMargins, .5);
    expect(
      epubPreferencesFor(
        settings(
          columns: 'one',
          pageInsets: const EbookPageInsets(
            left: 8,
            top: 8,
            right: 8,
            bottom: 8,
          ),
        ),
      ).pageMargins,
      0,
    );
  });

  test('equal settings give equal preferences and paper colors', () {
    final a = epubPreferencesFor(settings());
    expect(a, epubPreferencesFor(settings()));
    expect(a.backgroundColor, ReadingBackground.sepia.paperColor);
    expect(a.textColor, ReadingBackground.sepia.inkColor);
  });
}
