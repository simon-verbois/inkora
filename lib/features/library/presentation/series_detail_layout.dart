part of 'series_detail_screen.dart';

/// Layout of the series page: the compact single column with tabs, the wide
/// two panes, the reading block and the volume slivers.
extension _SeriesDetailLayout on _SeriesDetailScreenState {
  Widget _readingBlock(CatalogueItem item) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: InkSpace.lg),
    child: item.canOpen
        ? SeriesReadAction(
            seriesId: _id,
            onDownload: _downloadSeries,
            onMark: _markSeries,
          )
        : const LText('Unavailable or removed. Saved metadata is retained.'),
  );

  /// Floating filter/options (selection exit) apply to the volume list only.
  bool _showVolumeTools(CatalogueItem? item, {required bool wide}) =>
      item?.canOpen == true && (wide || _tabs.index == 1);

  /// Scroll clearance below the volumes for the floating tools and the
  /// selection bar.
  double _volumeToolsClearance(CatalogueItem item, {required bool wide}) {
    final tools = _showVolumeTools(item, wide: wide);
    if (_selecting) {
      return VolumeSelectionBar.clearance +
          (tools ? VolumeFloatingTools.selectingClearance : 0);
    }
    return tools ? VolumeFloatingTools.clearance : 0;
  }

  List<Widget> _volumeSlivers(CatalogueItem item, {required bool wide}) => [
    VolumeSection(
      seriesId: _id,
      focusedId: _focusedVolume?.id,
      controller: _browser,
      actions: _actions,
      sliverKey: _sliverKey,
      onJump: (index) => _jump(index, wide: wide),
      onInitialJump: wide && !_positionedVolumes
          ? (index) {
              if (!_positionedVolumes) _jump(index, wide: true, initial: true);
            }
          : null,
    ),
  ];

  Widget _single(
    BuildContext context,
    CatalogueItem item,
    int count, {
    CatalogueItem? focusedBook,
  }) {
    final extent = _SeriesDetailScreenState._pinnedExtent(context);
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        InkSpace.xl +
        _volumeToolsClearance(item, wide: false);
    return InkContent(
      child: CustomScrollView(
        key: ValueKey('series-$_id'),
        controller: _scroll,
        scrollCacheExtent: const ScrollCacheExtent.viewport(1),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const CatalogueRefreshStatus(),
                if (focusedBook != null)
                  _focusedHero(focusedBook, wide: false)
                else ...[
                  SeriesHero(
                    item: item,
                    volumeCount: count,
                    showBackdrop: false,
                  ),
                  _readingBlock(item),
                ],
                const SizedBox(height: InkSpace.lg),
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
                // TabBar adds its indicator weight below the tabs.
                height: extent - 2,
              ),
            ),
          ),
          for (final sliver in <Widget>[
            if (_tabs.index == 0)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  InkSpace.lg,
                  InkSpace.lg,
                  InkSpace.lg,
                  0,
                ),
                sliver: SliverToBoxAdapter(
                  key: const Key('series-about'),
                  child: SeriesAbout(item: focusedBook ?? item),
                ),
              )
            else if (item.canOpen)
              ..._volumeSlivers(item, wide: false),
            SliverFillRemaining(
              hasScrollBody: false,
              child: SizedBox(height: bottom),
            ),
          ])
            DecoratedSliver(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
              ),
              sliver: sliver,
            ),
        ],
      ),
    );
  }

  Widget _panes(
    BuildContext context,
    CatalogueItem item,
    int count, {
    CatalogueItem? focusedBook,
  }) {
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
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(child: SeriesBackdrop(item: focusedBook ?? item)),
              ScrollConfiguration(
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
                          if (focusedBook != null)
                            _focusedHero(
                              focusedBook,
                              wide: true,
                              showBackdrop: false,
                            )
                          else ...[
                            SeriesHero(
                              item: item,
                              volumeCount: count,
                              topInset: InkFloatingHeader.contentInset(context),
                              showBackdrop: false,
                            ),
                            _readingBlock(item),
                          ],
                        ],
                      ),
                    ),
                    SliverPadding(
                      padding: const EdgeInsets.all(InkSpace.lg),
                      sliver: SliverToBoxAdapter(
                        key: const Key('series-about'),
                        child: SeriesAbout(item: focusedBook ?? item),
                      ),
                    ),
                    SliverToBoxAdapter(child: SizedBox(height: bottom)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const InkVerticalDivider(key: Key('series-pane-divider'), width: 1),
        Expanded(
          // The left pane drives the floating header (title and bar state);
          // the volume pane's scroll notifications stop here.
          child: SafeArea(
            bottom: false,
            child: _ScrollIsolation(
              child: CustomScrollView(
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
      ],
    );
  }

  Widget _focusedHero(
    CatalogueItem item, {
    required bool wide,
    bool showBackdrop = true,
  }) => Stack(
    children: [
      if (wide && showBackdrop)
        Positioned.fill(child: SeriesBackdrop(item: item)),
      Padding(
        padding: EdgeInsets.fromLTRB(
          InkSpace.lg,
          (wide ? InkFloatingHeader.contentInset(context) : 0) + InkSpace.sm,
          InkSpace.lg,
          InkSpace.lg,
        ),
        child: BookDetailHero(item: item),
      ),
    ],
  );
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

/// About (first, default) and Volumes tabs on the page background.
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
          indicatorSize: TabBarIndicatorSize.label,
          indicator: UnderlineTabIndicator(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
            borderSide: BorderSide(
              width: 3,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          key: const Key('series-tabs'),
          controller: controller,
          padding: const EdgeInsets.symmetric(horizontal: InkSpace.sm),
          onTap: onTap,
          tabs: [
            for (final (key, label) in [
              ('series-tab-about', context.tr('About')),
              ('series-tab-volumes', context.tr('Volumes ({0})', [volumes])),
            ])
              Tab(
                key: Key(key),
                height: height,
                child: Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
