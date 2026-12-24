/// Normalises catalogue titles and search queries identically so that matching
/// is case-, accent- and punctuation-insensitive ("piece" finds "Pièce",
/// "spiderman" finds "Spider-Man").
String foldSearchText(String value) {
  final out = StringBuffer();
  for (final rune in value.toLowerCase().runes) {
    final char = String.fromCharCode(rune);
    final folded = _folds[char];
    if (folded != null) {
      out.write(folded);
    } else if (_separators.contains(char)) {
      continue;
    } else if (rune <= 0x20) {
      out.write(' ');
    } else {
      out.write(char);
    }
  }
  return out.toString().replaceAll(RegExp(r' {2,}'), ' ').trim();
}

const _separators = "-.,:;!?/\\\"'’‘“”«»()[]{}·…–—";

final _folds = <String, String>{
  for (final entry in const {
    'a': 'àáâãäåāăąǎ',
    'c': 'çćĉċč',
    'd': 'ďđ',
    'e': 'èéêëēĕėęěə',
    'g': 'ĝğġģ',
    'h': 'ĥħ',
    'i': 'ìíîïĩīĭįıǐ',
    'j': 'ĵ',
    'k': 'ķ',
    'l': 'ĺļľŀł',
    'n': 'ñńņňŉ',
    'o': 'òóôõöøōŏőǒ',
    'r': 'ŕŗř',
    's': 'śŝşš',
    't': 'ţťŧ',
    'u': 'ùúûüũūŭůűųǔ',
    'w': 'ŵ',
    'y': 'ýÿŷ',
    'z': 'źżž',
    'ae': 'æ',
    'oe': 'œ',
    'ss': 'ß',
  }.entries)
    for (final char in entry.value.split('')) char: entry.key,
};
