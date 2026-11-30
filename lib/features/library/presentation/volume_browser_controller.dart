import 'package:flutter/foundation.dart';

import '../domain/catalogue_filters.dart';
import '../domain/volume_progress.dart';

/// Quick volume filters of the series page.
enum VolumeFilter { all, unread, inProgress, downloaded }

String volumeFilterLabel(VolumeFilter filter) => switch (filter) {
  VolumeFilter.all => 'All',
  VolumeFilter.unread => 'Unread',
  VolumeFilter.inProgress => 'In progress',
  VolumeFilter.downloaded => 'Downloaded',
};

/// Volumes matching [filter], in sequence order or reversed.
List<SeriesVolume> filterVolumes(
  SeriesProgress progress,
  VolumeFilter filter, {
  Set<String> downloaded = const {},
  bool descending = false,
}) {
  final result = [
    for (final volume in progress.volumes)
      if (switch (filter) {
        VolumeFilter.all => true,
        VolumeFilter.unread =>
          progress.of(volume.id).status == ReadingStatus.unread,
        VolumeFilter.inProgress => progress.of(volume.id).reading,
        VolumeFilter.downloaded => downloaded.contains('book:${volume.id}'),
      })
        volume,
  ];
  return descending ? result.reversed.toList(growable: false) : result;
}

/// View state of a volume list: filter, order, list/grid and selection.
/// Selection membership lives in [selection] so toggling one volume never
/// rebuilds the page, only the visible rows and the selection bar.
class VolumeBrowserController extends ChangeNotifier {
  VolumeFilter _filter = VolumeFilter.all;
  bool _descending = false, _selecting = false, _grid = false;
  final selection = ValueNotifier<Set<String>>(const {});

  VolumeFilter get filter => _filter;
  bool get descending => _descending;
  bool get grid => _grid;
  bool get selecting => _selecting;

  set filter(VolumeFilter value) {
    if (value == _filter) return;
    _filter = value;
    notifyListeners();
  }

  void toggleOrder() {
    _descending = !_descending;
    notifyListeners();
  }

  void toggleView() {
    _grid = !_grid;
    notifyListeners();
  }

  void startSelection([Iterable<String> ids = const []]) {
    selection.value = {...ids};
    if (!_selecting) {
      _selecting = true;
      notifyListeners();
    }
  }

  void endSelection() {
    selection.value = const {};
    if (_selecting) {
      _selecting = false;
      notifyListeners();
    }
  }

  void toggle(String id) {
    final next = {...selection.value};
    if (!next.remove(id)) next.add(id);
    selection.value = next;
  }

  void selectAll(Iterable<String> ids) => selection.value = {...ids};

  @override
  void dispose() {
    selection.dispose();
    super.dispose();
  }
}

/// Page-level volume operations. Created once per page so rows keep a stable
/// identity and the cached volume sliver stays valid. A null [markPrevious]
/// or [select] leaves that entry out of the row menu (downloaded volumes are
/// a subset of the series, so neither applies there).
final class VolumeActions {
  const VolumeActions({
    required this.open,
    this.read,
    required this.mark,
    this.markPrevious,
    this.select,
  });
  final void Function(SeriesVolume volume) open;
  final void Function(SeriesVolume volume)? read;
  final Future<void> Function(SeriesVolume volume, {required bool read}) mark;
  final Future<void> Function(SeriesVolume volume)? markPrevious;
  final void Function(SeriesVolume volume)? select;
}
