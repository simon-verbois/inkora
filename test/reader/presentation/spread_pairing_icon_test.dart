import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/presentation/spread_pairing_icon.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _pump(WidgetTester tester, {required bool shifted}) =>
    tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: IconTheme(
          data: const IconThemeData(size: 24, color: Color(0xFFAA0000)),
          child: Align(child: SpreadPairingIcon(shifted: shifted)),
        ),
      ),
    );

void main() {
  testWidgets(
    'shows the paired or the shifted artwork, 3:2 and wider than a square icon',
    (tester) async {
      for (final shifted in [false, true]) {
        await _pump(tester, shifted: shifted);
        expect(
          tester.getSize(find.byType(SpreadPairingIcon)),
          const Size(42, 28),
        );
        final picture = tester.widget<SvgPicture>(find.byType(SvgPicture));
        final loader = picture.bytesLoader as SvgAssetLoader;
        expect(
          loader.assetName,
          shifted
              ? 'assets/icons/spread_pairing_shifted.svg'
              : 'assets/icons/spread_pairing_paired.svg',
        );
        expect(find.bySemanticsLabel(RegExp('.')), findsNothing);
      }
    },
  );
}
