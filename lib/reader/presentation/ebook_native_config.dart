import 'dart:math' as math;

import 'package:flutter_readium/flutter_readium.dart'
    show EPUBPreferences, EpubColumnCount;
import 'package:material_ui/material_ui.dart' show TextAlign;

import '../domain/reading_settings.dart';
import 'ebook_fonts.dart';
import 'reading_colors.dart';

/// Native EPUB preferences for [settings]; pure, so equal settings produce
/// equal preferences and skip a native reflow.
EPUBPreferences epubPreferencesFor(ReadingSettings settings) {
  final ebook = settings.ebook;
  return EPUBPreferences(
    fontFamily: ebook.fontChoice.nativeFamily,
    fontSize: ebook.textScale,
    lineHeight: ebook.lineHeight,
    // Reserve the spread gutter before native pagination, including
    // preloaded chapters. Late DOM padding used to visibly reflow text.
    pageMargins: !ebook.scroll && ebook.columns != 'one'
        ? math.max(.8, ebook.pageInsets == null ? ebook.margins : 0)
        : ebook.pageInsets == null
        ? ebook.margins
        : 0,
    scroll: ebook.scroll,
    columnCount: EpubColumnCount.values.byName(ebook.columns),
    publisherStyles: ebook.publisherStyles,
    textAlign: ebook.justify ? TextAlign.justify : TextAlign.start,
    backgroundColor: settings.ebookPaperColor,
    textColor: settings.ebookInkColor,
  );
}
