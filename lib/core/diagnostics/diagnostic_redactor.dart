/// Removes credentials and personal identifiers from diagnostic text.
///
/// Two layers cooperate. Static rules recognise structure: credential headers,
/// URL user info, `password=…` pairs, Basic/Bearer values, e-mail addresses,
/// IP addresses, home/app-data paths and long opaque tokens. Learned secrets
/// are exact values this device knows about (server host, username, password,
/// API key, the Basic header blob); they are removed wherever they occur,
/// including inside exception messages that static rules cannot anticipate.
///
/// Redaction is idempotent: the placeholders it emits are never rewritten, so
/// a finished report can safely be passed through again before it leaves the
/// device. Only plain strings cross isolate boundaries (see [snapshot]).
final class DiagnosticRedactor {
  DiagnosticRedactor([Map<String, String>? learned]) : _learned = {...?learned};

  /// The instance every production component shares.
  static final DiagnosticRedactor shared = DiagnosticRedactor();

  static const _maximumLearned = 256;
  static const _maximumSecretLength = 512;

  /// Lower-cased secret → placeholder, oldest first.
  final Map<String, String> _learned;
  final Set<String> _hosts = {};
  RegExp? _learnedRule;

  /// Learned secrets as plain strings, ready for another isolate.
  Map<String, String> snapshot() => Map.unmodifiable(_learned);

  /// Learn [value] so it is replaced by `<label>` wherever it appears.
  void learn(String? value, String label) {
    final secret = value?.trim();
    if (secret == null ||
        secret.isEmpty ||
        secret.length > _maximumSecretLength) {
      return;
    }
    for (final variant in {
      secret,
      Uri.encodeComponent(secret),
      Uri.encodeQueryComponent(secret),
    }) {
      final key = variant.toLowerCase();
      _learned.remove(key);
      _learned[key] = '<$label>';
    }
    while (_learned.length > _maximumLearned) {
      _learned.remove(_learned.keys.first);
    }
    _learnedRule = null;
  }

  /// Learn a server address: host (also with port) and any proxy path prefix.
  void learnServer(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host.isEmpty) return;
    _hosts.add(host);
    learn(host, 'server');
    if (uri.hasPort) learn('$host:${uri.port}', 'server');
    final prefix = uri.path.replaceAll(RegExp(r'/+$'), '');
    if (prefix.length >= 5) learn(prefix, 'path');
  }

  /// Remove every sensitive value from [input].
  String redact(String input) {
    if (input.isEmpty) return input;
    var text = _outsidePlaceholders(input, _applyLearned);
    text = text.replaceAllMapped(
      _headerRule,
      (m) => '${m[1]}${m[2]}<redacted>',
    );
    text = text.replaceAllMapped(_urlRule, _redactUrl);
    text = text.replaceAllMapped(_pairRule, (m) => '${m[1]}<redacted>');
    text = text.replaceAllMapped(_schemeRule, (m) => '${m[1]} <redacted>');
    text = text.replaceAll(_emailRule, '<email>');
    text = text.replaceAll(_ipv4Rule, '<ip>');
    text = text.replaceAll(_ipv6Rule, '<ip>');
    text = text.replaceAll(_androidDataRule, '<app-data>');
    text = text.replaceAll(_storageRule, '<storage>');
    text = text.replaceAllMapped(_homeRule, (m) => '${m[1]}/<user>');
    text = text.replaceAllMapped(_windowsHomeRule, (m) => '${m[1]}<user>');
    text = text.replaceAll(_tokenRule, '<token>');
    return text;
  }

  String _applyLearned(String text) {
    if (_learned.isEmpty) return text;
    final rule = _learnedRule ??= _compileLearned();
    return text.replaceAllMapped(
      rule,
      (m) => _learned[m[0]!.toLowerCase()] ?? '<redacted>',
    );
  }

  RegExp _compileLearned() {
    final keys = _learned.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    // A very short secret would otherwise destroy unrelated words.
    final parts = [
      for (final key in keys)
        key.length < 4
            ? '(?<![A-Za-z0-9])${RegExp.escape(key)}(?![A-Za-z0-9])'
            : RegExp.escape(key),
    ];
    return RegExp(parts.join('|'), caseSensitive: false);
  }

  String _redactUrl(Match m) {
    final scheme = m[1]!;
    var authority = m[2]!;
    var rest = m[3] ?? '';
    final at = authority.lastIndexOf('@');
    final hadCredentials = at >= 0;
    if (hadCredentials) authority = authority.substring(at + 1);
    final portMatch = RegExp(r':(\d{1,5})$').firstMatch(authority);
    final host = portMatch == null
        ? authority
        : authority.substring(0, portMatch.start);
    final port = portMatch?[0] ?? '';
    final String shown;
    if (host.startsWith('<') || host.isEmpty) {
      shown = authority;
    } else if (_ipv4Rule.hasMatch(host) || host.contains('[')) {
      shown = '<ip>$port';
    } else if (host == 'localhost') {
      shown = authority;
    } else if (_hosts.contains(host.toLowerCase())) {
      shown = '<server>$port';
    } else {
      shown = '<host>$port';
    }
    final fragment = rest.indexOf('#');
    if (fragment >= 0) rest = rest.substring(0, fragment);
    final question = rest.indexOf('?');
    var path = question < 0 ? rest : rest.substring(0, question);
    final query = question < 0 ? '' : rest.substring(question + 1);
    path = path
        .split('/')
        .map((segment) => segment.length >= 32 ? '<token>' : segment)
        .join('/');
    final shownQuery = query.isEmpty
        ? ''
        : '?${query.split('&').map(_redactQueryPair).join('&')}';
    return '$scheme://${hadCredentials ? '<credentials>@' : ''}$shown$path'
        '$shownQuery';
  }

  static String _redactQueryPair(String pair) {
    final eq = pair.indexOf('=');
    if (eq < 0) return pair.length > 24 ? '<redacted>' : pair;
    final key = pair.substring(0, eq);
    final value = pair.substring(eq + 1);
    final keep =
        !_sensitiveKey.hasMatch(key) && _safeQueryValue.hasMatch(value);
    return '$key=${keep ? value : '<redacted>'}';
  }

  static String _outsidePlaceholders(
    String text,
    String Function(String) transform,
  ) {
    final out = StringBuffer();
    var from = 0;
    for (final m in _placeholderRule.allMatches(text)) {
      out.write(transform(text.substring(from, m.start)));
      out.write(m[0]);
      from = m.end;
    }
    out.write(transform(text.substring(from)));
    return out.toString();
  }
}

