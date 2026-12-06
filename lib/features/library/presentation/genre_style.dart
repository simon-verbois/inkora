import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';

/// Icon and hue (degrees) of a genre chip. Known genres, in the main
/// supported languages, get a fixed identity; any other genre gets a tag icon
/// and a hue derived from its name, so the same genre always looks the same.
@immutable
class GenreStyle {
  const GenreStyle(this.icon, this.hue);
  final IconData icon;
  final double hue;

  /// Foreground (icon, text, border) on the page background.
  Color foreground(Brightness brightness) => HSLColor.fromAHSL(
    1,
    hue,
    .65,
    brightness == Brightness.dark ? .8 : .24,
  ).toColor();
}

const _known = <(List<String>, GenreStyle)>[
  (
    ['action', 'akcja', 'aktion', 'azione', 'accion'],
    GenreStyle(InkIcons.lightning, 270),
  ),
  (
    [
      'comedie',
      'comedy',
      'humor',
      'humour',
      'komodie',
      'commedia',
      'comedia',
      'komedi',
    ],
    GenreStyle(InkIcons.smiley, 32),
  ),
  (
    [
      'surnaturel',
      'supernatural',
      'paranormal',
      'sobrenatural',
      'soprannaturale',
      'nadprzyrodz',
      'ubernatur',
    ],
    GenreStyle(InkIcons.ghost, 175),
  ),
  (
    ['romance', 'romantic', 'romantik', 'romantyc', 'romantisch', 'amour'],
    GenreStyle(InkIcons.heart, 335),
  ),
  (
    ['fantasy', 'fantastique', 'fantasie', 'fantastic'],
    GenreStyle(InkIcons.magicWand, 245),
  ),
  (
    ['horror', 'horreur', 'terreur', 'grusel', 'orrore'],
    GenreStyle(InkIcons.skull, 0),
  ),
  (
    [
      'mystery',
      'mystere',
      'thriller',
      'suspense',
      'policier',
      'krimi',
      'misterio',
      'mistero',
      'detective',
      'enquete',
    ],
    GenreStyle(InkIcons.magnifyingGlass, 215),
  ),
  (
    ['sci', 'science', 'ciencia', 'fantascienza'],
    GenreStyle(InkIcons.rocket, 190),
  ),
  (['drama', 'drame', 'dramat', 'dramma'], GenreStyle(InkIcons.maskSad, 48)),
  (
    ['adventure', 'aventure', 'abenteuer', 'aventura', 'avventura', 'przygod'],
    GenreStyle(InkIcons.compass, 140),
  ),
  (['sport'], GenreStyle(InkIcons.soccerBall, 90)),
  (['slice', 'tranche', 'quotidien', 'alltag'], GenreStyle(InkIcons.sun, 58)),
];

const _accents = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ä': 'a',
  'ã': 'a',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'ö': 'o',
  'õ': 'o',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ç': 'c',
  'ñ': 'n',
  'ł': 'l',
};

String _fold(String value) {
  final lower = value.toLowerCase();
  final out = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    out.write(_accents[char] ?? char);
  }
  return out.toString();
}

/// Style of [genre]; words match as the start of a token of the genre name.
GenreStyle genreStyle(String genre) {
  final tokens = _fold(genre)
      .split(RegExp(r'[^a-z0-9]+'))
      .where((token) => token.isNotEmpty)
      .toList();
  for (final (words, style) in _known) {
    for (final word in words) {
      if (tokens.any((token) => token.startsWith(word))) return style;
    }
  }
  var hash = 0;
  for (final unit in genre.toLowerCase().codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return GenreStyle(InkIcons.tag, (hash % 360).toDouble());
}
