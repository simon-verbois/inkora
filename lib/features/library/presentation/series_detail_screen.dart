import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/icons/inkora_icons.dart';
import '../../../app/l10n/app_strings.dart';
import '../../../app/theme/inkora_motion.dart';
import '../../../app/theme/inkora_theme.dart';
import '../../../app/widgets/ink_divider.dart';
import '../../../app/widgets/inkora_widgets.dart';
import '../../../app/widgets/route_visibility.dart';
import '../../../offline/application/offline_coordinator.dart';
import '../application/catalogue_providers.dart';
import '../application/series_actions.dart';
import '../domain/catalogue.dart';
import '../domain/volume_progress.dart';
import 'catalogue_detail_widgets.dart';
import 'catalogue_widgets.dart';
import 'series_download_dialog.dart';
import 'series_header.dart';
import 'volume_browser.dart';

part 'series_detail_layout.dart';

/// Series details. Compact windows open on Volumes, with About a tab away.
/// Wide windows show About and the volume browser side by side.
class SeriesDetailScreen extends ConsumerStatefulWidget {
  const SeriesDetailScreen({super.key, required this.id});
  final String id;

  static const paneBreakpoint = 840.0;

  @override
  ConsumerState<SeriesDetailScreen> createState() => _SeriesDetailScreenState();
}

