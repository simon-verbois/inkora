import 'dart:convert';

import '../../../core/network/credentials.dart';
import '../../../core/network/komga/komga_models.dart';
import '../../../core/network/server_endpoint.dart';

// Moved to lib/core/network so the network layer does not depend on this
// feature; re-exported for existing imports.
export '../../../core/network/credentials.dart';
export '../../../core/network/komga/komga_models.dart' show KomgaUser;

/// Optional startup request injected by the local development entry point.
final class StartupLogin {
  const StartupLogin(this.serverUrl, this.credentials);
  final String serverUrl;
  final Credentials credentials;
}

final class SavedSession {
  const SavedSession({
    required this.endpoint,
    required this.user,
    required this.credentials,
  });

  final ServerEndpoint endpoint;
  final KomgaUser user;
  final Credentials credentials;

  /// JSON tuple prevents collisions across URLs and opaque remote user IDs.
  String get accountId => jsonEncode([endpoint.uri.toString(), user.id]);
}

abstract interface class SessionStore {
  Future<SavedSession?> restore();
  Future<void> save(SavedSession session);
  Future<void> clear();
  Future<List<SavedSession>> savedSessions();
  Future<void> remember(SavedSession session);
  Future<SavedSession?> activate(String accountId);
  Future<void> forget(String accountId);
}

final class ActiveConnectionAlreadySaved implements Exception {
  const ActiveConnectionAlreadySaved();
}
