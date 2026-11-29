/// A request path reduced to its shape, so reports show which endpoint failed
/// without carrying resource identifiers in free text.
typedef DiagnosticRoute = ({String route, String? book, int? page});

final _digits = RegExp(r'^\d+$');
final _opaqueId = RegExp(r'^(?=[A-Za-z\-_]*\d)[A-Za-z0-9\-_]{8,}$');
final _plainId = RegExp(r'^[A-Za-z0-9\-_]{8,}$');
const _resources = {'books', 'series', 'libraries', 'collections', 'readlists'};

/// `api/v1/books/0AB12CD34/pages/7` → route `api/v1/books/{id}/pages/{n}`,
/// book `0AB12CD34`, page 6 (zero-based). The query string is dropped.
DiagnosticRoute describeRoute(String path) {
  final clean = path.split('?').first.split('#').first;
  final segments = clean.split('/').where((s) => s.isNotEmpty).toList();
  String? book;
  int? page;
  final shaped = <String>[];
  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    final previous = i == 0 ? '' : segments[i - 1];
    if (_digits.hasMatch(segment)) {
      if (previous == 'pages') page = int.tryParse(segment)! - 1;
      shaped.add('{n}');
    } else if (_opaqueId.hasMatch(segment) ||
        (_resources.contains(previous) && _plainId.hasMatch(segment))) {
      if (previous == 'books') book = segment;
      shaped.add('{id}');
    } else {
      shaped.add(segment.length > 32 ? '{id}' : segment);
    }
  }
  return (route: shaped.join('/'), book: book, page: page);
}
