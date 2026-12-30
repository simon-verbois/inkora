import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/inkora_motion.dart';

/// Pops a floating bar in as it appears, on a short spring. Its layout size does
/// not change while it grows.
class InkBubble extends StatefulWidget {
  const InkBubble({super.key, required this.child});
  final Widget child;

  @override
  State<InkBubble> createState() => _InkBubbleState();
}

class _InkBubbleState extends State<InkBubble>
    with SingleTickerProviderStateMixin {
  late final _scale = AnimationController.unbounded(vsync: this, value: .85);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scale.value = 1;
    } else {
      _scale.animateWith(
        SpringSimulation(InkoraMotion.bubbleSpring, .85, 1, 0, snapToEnd: true),
      );
    }
  }

  @override
  void dispose() {
    _scale.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ScaleTransition(scale: _scale, child: widget.child);
}
