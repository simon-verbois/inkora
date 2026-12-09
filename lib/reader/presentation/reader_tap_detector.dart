import 'dart:async';

import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:material_ui/material_ui.dart';

/// A deliberate tap for toggling the reader controls.
///
/// A plain `GestureDetector.onTap` also fires for a slow or very short slide
/// that never leaves the 18 px touch slop, and for the finger that lands to
/// stop a scrolling webtoon. This detector only reports a tap that
///
/// * moves less than [slop] logical pixels,
/// * lasts at most [maxPress],
/// * uses a single finger, and
/// * did not land while the content was still scrolling (or was just stopped
///   by that very touch).
///
/// It observes raw pointer events and scroll notifications, so it never joins
/// the gesture arena: scrolling, zooming and page turns are unaffected.
///
/// With [onDoubleTapAt] set, a single tap is reported only after the
/// double-tap window ([doubleTapWindow]) passes without a second nearby tap,
/// which is the price of telling the two apart. Without it, taps are reported
/// immediately, so the default reader pays no delay.
class ReaderTapDetector extends StatefulWidget {
  const ReaderTapDetector({
    super.key,
    required this.onTap,
    required this.child,
    this.semanticLabel,
    this.onTapAt,
    this.onDoubleTapAt,
  });

  /// Plain tap, also the accessibility action. Ignored for pointer taps when
  /// [onTapAt] is given.
  final VoidCallback? onTap;

  /// Tap with its position in this widget's coordinates.
  final ValueChanged<Offset>? onTapAt;

  /// Two deliberate taps close in time and place.
  final ValueChanged<Offset>? onDoubleTapAt;
  final Widget child;
  final String? semanticLabel;

  /// Largest movement, in logical pixels, that still counts as a tap.
  static const double slop = 8;

  /// Longest press that still counts as a tap.
  static const Duration maxPress = Duration(milliseconds: 300);

  /// Time within which a second tap makes a double tap.
  static const Duration doubleTapWindow = kDoubleTapTimeout;

  /// Largest distance between the two taps of a double tap.
  static const double doubleTapSlop = 64;

  @override
  State<ReaderTapDetector> createState() => _ReaderTapDetectorState();
}

class _ReaderTapDetectorState extends State<ReaderTapDetector> {
  int _pointers = 0;
  Offset _origin = Offset.zero;
  Duration _downAt = Duration.zero;
  bool _valid = false;

  bool _scrolling = false;
  final _sinceScrollUpdate = Stopwatch();
  // Set while the current pointer-event dispatch (and no longer) has seen a
  // scroll end: a touch that stops a fling ends the scroll in that dispatch.
  bool _endedInDispatch = false;

  /// A scroll that stopped notifying (its view was disposed mid-motion) must
  /// not swallow every later tap.
  bool get _scrollActive =>
      _scrolling && _sinceScrollUpdate.elapsedMilliseconds < 500;

  bool _onScroll(ScrollNotification notification) {
    switch (notification) {
      case ScrollStartNotification():
      case ScrollUpdateNotification():
        _scrolling = true;
        _sinceScrollUpdate
          ..reset()
          ..start();
      case ScrollEndNotification():
        _scrolling = false;
        _endedInDispatch = true;
        scheduleMicrotask(() => _endedInDispatch = false);
      default:
    }
    return false;
  }

  void _down(PointerDownEvent event) {
    _pointers++;
    if (_pointers > 1) {
      _valid = false;
      return;
    }
    _origin = event.position;
    _downAt = event.timeStamp;
    _valid = !_scrollActive && !_endedInDispatch;
  }

  void _move(PointerMoveEvent event) {
    if (_valid &&
        (event.position - _origin).distance > ReaderTapDetector.slop) {
      _valid = false;
    }
  }

  void _up(PointerUpEvent event) {
    final tap =
        _pointers == 1 &&
        _valid &&
        event.timeStamp - _downAt <= ReaderTapDetector.maxPress &&
        (event.position - _origin).distance <= ReaderTapDetector.slop;
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    if (_pointers == 0) _valid = false;
    if (tap) _report(event.localPosition);
  }

  Timer? _pending;
  Offset _pendingAt = Offset.zero;

  void _single(Offset at) {
    if (widget.onTapAt != null) {
      widget.onTapAt!(at);
    } else {
      widget.onTap?.call();
    }
  }

  void _report(Offset at) {
    final doubleTap = widget.onDoubleTapAt;
    if (doubleTap == null) {
      _single(at);
      return;
    }
    if (_pending?.isActive ?? false) {
      _pending!.cancel();
      if ((at - _pendingAt).distance <= ReaderTapDetector.doubleTapSlop) {
        doubleTap(at);
        return;
      }
      _single(_pendingAt);
    }
    _pendingAt = at;
    _pending = Timer(ReaderTapDetector.doubleTapWindow, () => _single(at));
  }

  @override
  void dispose() {
    _pending?.cancel();
    super.dispose();
  }

  void _cancel(PointerCancelEvent event) {
    _pointers = _pointers > 0 ? _pointers - 1 : 0;
    _valid = false;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.semanticLabel,
    onTap: widget.onTap,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: widget.child,
      ),
    ),
  );
}
