import 'package:dio/dio.dart';

/// A Dio [CancelToken] that follows another cancellation source, such as a
/// reader `CancellationSignal`: pass its `whenCancelled` and `isCancelled`.
/// An already cancelled source cancels the token synchronously, so a request
/// started right after this call is never sent.
CancelToken linkedCancelToken(
  Future<void>? whenCancelled, {
  bool isCancelled = false,
}) {
  final token = CancelToken();
  if (isCancelled) {
    token.cancel();
  } else {
    whenCancelled?.then((_) => token.cancel());
  }
  return token;
}
