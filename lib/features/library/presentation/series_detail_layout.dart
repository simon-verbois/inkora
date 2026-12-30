part of 'series_detail_screen.dart';

/// Layout of the series page: the compact single column, the wide two panes,
/// the reading block and the volume slivers.
extension _SeriesDetailLayout on _SeriesDetailScreenState {
  Widget _readingBlock(CatalogueItem item) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
    child: item.canOpen
        ? SeriesReadAction(
            seriesId: _id,
            onMark: _markSeries,
            onDownload: _downloadSeries,
          )
        : const LText('Unavailable or removed. Saved metadata is retained.'),
  );

  /// The reading actions of a compact window float above the navigation.
  Widget _readingDock(Color canvas) => DecoratedBox(
    // What scrolls under the actions fades out instead of showing through.
    key: const Key('series-dock-fade'),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0, .45, 1],
        colors: [
          canvas.withValues(alpha: 0),
          canvas.withValues(alpha: .9),
          canvas,
        ],
      ),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          InkSpace.md,
          InkSpace.sm,
          InkSpace.md,
          InkSpace.sm,
        ),
        child: Align(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: InkoraLayout.maxSettingsWidth,
            ),
            child: SeriesReadAction(
              seriesId: _id,
              docked: true,
              onMark: _markSeries,
            ),
          ),
        ),
      ),
    ),
  );

  bool _showSelectionExit(CatalogueItem? item) =>
      _selecting && item?.canOpen == true;

  double _volumeToolsClearance(CatalogueItem item, {required bool wide}) =>
      _selecting
      ? VolumeSelectionBar.clearance +
            (_showSelectionExit(item)
                ? VolumeFloatingTools.selectingClearance
                : 0)
      : 0;

  List<Widget> _volumeSlivers(CatalogueItem item, {required bool wide}) => [
    VolumeSection(
      seriesId: _id,
      controller: _browser,
      actions: _actions,
      sliverKey: _sliverKey,
      onInitialJump: wide && !_positionedVolumes
          ? (index) {
              if (!_positionedVolumes) _jump(index, wide: true, initial: true);
            }
          : null,
    ),
  ];

  /// A thumb that can be grabbed and dragged: reaching volume 400 of a long
  /// series takes one drag instead of minutes of flicking.
  Widget _fastScrollbar(ScrollController controller, Widget child) => Scrollbar(
    controller: controller,
    interactive: true,
    thickness: 8,
    radius: const Radius.circular(4),
    child: child,
  );

  /// [obstruction] is what covers the bottom of the body: the reading dock or
  /// selection bar above the shell's navigation.
  Widget _single(
    BuildContext context,
    CatalogueItem item,
    int count, {
    required double obstruction,
  }) {
    // The page runs under the toolbar.
    final inset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bottom =
        obstruction +
        InkSpace.xl +
        // The body's inset already counts the selection bar.
        (_showSelectionExit(item) ? VolumeFloatingTools.selectingClearance : 0);
    final scroll = _fastScrollbar(
      _scroll,
      CustomScrollView(
        key: ValueKey('series-$_id'),
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          // Keeps the toolbar band free: scrolled volumes stop under it.
          SliverPersistentHeader(
            pinned: true,
            delegate: _ToolbarBand(extent: inset),
          ),
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SeriesHero(
                  item: item,
                  volumeCount: count,
                  titleKey: _titleReveal.titleKey,
                  artworkInset: inset,
                ),
                const CatalogueRefreshStatus(),
                if (!item.canOpen) ...[
                  _readingBlock(item),
                  const SizedBox(height: InkSpace.lg),
                ],
              ],
            ),
          ),
          for (final sliver in <Widget>[
            if (item.canOpen) ..._volumeSlivers(item, wide: false),
            SliverFillRemaining(
              hasScrollBody: false,
              child: SizedBox(height: bottom),
            ),
          ])
            // The volumes cover the artwork that reaches below the header.
            DecoratedSliver(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
              ),
              sliver: sliver,
            ),
        ],
      ),
    );
    return InkContent(
      child: Stack(
        fit: StackFit.expand,
        children: [
          scroll,
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: const Key('series-toolbar-veil'),
                painter: _ToolbarVeil(
                  scroll: _scroll,
                  titleStart: SeriesHero.artworkHeight(context),
                  band: inset,
                  status: MediaQuery.paddingOf(context).top,
                  color: Theme.of(context).scaffoldBackgroundColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panes(BuildContext context, CatalogueItem item, int count) {
    final width = MediaQuery.sizeOf(context).width;
    final left = (width * .38).clamp(336.0, 480.0);
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        InkSpace.xl +
        _volumeToolsClearance(item, wide: true);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: left,
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(overscroll: false),
            child: CustomScrollView(
              key: const Key('series-about-pane'),
              controller: _scroll,
              slivers: [
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const CatalogueRefreshStatus(),
                      SeriesHero(
                        item: item,
                        volumeCount: count,
                        titleKey: _titleReveal.titleKey,
                      ),
                      _readingBlock(item),
                    ],
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.all(InkSpace.lg),
                  sliver: SliverToBoxAdapter(
                    key: const Key('series-about'),
                    child: SeriesSummary(item: item),
                  ),
                ),
                SliverToBoxAdapter(child: SizedBox(height: bottom)),
              ],
            ),
          ),
        ),
        const InkVerticalDivider(key: Key('series-pane-divider'), width: 1),
        Expanded(
          // The left pane drives the floating header (title and bar state);
          // the volume pane's scroll notifications stop here.
          child: SafeArea(
            bottom: false,
            child: _ScrollIsolation(
              child: _fastScrollbar(
                _volumesScroll,
                CustomScrollView(
                  key: const Key('series-volumes-pane'),
                  controller: _volumesScroll,
                  scrollCacheExtent: const ScrollCacheExtent.viewport(1),
                  slivers: [
                    if (item.canOpen) ..._volumeSlivers(item, wide: true),
                    SliverToBoxAdapter(
                      child: SizedBox(height: bottom + _volumeEndClearance),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _ScrollIsolation extends StatelessWidget {
  const _ScrollIsolation({required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (_) => true,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (_) => true,
          child: child,
        ),
      );
}

/// The room of the toolbar, which [_ToolbarVeil] paints.
class _ToolbarBand extends SliverPersistentHeaderDelegate {
  _ToolbarBand({required this.extent});
  final double extent;
  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      const IgnorePointer(child: SizedBox.expand());
  @override
  bool shouldRebuild(_ToolbarBand old) => old.extent != extent;
}

/// The artwork scrolls up to the top of the screen, only fading under the
/// status bar. The band turns solid just before the title reaches it, so that
/// no text passes under the toolbar. Painted after layout, it never lags the
/// scroll.
class _ToolbarVeil extends CustomPainter {
  _ToolbarVeil({
    required this.scroll,
    required this.titleStart,
    required this.band,
    required this.status,
    required this.color,
  }) : super(repaint: scroll);
  final ScrollController scroll;

  /// Scroll offset at which the title meets the band.
  final double titleStart;
  final double band, status;
  final Color color;

  static const double _approach = InkSpace.xxl;

  @override
  void paint(Canvas canvas, Size size) {
    // Two positions coexist for one frame while the layout changes width.
    if (!scroll.hasClients) return;
    final offset = scroll.positions.last.pixels;
    final fade = Rect.fromLTWH(0, 0, size.width, status + InkSpace.xl);
    final strength = (offset / band).clamp(0.0, 1.0);
    if (strength > 0) {
      canvas.drawRect(
        fade,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              color.withValues(alpha: strength),
              color.withValues(alpha: 0),
            ],
          ).createShader(fade),
      );
    }
    final solid = ((offset - titleStart) / _approach + 1).clamp(0.0, 1.0);
    if (solid > 0) {
      canvas.drawRect(
        Rect.fromLTWH(0, 0, size.width, band),
        Paint()..color = color.withValues(alpha: solid),
      );
    }
  }

  @override
  bool shouldRepaint(_ToolbarVeil old) => true;
}
