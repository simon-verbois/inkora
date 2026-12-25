import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_strings.dart';
import '../theme/inkora_theme.dart';
import 'ink_surface.dart';

export 'ink_dialogs.dart';
export 'ink_feedback.dart';
export 'ink_settings_section.dart' show InkSettingTile, InkSettingsRow;

/// Width over height of `assets/branding/inkora-wordmark.svg`.
const _wordmarkAspect = 737.959 / 112.974;

class InkoraWordmark extends StatelessWidget {
  const InkoraWordmark({super.key, this.size = 29});
  final double size;
  @override
  Widget build(BuildContext context) {
    // Size follows the former font size so the artwork fits the same headers;
    // the lettering is wider than the previous script, so it is drawn shorter.
    final height = MediaQuery.textScalerOf(context).scale(size) * .5;
    final gradient = Theme.of(context).extension<InkoraColors>()?.brandGradient;
    final logo = SvgPicture.asset(
      'assets/branding/inkora-wordmark.svg',
      width: height * _wordmarkAspect,
      height: height,
      semanticsLabel: 'Inkora',
      colorFilter: gradient == null
          ? ColorFilter.mode(InkoraTheme.brandColorOf(context), BlendMode.srcIn)
          : null,
    );
    if (gradient == null) return logo;
    // Metallic gold: the artwork only supplies the alpha mask.
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: gradient,
      ).createShader(bounds),
      child: logo,
    );
  }
}

class InkPanel extends StatelessWidget {
  const InkPanel({
    super.key,
    this.title,
    this.icon,
    this.action,
    required this.child,
    this.framed = true,
    this.padding,
    this.titleInset = 0,
  });
  final String? title;
  final IconData? icon;
  final Widget? action;
  final Widget child;
  final bool framed;
  final EdgeInsetsGeometry? padding;

  /// Side inset of the title when the content beneath runs edge to edge.
  final double titleInset;
  @override
  Widget build(BuildContext context) {
    final colors = InkoraColors.of(context);
    final contentPadding =
        padding ??
        (framed ? const EdgeInsets.all(InkSpace.md) : EdgeInsets.zero);
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: framed ? 12 : titleInset),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: EdgeInsets.zero,
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, size: 22),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: LText(
                          title!,
                          style: Theme.of(context).textTheme.sectionTitle
                              ?.copyWith(color: colors.heading),
                        ),
                      ),
                    ),
                    ?action,
                  ],
                ),
              ),
            ),
          ),
        Padding(
          padding: title == null
              ? contentPadding
              : contentPadding
                    .resolve(Directionality.of(context))
                    .copyWith(top: 0),
          child: child,
        ),
      ],
    );
    return framed ? InkSurface(child: content) : content;
  }
}

class InkContent extends StatelessWidget {
  const InkContent({
    super.key,
    required this.child,
    this.maxWidth = InkoraLayout.maxContentWidth,
  });
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}
