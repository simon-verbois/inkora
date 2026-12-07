import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Black interstitial naming the volume a reader has just moved to. It covers
/// the new reader while it opens, stays at least [minimum] so the title can be
/// read, then fades away for good.
class VolumeCurtain extends StatefulWidget {
  const VolumeCurtain({
    required this.title,
    required this.ready,
    this.minimum = const Duration(milliseconds: 900),
    super.key,
  });

  /// Server-owned volume title; shown as-is and never translated.
  final String title;

  /// Whether the reader underneath can be shown.
  final bool ready;
  final Duration minimum;

  @override
  State<VolumeCurtain> createState() => _VolumeCurtainState();
}

class _VolumeCurtainState extends State<VolumeCurtain> {
  late final Timer _hold;
  bool _held = true;
  bool _gone = false;

  @override
  void initState() {
    super.initState();
    _hold = Timer(widget.minimum, () {
      if (mounted) setState(() => _held = false);
    });
  }

  @override
  void dispose() {
    _hold.cancel();
    super.dispose();
  }

  bool get _covering => _held || !widget.ready;

  @override
  Widget build(BuildContext context) {
    if (_gone) return const SizedBox.shrink();
    final animate = !MediaQuery.disableAnimationsOf(context);
    if (!_covering && !animate) return const SizedBox.shrink();
    return IgnorePointer(
      ignoring: !_covering,
      child: AnimatedOpacity(
        opacity: _covering ? 1 : 0,
        duration: animate ? const Duration(milliseconds: 250) : Duration.zero,
        onEnd: () {
          if (!_covering && mounted) setState(() => _gone = true);
        },
        child: Material(
          key: const Key('volume-curtain'),
          color: Colors.black,
          child: SizedBox.expand(
            child: Center(
              child: Semantics(
                liveRegion: true,
                label: widget.title,
                excludeSemantics: true,
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    widget.title,
                    textAlign: TextAlign.center,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(color: Colors.white),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
