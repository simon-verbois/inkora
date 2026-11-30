import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/app/l10n/app_strings.dart';
import 'package:inkora/app/l10n/quantities.dart';

/// Expects [count] to select form [index] (0 one, 1 few, 2 many/other) of
/// the language's "book" unit, in the translation rather than the code path.
void expectForm(String language, int count, int index) {
  final forms = quantityUnits[language]!['book']!;
  final text = AppStrings(language).quantity(count, 'book');
  // Plural words never contain digits, so the suffix identifies the form.
  final word = text.replaceFirst(RegExp(r'^[\d\s\u00a0\u202f.,]+'), '');
  expect(word, forms[index], reason: '$language $count -> "$text"');
}

void main() {
  test('every language provides three forms for every English unit', () {
    final units = quantityUnits['en']!.keys.toSet();
    for (final MapEntry(key: language, value: forms) in quantityUnits.entries) {
      expect(languageNames, contains(language));
      expect(forms.keys.toSet(), units, reason: language);
      for (final MapEntry(key: unit, value: words) in forms.entries) {
        expect(words, hasLength(3), reason: '$language $unit');
        expect(words.every((word) => word.trim().isNotEmpty), isTrue);
      }
    }
    expect(quantityUnits.keys.toSet(), languageNames.keys.toSet());
  });

  test('English and default languages use one for 1 only', () {
    for (final language in ['en', 'de', 'es', 'it', 'nl', 'pt', 'el']) {
      expectForm(language, 1, 0);
      for (final count in [0, 2, 5, 11, 21, 101]) {
        expectForm(language, count, 2);
      }
    }
    expect(AppStrings('en').quantity(0, 'book'), '0 books');
    expect(AppStrings('en').quantity(1, 'book'), '1 book');
    expect(AppStrings('en').quantity(1, 'pageLeft'), '1 page left');
  });

  test('French uses the singular for 0 and 1', () {
    expect(AppStrings('fr').quantity(0, 'book'), '0 livre');
    expect(AppStrings('fr').quantity(1, 'book'), '1 livre');
    expect(AppStrings('fr').quantity(2, 'book'), '2 livres');
    expect(AppStrings('fr').quantity(15, 'pageLeft'), '15 pages restantes');
  });

  test('Polish few covers 2-4 endings except 12-14', () {
    const expected = {
      0: 2, 1: 0, 2: 1, 3: 1, 4: 1, 5: 2, 11: 2, 12: 2, 13: 2, 14: 2, //
      21: 2, 22: 1, 23: 1, 24: 1, 25: 2, 101: 2, 102: 1, 111: 2, 112: 2,
      122: 1, 1004: 1, 1012: 2,
    };
    for (final MapEntry(key: count, value: form) in expected.entries) {
      expectForm('pl', count, form);
    }
    expect(AppStrings('pl').quantity(22, 'book'), '22 książki');
    expect(AppStrings('pl').quantity(25, 'book'), '25 książek');
  });

  test('Czech few covers exactly 2-4', () {
    const expected = {0: 2, 1: 0, 2: 1, 3: 1, 4: 1, 5: 2, 22: 2, 104: 2};
    for (final MapEntry(key: count, value: form) in expected.entries) {
      expectForm('cs', count, form);
    }
    expect(AppStrings('cs').quantity(5, 'volume'), '5 svazků');
  });

  test('Romanian few covers 0 and 1-19 endings; others take "de"', () {
    const expected = {
      0: 1,
      1: 0,
      2: 1,
      19: 1,
      20: 2,
      21: 2,
      100: 2,
      101: 1,
      119: 1,
      120: 2,
    };
    for (final MapEntry(key: count, value: form) in expected.entries) {
      expectForm('ro', count, form);
    }
    expect(AppStrings('ro').quantity(19, 'book'), '19 cărți');
    expect(AppStrings('ro').quantity(20, 'book'), '20 de cărți');
  });

  test('unknown languages fall back to English forms and numbers', () {
    expect(AppStrings('xx').quantity(2, 'book'), '2 books');
    expect(AppStrings('xx').quantity(1000, 'page'), '1,000 pages');
  });
}
