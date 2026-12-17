import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// Page-pairing icon, wider than a square icon (3:2) so the pages read clearly.
/// Shows pairing on four example pages: two spreads (1·2, 3·4) or, when
/// [shifted], a spread (2·3) between two muted single pages.
///
/// Two SVG files (`assets/icons/spread_pairing_*.svg`, 36×24 grid) tinted with
/// the surrounding [IconTheme] colour; the height is 7/6 of the icon size.
class SpreadPairingIcon extends StatelessWidget {
  const SpreadPairingIcon({super.key, required this.shifted});

  /// True when page 1 stands alone and the spread holds pages 2 and 3.
  final bool shifted;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final height = (theme.size ?? 24) * 7 / 6;
    return SvgPicture.asset(
      shifted
          ? 'assets/icons/spread_pairing_shifted.svg'
          : 'assets/icons/spread_pairing_paired.svg',
      width: height * 1.5,
      height: height,
      excludeFromSemantics: true,
      colorFilter: ColorFilter.mode(
        theme.color ?? const Color(0xFF000000),
        BlendMode.srcIn,
      ),
    );
  }
}
