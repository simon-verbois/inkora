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

  test('case mappings that change length keep original snippet offsets', () {
    // JavaScript lowercases 'İ' to 'i' + U+0307, shifting every later index.
    String expanding(String value) =>
        value.toLowerCase().replaceAll('i', 'i\u0307');
    final text = '${'İ' * 40}${'a' * 30}Lantern${'b' * 60}tail';
    final snippet = ebookSnippet(text, 'LANTERN', expanding);
    expect(snippet, '${'a' * 30}Lantern${'b' * 60}');
    // A match that starts inside an expanded character uses its whole source.
    expect(ebookSnippet('xİy', 'İY', expanding), 'xİy');
    expect(ebookSnippet(text, 'missing', expanding), isNull);
  });

  test('Turkish dotted capital I matches on the VM', () async {
    expect(
      await ebookSearchSnippet('${'İ' * 50}İstanbul${'z' * 70}', 'istanbul'),
      '${'İ' * 30}İstanbul${'z' * 60}',
    );
  });
}
