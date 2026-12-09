const _gib = 1024 * 1024 * 1024;

/// Quota choices of the download settings slider: 1, 2, 4, 8, 16 and 32 GiB,
/// plus the saved value when it is none of those (an older 256 MiB step, or a
/// larger limit), so opening the settings never changes or hides a saved quota.
List<int> downloadQuotaStops(int saved) {
  final stops = [
    for (final gib in const [1, 2, 4, 8, 16, 32]) gib * _gib,
  ];
  if (saved > 0 && !stops.contains(saved)) stops.add(saved);
  return stops..sort();
}
