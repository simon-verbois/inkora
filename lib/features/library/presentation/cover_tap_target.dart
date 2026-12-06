import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';

/// Keeps the whole tile tappable while painting touch feedback over artwork
/// only. The transparent material sits above the image, so ink remains visible.
class CoverTapTarget extends StatelessWidget {
  const CoverTapTarget({
    super.key,
    required this.child,
    this.foreground = const [],
    this.onTap,
    this.onTapDown,
    this.onLongPress,
    this.borderRadius = InkRadius.small,
  });

  final Widget child;
  final List<Widget> foreground;
  final VoidCallback? onTap, onLongPress;
  final GestureTapDownCallback? onTapDown;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: onTap,
    onTapDown: onTapDown,
    onLongPress: onLongPress,
    child: Stack(
      children: [
        child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: AspectRatio(
            aspectRatio: InkoraLayout.coverRatio,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: borderRadius,
                    onTap: onTap,
                    onTapDown: onTapDown,
                    onLongPress: onLongPress,
                  ),
                ),
                ...foreground,
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
