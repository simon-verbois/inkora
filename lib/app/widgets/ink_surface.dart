import 'package:material_ui/material_ui.dart';

import '../theme/inkora_theme.dart';
import 'ink_glass.dart';

/// A single painted surface: alpha affects its fill, never its text or icons.
/// No backdrop capture/blur or per-item compositing layer is introduced:
/// only [InkOverlaySurface] is glass.
class InkSurface extends StatelessWidget {
  const InkSurface({
    super.key,
    required this.child,
    this.opacity = 1,
    this.padding = EdgeInsets.zero,
    this.outlined = true,
    this.circular = false,
    this.stadium = false,
  });

  final Widget child;
  final bool outlined;

  /// A fully rounded bar (ends as round as [circular] actions), for floating
  /// bars shown beside or below round floating actions.
  final bool stadium;

  /// A circular surface (round floating actions) instead of the rounded panel.
  final bool circular;
  final double opacity;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer.withValues(alpha: opacity.clamp(0, 1)),
      surfaceTintColor: Colors.transparent,
      shape: circular
          ? CircleBorder(
              side: outlined
                  ? BorderSide(color: scheme.outlineVariant)
                  : BorderSide.none,
            )
          : stadium
          ? StadiumBorder(
              side: outlined
                  ? BorderSide(color: scheme.outlineVariant)
                  : BorderSide.none,
            )
          : RoundedRectangleBorder(
              borderRadius: InkRadius.large,
              side: outlined
                  ? BorderSide(color: scheme.outlineVariant)
                  : BorderSide.none,
            ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// Floating headers, bars and round controls: a pane of [InkGlass].
class InkOverlaySurface extends StatelessWidget {
  const InkOverlaySurface({
    super.key,
    required this.child,
    this.outlined = true,
    this.circular = false,
    this.stadium = false,
    this.backdrop = true,
    this.interactive,
    this.labelled = false,
  });
  final Widget child;
  final bool outlined;
  final bool circular;
  final bool stadium;

  /// See [InkGlass.interactive]; clear controls answer to the finger by default.
  final bool? interactive;

  /// See [InkGlass.labelled].
  final bool labelled;

  /// See [InkGlass.backdrop]; false for large surfaces and
  /// those sitting over text.
  final bool backdrop;

  @override
  Widget build(BuildContext context) => InkGlass(
    backdrop: backdrop,
    interactive: interactive ?? backdrop,
    labelled: labelled,
    outlined: outlined,
    radius: circular || stadium ? InkRadius.round : InkRadius.large,
    child: Material(type: MaterialType.transparency, child: child),
  );
}
