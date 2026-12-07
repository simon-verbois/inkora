import 'reader_manifest.dart';

/// Which neighbouring volume a reader hands off to.
enum VolumeStep {
  next,
  previous;

  /// Position the destination opens at, for a volume of [pages] pages.
  /// Moving forward starts from the first page; moving back lands on the last
  /// page so reading continues backwards without a jump.
  ReaderLocator entry(int pages) => switch (this) {
    VolumeStep.next => ReaderLocator(0),
    VolumeStep.previous => ReaderLocator(pages < 1 ? 0 : pages - 1, 1),
  };
}
