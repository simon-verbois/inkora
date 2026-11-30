import 'dart:convert';

enum AuthenticationMethod { apiKey, basic }

/// Secrets are deliberately absent from toString and metadata DTOs.
final class Credentials {
  Credentials.apiKey(String key)
    : method = AuthenticationMethod.apiKey,
      username = null,
      secret = key {
    if (key.trim().isEmpty || key.contains(RegExp(r'[\r\n]'))) {
      throw ArgumentError('Enter an API key');
    }
  }

  Credentials.basic(String login, String password)
    : method = AuthenticationMethod.basic,
      username = login.trim(),
      secret = password {
    if (username!.isEmpty || username!.contains(':') || password.isEmpty) {
      throw ArgumentError('Enter a username/email and password');
    }
  }

  final AuthenticationMethod method;
  final String? username;
  final String secret;

  Map<String, String> get headers => switch (method) {
    AuthenticationMethod.apiKey => {'X-API-Key': secret},
    AuthenticationMethod.basic => {
      'Authorization':
          'Basic ${base64Encode(utf8.encode('$username:$secret'))}',
    },
  };
}
