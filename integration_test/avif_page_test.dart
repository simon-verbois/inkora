import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/data/raster_validation.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

/// A 360x640 synthetic page.
const page =
    'AAAAIGZ0eXBhdmlmAAAAAGF2aWZtaWYxbWlhZk1BMUIAAADrbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAOcGl0bQAAAAAAAQAAAB5pbG9jAAAAAEQAAAEAAQAAAAEAAAETAAAEQgAAAChpaW5mAAAAAAABAAAAGmluZmUCAAAAAAEAAGF2MDFDb2xvcgAAAABqaXBycAAAAEtpcGNvAAAAFGlzcGUAAAAAAAABaAAAAoAAAAAQcGl4aQAAAAADCAgIAAAADGF2MUOBAQwAAAAAE2NvbHJuY2x4AAEADQAGgAAAABdpcG1hAAAAAAAAAAEAAQQBAoMEAAAESm1kYXQSAAoKGGJs8/tEBDQaEDKxCEyUeHhiGs/MRMNjfTx7Llyh6ogzxrunTlsjuzVgrN4u1aZWK6un7FpZjgcQ//vR0/O8j86LyM5z7tL6WM0sac1DhrWwcXMjn2sEt+DZR26uNkdCtLtHqWfJ89/sfkPE9880m1Syw/gfRP+5i80Oc29oZcQn7SGFeXTMrC97gkh23VjqIlXvBu0cMimCIg3nXa5xSm19xRstIZdISvj2pxz68okHvBafASH8schDwozLLrkdCbtw8XwenOnaUhUYQYq1DS7hS1VCyDRIgPnWduk4IASDr2bsqbPy+LBBunSF2YGVD4gyDg5P+568orIta1aeIbuNdHzN5Fi3A8wnbotSlhRVoVlraFo0PT5Y918+uJ5n1t9EEZ6ZYXTgo+S6otpcfPQNj4zDkyHJjOyO1cb46HT/ubApwA5ppBzgldw6xI/UH8aHfxnGuPN8gKkIYuCmTrv41DoUQnrghwZ0MlL3Fq/Cg0ZWT5QY43/vw8gRcIjHs0295fOKsIclWRXt8448wf/qEGA5WeF5GQnE/exnXxxCBj7+zD/KKIkhx0TTXycrc4vN4Uf//6E1OjNk9uGbJHwo2mEyxyhCGYFVQaeOX4Vgqxz+OS6aBTnavdx9hAD7dhLKhlk27S9VdKKSBVIRpP920MVT5f///8Pj6t2yP5ln3jEb0UfxnprqsmrePf68tO7n9b3JRRmeg4HnJaRZpga8D+gnxGFoOVWg3LuSkYONs4ZQlT4y0zi82MtXWmvtJ8mCJDshDynf+hGNzxLeqrYXKv+2+K1jIeTfpFX7/uGfIcZ+I7ntGCMCZ6oM5uzy6VSOUsD+rBetvn1ZfyTQNst+glGOc5l4nr6aY4av3Cu1gsffOKwmGk56SHnpzVFN5nxGM5Q8fn3jP///8XmU4gEIeBs2fs6NcaXJh//nbp4kEQiZk0PYhhhjtp2xy+/c9q6/sQMGas3yV18xcuxm1Vtk3gEd1fVbHu2VRDJkGfSejdZEfE7OIrjjnrSQkQ7pTM+RFKrr28ruY+b5Q0YyRHJqYjlWQQk5T3m/+qBSbFZNMSHrLz7NpdPBs/9GfJTasSHY+vwE8bWLlo15mkKuTzVg///n1fbpNqTtcUe9zE9qe6lzA7SzvE54hkAg6PWdM/evXZoy8l2yDYNOYHoHcy6wiplmYfVV/91qi2K3OQNQj+KWrAFxFgBdGpUOBeyLhwatlz8sLf9UAHfOAUnLk7nf1jgIJOTR7SS8fZBWkVlCiAD5kuDFG5PAR2oWO+9wTeM59Z8SgYpHe36LfTX4olJRYex2dc8FjQG+tyDxa90Qv3G8NYMYIxo5dx8B3z7MvIXiU0H7WyBFvKFFG8GCHavfTbsErttpZjhZP6PNhdKc8ygreqa0memgLCn6RsBjFnj3fayopBD/dn58Gv6WGXCgIlXF3G7TWO4wF8Pg';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('the platform decodes an AVIF page', (tester) async {
    final bytes = base64Decode(page);
    validateRaster(bytes, 'image/avif');
    await tester.runAsync(() async {
      // The two decoding paths of the reader: page bounds, then pixels.
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      expect((descriptor.width, descriptor.height), (360, 640));
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      expect(frame.image.height, 640);
      frame.image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    });
    await tester.pumpWidget(
      MaterialApp(
        home: ColoredBox(color: Colors.black, child: Image.memory(bytes)),
      ),
    );
    await tester.runAsync(
      () =>
          precacheImage(MemoryImage(bytes), tester.element(find.byType(Image))),
    );
    await binding.convertFlutterSurfaceToImage();
    await tester.pumpAndSettle();
    await binding.takeScreenshot('avif/page');
  });
}