class _SeriesDetailScreenState extends ConsumerState<SeriesDetailScreen>
    with TickerProviderStateMixin, RouteVisibilityMixin {
  final _scroll = ScrollController();
  final _volumesScroll = ScrollController();
  final _titleReveal = DetailTitleReveal();
  late final VolumeBrowserController _browser;
  bool _browserInitialized = false;
  final _sliverKey = GlobalKey<VolumeSliverState>();
  final _tabsKey = GlobalKey();
  final _tabViewportKey = GlobalKey();
  ui.Image? _previousTab;
  double _previousTabTop = 0;
  bool _positionedVolumes = false;
  double _volumeEndClearance = 0;
  late final _tabSlide =
      AnimationController(
        vsync: this,
        duration: InkoraMotion.navigationViewport,
        value: 1,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _clearPreviousTab();
      });
  int _shownTab = 0;
  bool _tabMovesRight = true;
  late TabController _tabs = _tabController(0, reduced: false);

  /// Reduced motion switches tabs without the indicator animation.
  TabController _tabController(int index, {required bool reduced}) =>
      TabController(
        length: 2,
        initialIndex: index,
        vsync: this,
        animationDuration: reduced
            ? Duration.zero
            : InkoraMotion.navigationIndicator,
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_browserInitialized) {
      _browser = VolumeBrowserController()..addListener(_browserChanged);
      _browserInitialized = true;
    }
    final reduced = MediaQuery.disableAnimationsOf(context);
    if ((_tabs.animationDuration == Duration.zero) != reduced) {
      final previous = _tabs;
      _tabs = _tabController(previous.index, reduced: reduced);
      WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
    }
  }

  late final _actions = VolumeActions(
    open: (volume) => openCatalogueItem(context, volume.item),
    read: (volume) => openBookReader(context, volume.item),
    mark: (volume, {required read}) => _mark([volume], read: read),
    markPrevious: _markPrevious,
    select: (volume) => _browser.startSelection([volume.id]),
  );
  bool _selecting = false;
  String get _id => widget.id;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncTitle);
    _observeVisibility();
  }

  /// The toolbar shows the series title once the header's has scrolled away.
  void _syncTitle() {
    if (mounted) _titleReveal.sync(context, _scroll);
  }

  /// While the reader (or another page) covers this page, its device
  /// progress watch pauses instead of re-reading per saved page.
  SeriesPageVisibility? _visibility;
  ProviderSubscription<SeriesPageVisibility>? _visibilityOwner;

  void _observeVisibility() {
    _visibilityOwner?.close();
    _visibilityOwner = ref.listenManual(seriesPageVisibilityProvider(_id), (
      _,
      next,
    ) {
      _visibility?.remove(this);
      _visibility = next..set(this, routeVisible);
    }, fireImmediately: true);
  }

  @override
  void routeVisibilityChanged(bool visible) => _visibility?.set(this, visible);

  @override
  void didUpdateWidget(SeriesDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id) {
      _volumeEndClearance = 0;
      _observeVisibility();
      _browser.endSelection();
      _positionedVolumes = false;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      if (_volumesScroll.hasClients) _volumesScroll.jumpTo(0);
    }
  }

  /// Filter, order, view and selection mode changes are user actions; the
  /// whole page rebuilds for them (never for scrolling or page saves).
  void _browserChanged() {
    if (!mounted) return;
    // A notification from an earlier action would cover the selection bar.
    if (_browser.selecting && !_selecting) {
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
    }
    setState(() {
      // The extra space belongs to the initial order and layout. Selection
      // keeps that geometry so the row stays visible while it is checked.
      if (_selecting == _browser.selecting) _volumeEndClearance = 0;
      _selecting = _browser.selecting;
      _positionedVolumes = true;
    });
  }

  @override
  void dispose() {
    _visibilityOwner?.close();
    _visibility?.remove(this);
    _browser.removeListener(_browserChanged);
    _browser.dispose();
    _tabs.dispose();
    _tabSlide.dispose();
    _clearPreviousTab();
    _scroll.dispose();
    _volumesScroll.dispose();
    _titleReveal.dispose();
    super.dispose();
  }

  SeriesProgress? get _progress =>
      ref.read(seriesProgressProvider(_id)).asData?.value;

  AppStrings get _strings => AppStrings.of(context);

  /// [accountId], captured before any confirmation dialog, refuses an
  /// account switched while the dialog was open.
  Future<void> _mark(
    List<SeriesVolume> volumes, {
    required bool read,
    String? accountId,
  }) async {
    try {
      await markVolumes(ref, volumes, read: read, accountId: accountId);
      if (mounted) {
        notifyInk(
          context,
          'Reading status updated: {0}',
          arguments: [_strings.quantity(volumes.length, 'volume')],
        );
      }
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to save reading progress.');
    }
  }

  /// The one confirmation of a batch status change ([unit] counts targets).
  Future<bool> _confirmMark(
    int count, {
    required bool read,
    required String unit,
  }) => confirmInk(
    context,
    title: read ? 'Mark as read?' : 'Mark as unread?',
    message: read
        ? 'Selection: {0}. Reading progress is saved on this device and synchronized with Komga when connected.'
        : 'Selection: {0}. Their reading progress is reset on this device and on Komga.',
    messageArguments: [_strings.quantity(count, unit)],
    confirmLabel: read ? 'Mark read' : 'Mark unread',
    destructive: !read,
  );

  List<SeriesVolume> _selected() {
    final selection = _browser.selection.value;
    return [
      for (final volume in _progress?.volumes ?? const <SeriesVolume>[])
        if (selection.contains(volume.id) && volume.available) volume,
    ];
  }

  Future<void> _markSelection({required bool read}) async {
    final progress = _progress;
    if (progress == null) return;
    final targets = markTargets(progress, _selected(), read: read);
    if (targets.isEmpty) return;
    final account = await libraryAccount(ref);
    if (account == null || !mounted) return;
    if (targets.length > 1 &&
        !await _confirmMark(targets.length, read: read, unit: 'volume')) {
      return;
    }
    if (!mounted) return;
    _browser.endSelection();
    await _mark(targets, read: read, accountId: account);
  }

  Future<void> _markPrevious(SeriesVolume volume) async {
    final progress = _progress;
    if (progress == null) return;
    final targets = previousUnread(progress, volume);
    if (targets.isEmpty) {
      notifyInk(
        context,
        'Reading status updated: {0}',
        arguments: [_strings.quantity(0, 'volume')],
      );
      return;
    }
    final account = await libraryAccount(ref);
    if (account == null || !mounted) return;
    if (!await confirmInk(
          context,
          title: 'Mark previous volumes as read?',
          message: 'Unread volumes before this one: {0}. Reading progress is saved on this device and synchronized with Komga when connected.',
          messageArguments: [_strings.quantity(targets.length, 'volume')],
          confirmLabel: 'Mark read',
        ) ||
        !mounted) {
      return;
    }
    await _mark(targets, read: true, accountId: account);
  }

  Future<void> _downloadSelection() async {
    final skip = downloadedOrQueued(ref);
    final targets = [
      for (final volume in _selected())
        if (volume.canDownload && !skip.contains(volume.id)) volume.id,
    ];
    if (targets.isEmpty) return;
    final account = await libraryAccount(ref);
    if (account == null || !mounted) return;
    if (targets.length > 1 &&
        !await confirmInk(
          context,
          title: 'Download volumes?',
          message:
              'Selection: {0}. The volumes are added to the download queue.',
          messageArguments: [_strings.quantity(targets.length, 'volume')],
          confirmLabel: 'Download',
        )) {
      return;
    }
    if (!mounted) return;
    _browser.endSelection();
    await _queue(targets, account);
  }

  /// Queues [targets] for [accountId] and reports the batch result.
  Future<void> _queue(List<String> targets, String accountId) async {
    try {
      final result = await queueVolumeDownloads(
        ref,
        targets,
        accountId: accountId,
      );
      if (mounted) {
        notifyInk(
          context,
          'Queued: {0} · Failed: {1}',
          arguments: [result.done, result.failed],
        );
      }
    } catch (_) {
      if (mounted) {
        notifyInk(
          context,
          'Unable to queue this download. Check connection and storage quota.',
        );
      }
    }
  }

  /// Confirm the complete series without entering selection mode.
  Future<void> _downloadSeries() async {
    final progress = _progress;
    if (progress == null) return;
    final skip = downloadedOrQueued(ref);
    try {
      final actions = await ref.read(seriesActionsProvider.future);
      if (actions == null || !mounted) return;
      final rules = await actions.downloadRules(_id);
      if (!mounted) return;
      final choice = await showDialog<SeriesDownloadChoice>(
        context: context,
        animationStyle: InkoraMotion.fastStyle(context),
        builder: (_) => SeriesDownloadDialog(
          progress: progress,
          skip: skip,
          removeFinished: rules.removeFinished,
          keepAhead: rules.keepAhead,
        ),
      );
      if (choice == null || !mounted) return;
      // A dialog must not carry an old account's series operation across login.
      if (await libraryAccount(ref) != actions.accountId || !mounted) return;
      await actions.saveDownloadRules(_id, (
        removeFinished: choice.removeFinished,
        keepAhead: choice.keepAhead,
      ));
      if (!choice.downloadNow) {
        // The coordinator observes the durable rule and admits its bounded
        // window under the current network policy.
        await ref.read(offlineCoordinatorProvider.future);
        if (mounted) notifyInk(context, 'Download rule saved.');
        return;
      }
      final latest = _progress;
      if (latest == null) return;
      final targets = seriesDownloadTargets(
        latest,
        downloadedOrQueued(ref),
        unreadOnly: choice.unreadOnly,
      );
      if (targets.isEmpty) return;
      await _queue(targets, actions.accountId);
    } catch (_) {
      if (mounted) {
        notifyInk(
          context,
          'Unable to queue this download. Check connection and storage quota.',
        );
      }
    }
  }

  Future<void> _markSeries() async {
    final read = await showDialog<bool>(
      context: context,
      animationStyle: InkoraMotion.fastStyle(context),
      builder: (dialogContext) => InkDialog(
        title: 'Reading progress',
        scrollable: true,
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              minTileHeight: 48,
              leading: const Icon(InkIcons.check),
              title: const LText('Mark read'),
              onTap: () => Navigator.pop(dialogContext, true),
            ),
            ListTile(
              minTileHeight: 48,
              leading: const Icon(InkIcons.arrowCounterClockwise),
              title: const LText('Mark unread'),
              onTap: () => Navigator.pop(dialogContext, false),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const LText('Cancel'),
          ),
        ],
      ),
    );
    if (read == null || !mounted) return;
    final progress = _progress;
    if (progress == null) return;
    final targets = markTargets(
      progress,
      progress.volumes.where((volume) => volume.available),
      read: read,
    );
    if (targets.isEmpty) return;
    final account = await libraryAccount(ref);
    if (account == null || !mounted) return;
    if (!await _confirmMark(targets.length, read: read, unit: 'book') ||
        !mounted) {
      return;
    }
    await _mark(targets, read: read, accountId: account);
  }

  List<String> _visibleIds() {
    final progress = _progress;
    if (progress == null) return const [];
    final downloaded =
        ref.read(downloadedIdentitiesProvider).asData?.value ??
        const <String>{};
    return [
      for (final volume in filterVolumes(
        progress,
        _browser.filter,
        downloaded: downloaded,
      ))
        if (volume.available) volume.id,
    ];
  }

  void _clearPreviousTab() {
    _previousTab?.dispose();
    _previousTab = null;
  }

  void _capturePreviousTab(RenderObject? tabs) {
    final viewport = _tabViewportKey.currentContext?.findRenderObject();
    if (tabs is! RenderBox ||
        !tabs.hasSize ||
        viewport is! RenderRepaintBoundary ||
        !viewport.hasSize ||
        viewport.size.isEmpty ||
        viewport.debugNeedsPaint) {
      return;
    }
    _previousTabTop = tabs
        .localToGlobal(Offset(0, tabs.size.height), ancestor: viewport)
        .dy
        .clamp(0, viewport.size.height);
    _previousTab = viewport.toImageSync(
      pixelRatio: math.min(MediaQuery.devicePixelRatioOf(context), 2),
    );
  }

  double _tabDirection(BuildContext context) =>
      (Directionality.of(context) == TextDirection.ltr) == _tabMovesRight
      ? 1
      : -1;

  /// Keeps the tab bar where it is: switching tabs from a scrolled position
  /// shows the new tab's start right below the pinned bar.
  void _selectTab(int index) {
    if (index == _shownTab) return;
    _tabMovesRight = index > _shownTab;
    final render = _tabsKey.currentContext?.findRenderObject();
    _clearPreviousTab();
    if (MediaQuery.disableAnimationsOf(context)) {
      _tabSlide.value = 1;
    } else {
      _capturePreviousTab(render);
      _tabSlide.forward(from: 0);
    }
    final sliver = render == null
        ? null
        : render is RenderSliver
        ? render
        : _ancestorSliver(render);
    setState(() => _shownTab = index);
    if (sliver != null && _scroll.hasClients) {
      final start = sliver.constraints.precedingScrollExtent;
      if (_scroll.offset > start) _scroll.jumpTo(start);
    }
  }

  static RenderSliver? _ancestorSliver(RenderObject render) {
    RenderObject? node = render;
    while (node != null && node is! RenderSliver) {
      node = node.parent;
    }
    return node as RenderSliver?;
  }

  /// Scrolls the volume list to [index] (filtered order) below any pinned
  /// header. Rows have fixed extents, so no intermediate row is built.
  void _jump(int index, {required bool wide, bool initial = false}) {
    final offset = _sliverKey.currentState?.offsetOf(index);
    final render = _sliverKey.currentContext?.findRenderObject();
    final controller = wide ? _volumesScroll : _scroll;
    if (offset == null || render is! RenderSliver || !controller.hasClients) {
      return;
    }
    // Wide: nothing is pinned above the volumes; compact: the tab bar is.
    final pinned = wide
        ? 0.0
        : _pinnedExtent(context) +
              MediaQuery.paddingOf(context).top +
              kToolbarHeight;
    final position = controller.position;
    final start =
        render.constraints.precedingScrollExtent +
        offset -
        pinned -
        InkSpace.md;
    if (initial && !_positionedVolumes) {
      final canPosition =
          routeVisible &&
          position.pixels == position.minScrollExtent &&
          !position.isScrollingNotifier.value;
      // A current volume already fully visible on entry stays in place:
      // moving it would only push earlier rows under the pinned toolbar.
      final extent = _sliverKey.currentState?.itemExtent;
      if (canPosition &&
          extent != null &&
          render.constraints.precedingScrollExtent + offset + extent <=
              position.pixels + position.viewportDimension) {
        setState(() {
          _positionedVolumes = true;
          _volumeEndClearance = 0;
        });
        return;
      }
      // Leave enough room below the final row to align it on entry.
      final extra = canPosition && offset > 0
          ? math.max(0.0, start - position.maxScrollExtent)
          : 0.0;
      setState(() {
        _positionedVolumes = true;
        _volumeEndClearance = extra;
      });
      if (!canPosition) return;
      if (extra > 0) {
        final seriesId = _id;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              _id == seriesId &&
              routeVisible &&
              _volumesScroll.hasClients &&
              _volumesScroll.offset == 0) {
            _jump(index, wide: true, initial: true);
          }
        });
        return;
      }
    }
    final target = start.clamp(0.0, position.maxScrollExtent);
    if (initial || MediaQuery.disableAnimationsOf(context)) {
      controller.jumpTo(target);
    } else {
      controller.animateTo(
        target,
        duration: InkoraMotion.scroll,
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// Height of the compact pinned tab bar at the current text scale;
  /// large text gets room for two-line tab labels.
  static double _pinnedExtent(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return scale > 1.3 ? 40 * scale + 16 : math.max(48.0, 20 * scale + 28);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(catalogueItemProvider((CatalogueKind.series, _id)));
    final volumeCount = ref.watch(
      seriesVolumesProvider(_id).select((value) => value.asData?.value.length),
    );
    final wide =
        MediaQuery.sizeOf(context).width >= SeriesDetailScreen.paneBreakpoint;
    final item = data.asData?.value;
    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _browser.endSelection();
      },
      child: Scaffold(
        extendBody: true,
        extendBodyBehindAppBar: !wide,
        appBar: CatalogueDetailToolbar(
          item: item,
          transparent: !wide,
          download: !wide && item?.canOpen == true
              ? IconButton(
                  key: const Key('detail-download'),
                  tooltip: context.tr('Download volumes'),
                  onPressed: _downloadSeries,
                  icon: const Icon(InkIcons.downloadSimple),
                )
              : null,
          titleReveal: _titleReveal,
          menu: item?.canOpen == true
              ? VolumeOptionsButton(
                  controller: _browser,
                  onSelect: () {
                    if (!wide && _shownTab != 0) {
                      _tabs.animateTo(0, curve: Curves.easeInOut);
                      _selectTab(0);
                    }
                    _browser.startSelection();
                  },
                )
              : null,
        ),
        body: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => InkEmptyState(
            icon: InkIcons.warningCircle,
            title: 'Details unavailable',
            message: 'Unable to open saved details.',
            action: () => ref.invalidate(
              catalogueItemProvider((CatalogueKind.series, _id)),
            ),
            label: 'Retry',
          ),
          data: (item) {
            if (item == null) {
              return const InkEmptyState(
                icon: InkIcons.bookOpen,
                title: 'Item unavailable',
                message: 'This item is not in the saved catalogue.',
              );
            }
            final count = volumeCount ?? item.itemCount;
            return wide
                ? _panes(context, item, count)
                : _single(context, item, count);
          },
        ),
        floatingActionButton: _showSelectionExit(data.asData?.value, wide: wide)
            ? VolumeFloatingTools(controller: _browser)
            : null,
        bottomNavigationBar: _selecting
            ? VolumeSelectionBar(
                key: const Key('selection-bar'),
                seriesId: _id,
                controller: _browser,
                visibleIds: _visibleIds,
                onMark: _markSelection,
                onDownload: _downloadSelection,
              )
            : !wide && item?.canOpen == true
            ? _readingDock()
            : null,
      ),
    );
  }
}
