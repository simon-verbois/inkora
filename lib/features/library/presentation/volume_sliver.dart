import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inkora_theme.dart';
import '../domain/volume_progress.dart';
import 'volume_browser_controller.dart';
import 'volume_item.dart';

/// Row/tile metrics derived from the theme and text scale.
typedef _Metrics = ({double row, double caption});

/// Lazy single-column volume rows or a cover grid. Rows have a
/// fixed extent, so [offsetOf] can position "jump to current volume" without
/// building intermediate rows.
class VolumeSliver extends StatefulWidget {
  const VolumeSliver({
    super.key,
    required this.seriesId,
    required this.volumes,
    required this.order,
    required this.grid,
    required this.selecting,
    required this.controller,
    required this.actions,
    this.currentId,
    this.focusedId,
  });
  final String seriesId;

  /// Volumes to show, already filtered and ordered.
  final List<SeriesVolume> volumes;

  /// Sequence index of every volume of the series (for Mark previous).
  final Map<String, int> order;
  final bool grid, selecting;
  final VolumeBrowserController controller;
  final VolumeActions actions;
  final String? currentId, focusedId;

  @override
  State<VolumeSliver> createState() => VolumeSliverState();
}

class VolumeSliverState extends State<VolumeSliver> {
  /// SliverLayoutBuilder re-runs on every scroll frame (the scroll offset is
  /// part of its constraints); the produced sliver is cached per cross-axis
  /// extent and rebuilt only when inputs or inherited values change.
  ({double extent, int columns, double main, double spacing, Widget sliver})?
  _layout;
  _Metrics? _metrics;

  /// Main-axis extent of one row or tile, once laid out.
  double? get itemExtent => _layout?.main;

  /// Scroll offset of [index]'s row from the start of this sliver.
  double? offsetOf(int index) {
    final layout = _layout;
    if (layout == null) return null;
    return (index ~/ layout.columns) * (layout.main + layout.spacing);
  }

  @override
  void didUpdateWidget(VolumeSliver oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget;
    if (old.grid != widget.grid ||
        old.selecting != widget.selecting ||
        old.currentId != widget.currentId ||
        old.focusedId != widget.focusedId ||
        old.seriesId != widget.seriesId ||
        !listEquals(old.volumes, widget.volumes) ||
        !mapEquals(old.order, widget.order)) {
      _layout = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _layout = null;
    _metrics = null;
  }

  _Metrics _measure() {
    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: scaler,
    );
    double height(TextStyle? style) {
      painter
        ..text = TextSpan(text: 'Ag', style: style)
        ..layout();
      return painter.height;
    }

    final title = height(volumeTitleStyle(theme));
    final meta = height(theme.textTheme.meta);
    painter.dispose();
    const cover = VolumeRow.coverWidth / InkoraLayout.coverRatio + 2;
    return (
      row:
          math.max(cover, title + meta + InkSpace.xs + 3) + 2 * InkSpace.sm + 1,
      caption: title + meta,
    );
  }

  Widget _build(double extent, _Metrics metrics) {
    final volumes = widget.volumes;
    if (widget.grid) {
      // Two larger covers on a phone; more as the window widens.
      final columns = extent < 560
          ? 2
          : (extent / 175).floor().clamp(3, 6).toInt();
      final gap = extent < 560 ? 10.0 : 12.0;
      final width = (extent - gap * (columns - 1)) / columns;
      final main =
          width / InkoraLayout.coverRatio + InkSpace.xs + metrics.caption;
      return _cache(
        extent,
        columns,
        main,
        InkSpace.md,
        SliverGrid.builder(
          itemCount: volumes.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: gap,
            mainAxisSpacing: InkSpace.md,
            mainAxisExtent: main,
          ),
          itemBuilder: (_, index) => VolumeTile(
            key: ValueKey('volume-tile-${volumes[index].id}'),
            seriesId: widget.seriesId,
            volume: volumes[index],
            index: widget.order[volumes[index].id] ?? 0,
            current: volumes[index].id == widget.currentId,
            focused: volumes[index].id == widget.focusedId,
            selecting: widget.selecting,
            controller: widget.controller,
            actions: widget.actions,
          ),
        ),
      );
    }
    return _cache(
      extent,
      1,
      metrics.row,
      0,
      SliverGrid.builder(
        itemCount: volumes.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 1,
          mainAxisExtent: metrics.row,
        ),
        itemBuilder: (_, index) => VolumeRow(
          key: ValueKey('volume-${volumes[index].id}'),
          seriesId: widget.seriesId,
          volume: volumes[index],
          index: widget.order[volumes[index].id] ?? 0,
          current: volumes[index].id == widget.currentId,
          focused: volumes[index].id == widget.focusedId,
          selecting: widget.selecting,
          controller: widget.controller,
          actions: widget.actions,
        ),
      ),
    );
  }

  Widget _cache(
    double extent,
    int columns,
    double main,
    double spacing,
    Widget sliver,
  ) {
    _layout = (
      extent: extent,
      columns: columns,
      main: main,
      spacing: spacing,
      sliver: sliver,
    );
    return sliver;
  }

  @override
  Widget build(BuildContext context) {
    final metrics = _metrics ??= _measure();
    return SliverLayoutBuilder(
      builder: (_, constraints) {
        final layout = _layout;
        if (layout != null && layout.extent == constraints.crossAxisExtent) {
          return layout.sliver;
        }
        return _build(constraints.crossAxisExtent, metrics);
      },
    );
  }
}
