import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/core/network/cancel_token_link.dart';
import 'package:inkora/core/network/retry_delay.dart';

void main() {
  test('a linked token follows its source', () async {
    final source = Completer<void>();
    final token = linkedCancelToken(source.future);
    expect(token.isCancelled, isFalse);
    source.complete();
    await token.whenCancel;
    expect(token.isCancelled, isTrue);
  });

  test('an already cancelled source cancels the token synchronously', () {
    expect(
      linkedCancelToken(Future.value(), isCancelled: true).isCancelled,
      isTrue,
    );
    expect(linkedCancelToken(null).isCancelled, isFalse);
  });

  test('retry delays double per attempt, cap at 2^8 s and jitter ±20 %', () {
    expect(retryDelay(0), const Duration(seconds: 1));
    expect(retryDelay(1), const Duration(seconds: 2));
    expect(retryDelay(3), const Duration(seconds: 8));
    expect(retryDelay(20), const Duration(seconds: 256));
    expect(retryDelay(-1), const Duration(seconds: 1));
    expect(retryDelay(1, jitter: 0), const Duration(milliseconds: 1600));
    expect(retryDelay(1, jitter: 1), const Duration(milliseconds: 2400));
  });
}
