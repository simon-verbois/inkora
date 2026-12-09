import 'package:flutter/widgets.dart';

import '../../app/l10n/app_strings.dart';

/// A byte count as KiB, MiB or GiB in the interface language.
String storageSizeLabel(BuildContext context, int bytes) {
  const kib = 1024, mib = 1024 * 1024, gib = 1024 * 1024 * 1024;
  double rounded(double value) => double.parse(value.toStringAsFixed(1));
  if (bytes < mib) return context.tr('{0} KiB', [(bytes / kib).ceil()]);
  if (bytes < gib) return context.tr('{0} MiB', [rounded(bytes / mib)]);
  return context.tr('{0} GiB', [
    double.parse((bytes / gib).toStringAsFixed(2)),
  ]);
}
