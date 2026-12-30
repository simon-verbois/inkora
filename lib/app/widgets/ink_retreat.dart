import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/inkora_motion.dart';
import 'ink_glass.dart';

/// A row that leaves by sliding up under the toolbar while fading, and comes
/// back the same way, on a spring that keeps its momentum when it turns round.
class InkRetreat extends StatefulWidget {
  const InkRetreat({super.key, required this.shown, required this.child});
  final bool shown;
  final Widget child;

  @override
  State<InkRetreat> createState() => _InkRetreatState();
}

class _InkRetreatState extends State<InkRetreat>
    with SingleTickerProviderStateMixin {
  late final _shown = AnimationController.unbounded(
    vsync: this,
    value: widget.shown ? 1 : 0,
  );

  @override
  void didUpdateWidget(InkRetreat old) {
    super.didUpdateWidget(old);
    if (old.shown == widget.shown) return;
    final target = widget.shown ? 1.0 : 0.0;
    if (MediaQuery.disableAnimationsOf(context)) {
      _shown.value = target;
      return;
    }
    _shown.animateWith(
      SpringSimulation(
        InkoraMotion.retreatSpring,
        _shown.value,
        target,
        _shown.velocity,
        snapToEnd: true,
      ),
    );
  }

  @override
  void dispose() {
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _shown,
    child: widget.child,
    builder: (context, child) {
      final shown = _shown.value.clamp(0.0, 1.0);
      return FractionalTranslation(
        translation: Offset(0, shown - 1),
        child: Visibility(
          visible: shown > 0,
          maintainState: true,
          maintainAnimation: true,
          maintainSize: true,
          child: InkGlassFade(opacity: shown, child: child!),
        ),
      );
    },
  );
}
