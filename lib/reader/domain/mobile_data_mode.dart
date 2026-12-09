/// How far reading prepares pages ahead while the active network is metered
/// (mobile data, a paid hotspot). The visible page is never held back by
/// either mode, and Android Data Saver always pauses preparation.
enum MobileDataMode {
  /// One page of lookahead (8 MiB) and no next-volume preparation while
  /// metered. The default.
  limited,

  /// The same lookahead as on an unmetered network.
  normal;

  static MobileDataMode parse(Object? value) =>
      MobileDataMode.values.where((mode) => mode.name == value).firstOrNull ??
      MobileDataMode.limited;
}
