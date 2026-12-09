import 'catalogue.dart';

/// What one cell of the information card of a series or book page can show.
/// [none] leaves the cell empty.
enum InfoFact {
  none,
  writer,
  penciller,
  publisher,
  year,
  releaseDate,
  language,
  ageRating,
  status,
  bookCount,
  pageCount,
  isbn,
  direction,
  tags,
  websites;

  /// The facts a page of [kind] offers, [none] first.
  static List<InfoFact> forKind(CatalogueKind kind) => [
    for (final fact in values)
      if (!(kind == CatalogueKind.book && fact == bookCount) &&
          !(kind != CatalogueKind.book &&
              (fact == pageCount || fact == isbn || fact == releaseDate)))
        fact,
  ];

  static InfoFact parse(Object? name) =>
      values.where((fact) => fact.name == name).firstOrNull ?? none;
}

/// The geometry of the card: rows of one wide cell or two small cells, at most
/// two rows high. [hidden] has no cell at all: the page shows no card.
enum InfoTemplate {
  grid([2, 2]),
  pairAndWide([2, 1]),
  wideAndPair([1, 2]),
  pair([2]),
  stack([1, 1]),
  wide([1]),
  hidden([]);

  const InfoTemplate(this.rows);

  /// Cells per row (1 = a wide cell, 2 = two small cells).
  final List<int> rows;

  int get cells => rows.fold(0, (sum, row) => sum + row);

  static InfoTemplate? parse(Object? name) =>
      values.where((template) => template.name == name).firstOrNull;
}

/// What a series or book page shows above its synopsis: whether the genre
/// chips appear, and a template with the fact shown in each of its cells, in
/// reading order.
final class InfoCardConfig {
  const InfoCardConfig._(this.template, this.facts, this.genres);

  /// [facts] cut or padded with empty cells to the template's size.
  factory InfoCardConfig(
    InfoTemplate template,
    List<InfoFact> facts, {
    bool genres = true,
  }) => InfoCardConfig._(
    template,
    List.unmodifiable([
      for (var i = 0; i < template.cells; i++)
        i < facts.length ? facts[i] : InfoFact.none,
    ]),
    genres,
  );

  final InfoTemplate template;
  final List<InfoFact> facts;

  /// Whether the genre chips are shown.
  final bool genres;

  /// Series: artist and publisher, then the websites.
  static const series = InfoCardConfig._(InfoTemplate.pairAndWide, [
    InfoFact.penciller,
    InfoFact.publisher,
    InfoFact.websites,
  ], true);

  /// Books: publisher and year, then the websites.
  static const book = InfoCardConfig._(InfoTemplate.pairAndWide, [
    InfoFact.publisher,
    InfoFact.year,
    InfoFact.websites,
  ], true);

  static InfoCardConfig defaultFor(CatalogueKind kind) =>
      kind == CatalogueKind.book ? book : series;

  /// This configuration on another template: the cells keep their content in
  /// reading order and new cells start empty.
  InfoCardConfig withTemplate(InfoTemplate other) =>
      InfoCardConfig(other, facts, genres: genres);

  InfoCardConfig withFact(int cell, InfoFact fact) => InfoCardConfig(template, [
    for (var i = 0; i < facts.length; i++) i == cell ? fact : facts[i],
  ], genres: genres);

  InfoCardConfig withGenres(bool shown) =>
      InfoCardConfig(template, facts, genres: shown);

  Map<String, Object?> toJson() => {
    'template': template.name,
    'facts': [for (final fact in facts) fact.name],
    'genres': genres,
  };

  /// A saved configuration, or [fallback] when it is missing or unreadable.
  static InfoCardConfig fromJson(Object? json, InfoCardConfig fallback) {
    if (json is! Map) return fallback;
    final template = InfoTemplate.parse(json['template']);
    final facts = json['facts'];
    if (template == null || facts is! List) return fallback;
    return InfoCardConfig(template, [
      for (final fact in facts.take(template.cells)) InfoFact.parse(fact),
    ], genres: json['genres'] is bool ? json['genres'] as bool : true);
  }

  @override
  bool operator ==(Object other) =>
      other is InfoCardConfig &&
      other.template == template &&
      other.genres == genres &&
      _same(other.facts, facts);

  @override
  int get hashCode => Object.hash(template, genres, Object.hashAll(facts));

  static bool _same(List<InfoFact> a, List<InfoFact> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
