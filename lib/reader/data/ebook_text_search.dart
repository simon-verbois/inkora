import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show CharacterRange;

/// Keep extraction/matching bounded to one page and move dense pages off the UI
/// isolate. Native PDFium owns extraction; only a short snippet reaches the UI.
Future<String?> ebookSearchSnippet(String text, String query) async {
  if (query.isEmpty) return null;
  if (text.length > 128 * 1024) {
    return Isolate.run(() => ebookSnippet(text, query));
  }
  return ebookSnippet(text, query);
}

/// Case-insensitive match mapped back to [text]'s own offsets. [lower] is
/// replaceable so tests can exercise case mappings that change length
/// (e.g. 'İ' on JavaScript), which the Dart VM does not produce.
@visibleForTesting
String? ebookSnippet(
  String text,
  String query, [
  String Function(String) lower = _lower,
]) {
  final folded = lower(text);
  final int start, end;
  if (folded.length == text.length) {
    // Common case: lowercasing kept every offset.
    final needle = lower(query);
    final match = folded.indexOf(needle);
    if (match < 0) return null;
    start = match;
    end = match + needle.length;
  } else {
    final mapped = _FoldedText(text, lower);
    final needle = _FoldedText(query, lower).text;
    final match = mapped.text.indexOf(needle);
    if (match < 0) return null;
    start = mapped.sourceStart[match];
    end = mapped.sourceEnd[match + needle.length - 1];
  }
  final from = (start - 30).clamp(0, text.length);
  final to = (end + 60).clamp(0, text.length);
  return CharacterRange.at(text, from, to).current;
}

String _lower(String value) => value.toLowerCase();

/// Lowercased text with, per folded code unit, the source code-unit range of
/// the character it came from.
final class _FoldedText {
  _FoldedText(String source, String Function(String) lower) {
    final buffer = StringBuffer();
    final starts = <int>[], ends = <int>[];
    var offset = 0;
    for (final rune in source.runes) {
      final character = String.fromCharCode(rune);
      final folded = lower(character);
      buffer.write(folded);
      for (var i = 0; i < folded.length; i++) {
        starts.add(offset);
        ends.add(offset + character.length);
      }
      offset += character.length;
    }
    text = buffer.toString();
    sourceStart = Int32List.fromList(starts);
    sourceEnd = Int32List.fromList(ends);
  }
  late final String text;
  late final Int32List sourceStart, sourceEnd;
}
