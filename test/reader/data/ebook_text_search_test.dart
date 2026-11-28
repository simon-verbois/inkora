import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/ebook_text_search.dart';

void main() {
  test('excerpt boundaries keep emoji and combining marks intact', () async {
    for (final grapheme in ['😀', 'e\u0301', '👩🏽‍🚀']) {
      for (final prefixLength in [0, 300000]) {
        final text =
            '${'z' * prefixLength}$grapheme${'x' * 29}lantern${'y' * 59}$grapheme!';
        expect(
          await ebookSearchSnippet(text, 'lantern'),
          '$grapheme${'x' * 29}lantern${'y' * 59}$grapheme',
        );
      }
    }
  });

  test(
    'short and dense PDF pages keep original text in bounded snippets',
    () async {
      for (final count in [0, 300000]) {
        final text = '${'a' * count}The Lantern lights the path.${'z' * 150}';
        final snippet = await ebookSearchSnippet(text, 'lantern');
        expect(snippet, contains('The Lantern lights the path.'));
        expect(snippet!.length, lessThanOrEqualTo(97));
        expect(await ebookSearchSnippet(text, 'missing'), isNull);
      }
      expect(await ebookSearchSnippet('book', ''), isNull);
    },
  );
}
