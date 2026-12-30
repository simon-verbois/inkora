part of 'series_detail_screen.dart';

/// Layout of the series page: the compact single column with tabs, the wide
/// two panes, the reading block and the volume slivers.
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
  Widget _readingDock() => SafeArea(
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
  );

  bool _showSelectionExit(CatalogueItem? item, {required bool wide}) =>
      _selecting && item?.canOpen == true && (wide || _shownTab == 0);

  double _volumeToolsClearance(CatalogueItem item, {required bool wide}) =>
      _selecting
      ? VolumeSelectionBar.clearance +
            (_showSelectionExit(item, wide: wide)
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

  Widget _single(BuildContext context, CatalogueItem item, int count) {
    final extent = _SeriesDetailScreenState._pinnedExtent(context);
    // The page runs under the toolbar.
    final inset = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        InkSpace.xl +
        _volumeToolsClearance(item, wide: false);
    final scroll = _fastScrollbar(
      _scroll,
      CustomScrollView(
        key: ValueKey('series-$_id'),
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          // Keeps the toolbar band: the tabs pin under it, and it veils what
          // scrolls behind the toolbar.
          SliverPersistentHeader(
            pinned: true,
            delegate: _ToolbarBand(
              extent: inset,
              color: Theme.of(context).scaffoldBackgroundColor,
            ),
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
          SliverPersistentHeader(
            pinned: true,
            delegate: _PinnedDelegate(
              extent: extent,
              child: _TabStrip(
                key: _tabsKey,
                controller: _tabs,
                volumes: count,
                onTap: _selectTab,
                height: extent - 2,
              ),
            ),
          ),
          for (final sliver in <Widget>[
            if (_shownTab == 1)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  InkSpace.lg,
                  InkSpace.lg,
                  InkSpace.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  key: const Key('series-about'),
                  child: SeriesAbout(item: item),
                ),
              )
            else if (item.canOpen)
              ..._volumeSlivers(item, wide: false),
            SliverFillRemaining(
              hasScrollBody: false,
              child: SizedBox(height: bottom),
            ),
          ])
            AnimatedBuilder(
              animation: _tabSlide,
              builder: (context, child) => _SlidingSeriesSliver(
                fraction:
                    _tabDirection(context) *
                    (1 - Curves.easeInOut.transform(_tabSlide.value)),
                sliver: child!,
              ),
              child: DecoratedSliver(
                decoration: BoxDecoration(
                  color: Theme.of(context).scaffoldBackgroundColor,
                ),
                sliver: sliver,
              ),
            ),
        ],
      ),
    );
    return InkContent(
      child: AnimatedBuilder(
        animation: _tabSlide,
        child: RepaintBoundary(key: _tabViewportKey, child: scroll),
        builder: (context, child) {
          final previous = _previousTab;
          return ClipRect(
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (previous != null)
                  FractionalTranslation(
                    translation: Offset(
                      -_tabDirection(context) *
                          Curves.easeInOut.transform(_tabSlide.value),
                      0,
                    ),
                    child: IgnorePointer(
                      child: ClipRect(
                        clipper: _SeriesViewportClip(_previousTabTop),
                        child: RawImage(
                          key: const Key('series-outgoing-tab'),
                          image: previous,
                          fit: BoxFit.fill,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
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
                    child: SeriesAbout(item: item),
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

/// Transparent over the artwork at rest, solid once content scrolls under.
class _ToolbarBand extends SliverPersistentHeaderDelegate {
  _ToolbarBand({required this.extent, required this.color});
  final double extent;
  final Color color;
  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      IgnorePointer(
        child: ColoredBox(
          color: color.withValues(alpha: (shrinkOffset / extent).clamp(0, 1)),
          child: const SizedBox.expand(),
        ),
      );
  @override
  bool shouldRebuild(_ToolbarBand old) =>
      old.extent != extent || old.color != color;
}

class _PinnedDelegate extends SliverPersistentHeaderDelegate {
  _PinnedDelegate({required this.extent, required this.child});
  final double extent;
  final Widget child;
  @override
  double get minExtent => extent;
  @override
  double get maxExtent => extent;
  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      child;
  @override
  bool shouldRebuild(_PinnedDelegate old) =>
      old.extent != extent || old.child != child;
}

/// Volume and About tabs on the page background.
class _TabStrip extends StatelessWidget {
  const _TabStrip({
    super.key,
    required this.controller,
    required this.volumes,
    required this.onTap,
    required this.height,
  });
  final TabController controller;
  final int volumes;
  final double height;
  final ValueChanged<int> onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: Align(
      alignment: AlignmentDirectional.bottomStart,
      // Fixed tabs keep both labels on screen at any text size; long labels
      // wrap to a second line instead of scrolling out of view.
      child: InkBottomDivider(
        // A clearly visible rule that fades out toward both edges.
        ruleColor: Theme.of(context).colorScheme.onSurface
            .withValues(alpha: .4),
        child: TabBar(
          dividerColor: Colors.transparent,
          indicatorColor: Colors.transparent,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          key: const Key('series-tabs'),
          controller: controller,
          padding: const EdgeInsets.symmetric(horizontal: InkSpace.sm),
          onTap: onTap,
          tabs: [
            for (final (key, label) in [
              ('series-tab-volumes', context.tr('Volumes ({0})', [volumes])),
              ('series-tab-about', context.tr('About')),
            ])
              Tab(
                key: Key(key),
                height: height,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(bottom: InkSpace.xs),
                      child: Text(
                        label,
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Positioned(
                      bottom: 1,
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(
                          end:
                              controller.index ==
                                  (key == 'series-tab-volumes' ? 0 : 1)
                              ? 1.0
                              : 0.0,
                        ),
                        duration: controller.animationDuration,
                        curve: Curves.easeInOut,
                        builder: (context, progress, _) => Container(
                          width: 32 + 41 * progress,
                          height: 2,
                          decoration: BoxDecoration(
                            color: InkoraTheme.brandColorOf(context)
                                .withValues(alpha: progress),
                            borderRadius: InkRadius.round,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Moves the tab content horizontally without changing its scroll geometry.
class _SlidingSeriesSliver extends SingleChildRenderObjectWidget {
  const _SlidingSeriesSliver({required this.fraction, required Widget sliver})
    : super(child: sliver);

  final double fraction;

  @override
  _RenderSlidingSeriesSliver createRenderObject(BuildContext context) =>
      _RenderSlidingSeriesSliver(fraction);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSlidingSeriesSliver renderObject,
  ) => renderObject.fraction = fraction;
}

class _RenderSlidingSeriesSliver extends RenderProxySliver {
  _RenderSlidingSeriesSliver(this._fraction);

  double _fraction;
  double get _dx => _fraction * constraints.crossAxisExtent;

  set fraction(double value) {
    if (_fraction == value) return;
    _fraction = value;
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    super.paint(context, offset + Offset(_dx, 0));
  }

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    transform.translateByDouble(_dx, 0, 0, 1);
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      _fraction == 0 &&
      super.hitTestChildren(
        result,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      );
}

class _SeriesViewportClip extends CustomClipper<Rect> {
  const _SeriesViewportClip(this.top);

  final double top;

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(0, top.clamp(0, size.height), size.width, size.height);

  @override
  bool shouldReclip(_SeriesViewportClip oldClipper) => top != oldClipper.top;
}
