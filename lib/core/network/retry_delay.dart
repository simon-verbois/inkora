/// Exponential backoff shared by download and progress replay: 2^[attempt]
/// seconds, capped at 2^8 s (about four minutes). [jitter] in [0, 1] spreads
/// the delay by ±20 %; the default 0.5 yields the exact power of two.
Duration retryDelay(int attempt, {double jitter = .5}) => Duration(
  milliseconds: (1000 * (1 << attempt.clamp(0, 8)) * (0.8 + jitter * 0.4))
      .round(),
);

/// Requeue delay after a preemption (reader demand, app pause or network
/// policy). It is not a failure: no attempt is counted and no backoff grows.
const preemptedRetryDelay = Duration(milliseconds: 250);