final _placeholderRule = RegExp(
  r'<(?:server|host|user|redacted|email|ip|token|credentials|path|app-data|storage)>',
);

final _headerRule = RegExp(
  r'\b(authorization|proxy-authorization|cookie|set-cookie|x-api-key|x-auth-token)\b(\s*[:=]\s*)[^\r\n]*',
  caseSensitive: false,
);

final _urlRule = RegExp(
  r'''\b((?:https?|wss?|ftps?))://((?:<[a-z\-]+>|[^\s/?#"'<>)\]])*)([^\s"'<>)\]]*)''',
  caseSensitive: false,
);

final _pairRule = RegExp(
  r'''(["']?\b(?:pass(?:word|wd|phrase)?|pwd|secret|token|api[-_]?key|access[-_]?key|private[-_]?key|session(?:[-_]?id)?|credentials?|user[-_]?name|login|e-?mail)\b["']?\s*[:=]\s*)(?:"[^"]*"|'[^']*'|[^\s,;&"'}\]]+)''',
  caseSensitive: false,
);

final _sensitiveKey = RegExp(
  r'pass|pwd|secret|token|key|session|auth|cred|user|login|mail',
  caseSensitive: false,
);

final _safeQueryValue = RegExp(r'^[A-Za-z0-9_.,\-]{1,12}$');

final _schemeRule = RegExp(
  r'\b(basic|bearer|digest)\s+(?=[A-Za-z0-9+/=._~\-]*[0-9=+/._~\-])[A-Za-z0-9+/=._~\-]{8,}',
  caseSensitive: false,
);

final _emailRule = RegExp(
  r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)*\.[A-Za-z]{2,}',
);

final _ipv4Rule = RegExp(
  r'(?<!\d)(?<!\d\.)(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)(?!\d)(?!\.\d)',
);

// Full eight-group form, or any form that uses "::" compression.
final _ipv6Rule = RegExp(
  r'(?<![\w:])(?:(?:[0-9a-fA-F]{1,4}:){7}[0-9a-fA-F]{1,4}|(?:[0-9a-fA-F]{1,4}:){1,7}:(?:[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{1,4}){0,6})?|::(?:[0-9a-fA-F]{1,4}(?::[0-9a-fA-F]{1,4}){0,6})?)(?![\w:])',
);

final _androidDataRule = RegExp(
  r'/data/(?:user/\d+|user_de/\d+|data)/[A-Za-z0-9_.]+',
);

final _storageRule = RegExp(
  r'/storage/(?:emulated/\d+|self/primary|[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4})',
);

final _homeRule = RegExp(r'(/home|/Users)/[^/\s:\\]+');

final _windowsHomeRule = RegExp(r'([A-Za-z]:\\Users\\)[^\\\s]+');

// A digit separates opaque values (hashes, keys, UUIDs) from identifiers.
final _tokenRule = RegExp(
  r'(?<![A-Za-z0-9_\-])(?=[A-Za-z_\-]*\d)[A-Za-z0-9_\-]{32,}(?![A-Za-z0-9_\-])',
);
