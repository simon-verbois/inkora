import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkora/reader/domain/reading_settings.dart';

void main() {
  test('high defaults adopt legacy payloads and preserve explicit quality', () {
    final settings = ReadingSettings.resolve([
      ReadingOverrides.fromJson({'mode': 'webtoon'}),
    ]);
    expect(settings.webtoonQuality, WebtoonQuality.sharp);
    expect(settings.rasterQuality.sampling, ImageSampling.high);
    expect(
      ReadingSettings.resolve([
        const ReadingOverrides(webtoonQuality: WebtoonQuality.balanced),
      ]).webtoonQuality,
      WebtoonQuality.balanced,
    );
    expect(
      RasterFormat.fromMediaType('IMAGE/JPEG; charset=binary'),
      RasterFormat.jpeg,
    );
    expect(RasterFormat.fromMediaType('image/avif'), RasterFormat.other);
  });
  test('deep blacks inherit independently and explicit off survives JSON', () {
    final legacy = ReadingOverrides.fromJson({
      'imageQuality': {
        'png': {'filter': 'sepia'},
      },
    });
    expect(ReadingSettings.resolve([legacy]).deepenBlacks, isFalse);
    const enabled = ReadingOverrides(deepenBlacks: true);
    final inherited = ReadingSettings.resolve([enabled, legacy]);
    expect(inherited.deepenBlacks, isTrue);
    final disabled = ReadingOverrides.fromJson(
      const ReadingOverrides(deepenBlacks: false).toJson(),
    );
    final overridden = ReadingSettings.resolve([enabled, legacy, disabled]);
    expect(overridden.deepenBlacks, isFalse);
    expect(overridden.rasterQuality, inherited.rasterQuality);
    expect(overridden, isNot(inherited));
  });

  test('format overrides round trip, inherit separately and ignore profile changes', () {
    final global = ReadingOverrides.fromJson(
      jsonDecode(
        jsonEncode(
          const ReadingOverrides(
            imageQuality: {
              RasterFormat.jpeg: RasterQuality(sampling: ImageSampling.nearest),
              RasterFormat.png: RasterQuality(filter: VisualFilter.grayscale),
            },
          ).toJson(),
        ),
      ) as Map<String, dynamic>,
    );
    final resolved = ReadingSettings.resolveScopes({
      SettingsScope.global: global,
      SettingsScope.library: const ReadingOverrides(
        mode: ReadingMode.manga,
        imageQuality: {
          RasterFormat.png: RasterQuality(filter: VisualFilter.sepia),
        },
      ),
      SettingsScope.book: const ReadingOverrides(mode: ReadingMode.webtoon),
    });
    expect(resolved.rasterQuality.sampling, ImageSampling.high);
    expect(resolved.rasterQuality.filter, VisualFilter.sepia);
    expect(
      resolved.rasterQuality,
      const RasterQuality(filter: VisualFilter.sepia),
    );
    expect(
      resolved,
      ReadingSettings.resolveScopes({
        SettingsScope.global: global,
        SettingsScope.library: const ReadingOverrides(
          mode: ReadingMode.manga,
          imageQuality: {
            RasterFormat.png: RasterQuality(filter: VisualFilter.sepia),
          },
        ),
        SettingsScope.book: const ReadingOverrides(mode: ReadingMode.webtoon),
      }),
    );
    expect(
      resolved.hashCode,
      ReadingSettings.resolveScopes({
        SettingsScope.global: global,
        SettingsScope.library: const ReadingOverrides(
          mode: ReadingMode.manga,
          imageQuality: {
            RasterFormat.png: RasterQuality(filter: VisualFilter.sepia),
          },
        ),
        SettingsScope.book: const ReadingOverrides(mode: ReadingMode.webtoon),
      }).hashCode,
    );
  });
}
