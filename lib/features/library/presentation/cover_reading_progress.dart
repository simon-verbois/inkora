import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';

/// The two segments sit over the bottom edge of the artwork, with round ends
/// and a visible dot even when a saved position is still on the first page.
class CoverReadingProgress extends StatelessWidget {
  const CoverReadingProgress({super.key, required this.value});

  final double value;
  static const _height = 6.0;
  static const _gap = 4.0;
  static const _read = Color(0xffffad2f);
  static const _remaining = Color(0xff805320);

  Widget _segment(Color color, {double? width}) => SizedBox(
    width: width,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, borderRadius: InkRadius.round),
    ),
  );

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _height,
    child: LayoutBuilder(
      builder: (context, constraints) {
        if (value >= 1) return _segment(_read);

        final gap = _gap.clamp(0, constraints.maxWidth / 3).toDouble();
        final available = constraints.maxWidth - gap;
        final minimum = _height.clamp(0, available / 2).toDouble();
        final readWidth = (available * value).clamp(
          minimum,
          available - minimum,
        );
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _segment(_read, width: readWidth),
            SizedBox(width: gap),
            Expanded(child: _segment(_remaining)),
          ],
        );
      },
    ),
  );
}
