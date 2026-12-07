import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/icons/inkora_icons.dart';
import '../../app/l10n/app_strings.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../features/library/application/catalogue_providers.dart';
import '../../features/library/domain/catalogue.dart';
import '../../offline/data/progress_store.dart';
import '../../offline/domain/progress.dart';
import '../application/reader_providers.dart';
import '../data/raster_bookmarks.dart';
import '../data/reader_repository.dart';
import '../data/reader_store.dart';
import '../domain/gesture_zones.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';
import '../domain/volume_handoff.dart';
import 'ebook_reader_screen.dart';
import 'raster_navigation_sheet.dart';
import 'raster_top_bar.dart';
import 'reader_chrome.dart';
import 'reader_details.dart';
import 'reader_gesture_guard.dart';
import 'reader_progress_hold.dart';
import 'reader_settings_sheet.dart';
import 'reader_system_ui.dart';
import 'reader_viewport.dart';
import 'volume_curtain.dart';
import 'volume_end_flow.dart';

export 'raster_top_bar.dart' show ReaderHeading, loadReaderHeading;

class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({
    required this.bookId,
    this.gestureZones = const GestureZones(),
    this.handoff,
    super.key,
  });
  final GestureZones gestureZones;
  final String bookId;

  /// Set when this reader replaced the neighbouring volume's reader.
  final VolumeHandoff? handoff;
  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen>
    with WidgetsBindingObserver {
  OpenReader? _locatorOwner;
  ReaderLocator? _currentLocator;
  int _positionRevision = 0;

  /// Holds saves from a reader whose position was set explicitly. A held
  /// reader keeps its viewport until the reopened book replaces it.
  late final _hold = ReaderProgressHold(
    recovery: ReaderProgressRecovery.reopen,
    onHold: () => _positionRevision++,
  );
  final _navigation = ValueNotifier<ReaderLocator?>(null);

  /// Visible page for the top-bar subtitle. Only the subtitle listens; the
  /// int comparison makes repeated same-page reports free.
  final _page = ValueNotifier<int>(0);
  bool _ending = false;
  bool _refreshing = false;
  bool _changingChapter = false;

  /// Overlay visibility. Only the chrome listens, so toggling never rebuilds
  /// the page stack.
  final _controls = ValueNotifier(false);
  bool _parentOpen = false;
  bool _parentPopped = false;
  bool _parentBarsShown = false;
  bool _parentWasImmersive = false;
  ModalRoute<dynamic>? _route;
  Animation<double>? _coverAnimation;
  late final ReaderSystemUiOwner _systemUi;

  bool get _immersive => !widget.gestureZones.showSystemBars;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _coverAnimation?.removeStatusListener(_parentTransitionChanged);
      _route = route;
      _coverAnimation = route?.secondaryAnimation;
      _coverAnimation?.addStatusListener(_parentTransitionChanged);
    }
  }

  void _parentTransitionChanged(AnimationStatus _) => _settleParent();

  // Keep WindowInsets stable while Material animates the live reader surface.
  // A push result completes at pop intent, before the reverse animation ends.
  void _settleParent() {
    if (!mounted || !_parentOpen) return;
    if (!_parentPopped) {
      if (!_parentBarsShown &&
          _route?.isCurrent == false &&
          _coverAnimation?.isAnimating != true) {
        _parentBarsShown = true;
        if (_parentWasImmersive) {
          unawaited(ReaderSystemUi.setImmersive(false, owner: _systemUi));
        }
      }
    } else if (_route?.isCurrent == true &&
        _coverAnimation?.isDismissed != false) {
      final restoreBars = _parentWasImmersive || _immersive;
      setState(() {
        _parentOpen = false;
        _parentPopped = false;
        _parentBarsShown = false;
      });
      // This reader is on top again: reclaim bars released by a reader that
      // was opened from the parent page in the meantime.
      if (restoreBars) ReaderSystemUi.reacquire(_systemUi, _immersive);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _systemUi = ReaderSystemUi.acquire(_immersive);
  }

  /// Book-scoped: pairing depends on this volume's page order. Other book
  /// overrides are preserved; the settings stream re-pairs the viewport.
  Future<void> _toggleSpreadOffset(
    ReaderStore store,
    ReaderManifest manifest,
  ) async {
    try {
      await store.toggleSpreadOffset(manifest);
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to save page pairing.');
      }
    }
  }

  OpenReader? _headingOwner;
  Future<ReaderHeading>? _heading;

  /// Memoized per opened book; created when the controls first appear.
  Future<ReaderHeading>? _headingFor(
    OpenReader reader,
    ReaderRepository? repository,
  ) {
    if (repository == null) return null;
    if (!identical(_headingOwner, reader)) {
      _headingOwner = reader;
      _heading = loadReaderHeading(repository, reader.manifest);
    }
    return _heading;
  }

  void _toggleControls() => _controls.value = !_controls.value;

  @override
  void didUpdateWidget(ReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_parentOpen &&
        oldWidget.gestureZones.showSystemBars !=
            widget.gestureZones.showSystemBars) {
      unawaited(ReaderSystemUi.setImmersive(_immersive, owner: _systemUi));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_parentOpen &&
        ModalRoute.of(context)?.isCurrent == true) {
      ReaderSystemUi.reacquire(_systemUi, _immersive);
    }
  }

  @override
  void dispose() {
    _coverAnimation?.removeStatusListener(_parentTransitionChanged);
    _navigation.dispose();
    _page.dispose();
    _controls.dispose();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(ReaderSystemUi.release(_systemUi));
    super.dispose();
  }

  Future<void> _refresh() async {
    final bookId = widget.bookId;
    setState(() => _refreshing = true);
    try {
      final repository = await ref.read(readerRepositoryProvider.future);
      if (repository == null) return;
      final refreshed = await repository.open(bookId, refresh: true);
      repository.release(refreshed);
      if (mounted) ref.invalidate(openReaderProvider(bookId));
    } catch (error) {
      if (mounted) {
        notifyInk(
          context,
          error is ReaderFailure
              ? error.message
              : 'Unable to refresh this book.',
        );
      }
    } finally {
      if (mounted) setState(() => _refreshing = false);
    }
  }

  Future<bool> _openVolume(
    OpenReader reader,
    String id,
    VolumeHandoff handoff,
  ) async {
    setState(() => _changingChapter = true);
    final entries = ref.read(volumeEntriesProvider);
    try {
      if (!mounted) return false;
      reader.prefetch?.suspend(true);
      entries[id] = handoff.step;
      if (GoRouterState.of(context).name != 'series-reader' ||
          reader.manifest.seriesId == null) {
        context.pushReplacementNamed(
          'reader',
          pathParameters: {'id': id},
          extra: handoff,
        );
        return true;
      }
      context.pushReplacementNamed(
        'series-reader',
        pathParameters: {
          'kind': 'series',
          'id': reader.manifest.seriesId!,
          'bookId': id,
        },
        extra: handoff,
      );
      return true;
    } catch (_) {
      entries.remove(id);
      if (mounted) {
        notifyInk(
          context,
          handoff.step == VolumeStep.next
              ? 'Unable to open the next chapter.'
              : 'Unable to open this book.',
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _changingChapter = false);
    }
  }

  Future<String> _title(String id) async {
    final catalogue = await ref.read(catalogueRepositoryProvider.future);
    // Exact lookup remains account/publication scoped; never infer remote IDs.
    return (await catalogue?.store.item(CatalogueKind.book, id).first)?.title ??
        '';
  }

  /// Dragging or turning back past the first page opens the previous volume
  /// on its last page. Nothing happens when there is no accessible one.
  Future<void> _start(OpenReader reader) async {
    if (_ending || _changingChapter) return;
    _ending = true;
    try {
      final repository = await ref.read(readerRepositoryProvider.future);
      if (repository == null || !mounted) return;
      final id = await repository.previousChapterId(reader.manifest);
      if (id == null || !mounted) return;
      final title = await _title(id);
      if (!mounted) return;
      await _openVolume(reader, id, VolumeHandoff(VolumeStep.previous, title));
    } catch (_) {
      if (mounted) notifyInk(context, 'Unable to open this book.');
    } finally {
      _ending = false;
    }
  }

  Future<void> _navigate(OpenReader reader, {bool bookmarks = false}) async {
    final repository = await ref.read(readerRepositoryProvider.future);
    if (!mounted || repository == null) return;
    final result = await showInkSheet<ReaderLocator>(
      context: context,
      child: RasterNavigationSheet(
        reader: reader,
        current: _currentLocator ?? reader.locator,
        bookmarks: RasterBookmarks(
          repository.store.database,
          reader.manifest.accountId,
          reader.manifest.bookId,
        ),
        showBookmarks: bookmarks,
      ),
    );
    if (mounted && result != null) _navigation.value = result;
  }

  Future<void> _end(OpenReader reader, {bool continueReading = false}) async {
    if (_ending) return;
    _ending = true;
    try {
      final repository = await ref.read(readerRepositoryProvider.future);
      if (repository == null || !mounted) return;
      final nextId = await repository.nextChapterId(reader.manifest);
      final nextItem = nextId == null
          ? null
          : await (await ref.read(catalogueRepositoryProvider.future))?.store
                .item(CatalogueKind.book, nextId)
                .first;
      if (!mounted) return;
      String? action;
      if (continueReading && nextId != null) {
        action = 'next';
      } else {
        action = await showInkSheet<String>(
          context: context,
          child: VolumeEndSheet(next: nextItem),
        );
      }
      if (action == null || !mounted) return;
      final last = ReaderLocator(reader.manifest.pages.length - 1, 1);
      final previous = _hold.held;
      _hold.held = reader;
      try {
        await ProgressStore(
          repository.store.database,
          repository.store.accountId,
        ).save(reader.manifest, last, operation: ProgressOperation.complete);
      } catch (_) {
        _hold.held = previous;
        rethrow;
      }
      if (!mounted) return;
      if (action == 'next' && nextId != null) {
        final handoff = VolumeHandoff(VolumeStep.next, nextItem?.title ?? '');
        if (!await _openVolume(reader, nextId, handoff)) _hold.held = previous;
      } else {
        final seriesId = reader.manifest.seriesId;
        if (seriesId == null || seriesId.isEmpty) {
          await _details(reader);
        } else if (GoRouterState.of(context).name == 'series-reader' &&
            GoRouterState.of(context).pathParameters['id'] == seriesId) {
          context.pop();
        } else {
          context.pushReplacementNamed(
            'catalogue-detail',
            pathParameters: {'kind': 'series', 'id': seriesId},
          );
        }
      }
    } catch (_) {
      if (mounted) {
        notifyInk(context, 'Unable to finish this volume. Try again.');
      }
    } finally {
      _ending = false;
    }
  }

  Future<void> _settings(OpenReader reader) async {
    final repository = await ref.read(readerRepositoryProvider.future);
    if (!mounted || repository == null) return;
    await showInkSheet<void>(
      context: context,
      child: ReaderSettingsSheet(
        modal: true,
        showTitle: false,
        showScope: false,

        store: repository.store,
        manifest: reader.manifest,
      ),
    );
  }

  Future<void> _details(OpenReader reader) async {
    reader.prefetch?.suspend(true);
    try {
      await openReaderDetails(context, reader.manifest);
    } finally {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        reader.prefetch?.suspend(false);
      }
    }
  }

  Future<void> _parent(OpenReader reader) async {
    if (_parentOpen || _route?.isCurrent != true) return;
    _parentWasImmersive = _immersive;
    setState(() => _parentOpen = true);
    reader.prefetch?.suspend(true);
    try {
      final dismissed = openReaderSeries(context, reader.manifest);
      // Zero-duration routes need no status change; never await a native call.
      WidgetsBinding.instance.addPostFrameCallback((_) => _settleParent());
      await dismissed;
    } finally {
      if (mounted) {
        _parentPopped = true;
        _settleParent();
      }
    }
  }

  Future<void> _progress(OpenReader reader) => _hold.show(
    context,
    reader: reader,
    current: () => _currentLocator ?? reader.locator,
    reopen: () => ref.invalidate(openReaderProvider(widget.bookId)),
  );

  @override
  Widget build(BuildContext context) {
    final zones = widget.gestureZones;
    final data = ref.watch(openReaderProvider(widget.bookId));
    final preferences = ref.watch(readingSettingsProvider(widget.bookId));
    final repository = ref.watch(readerRepositoryProvider).asData?.value;
    final opened = data.asData?.value;
    final handoff = widget.handoff;
    if (opened != null && opened.manifest.isDocument && repository != null) {
      final ebook = EbookReaderScreen(
        key: ObjectKey(opened),
        reader: opened,
        systemUi: _systemUi,
        onSeries: () => _parent(opened),
        active: !_parentOpen,
        gestureZones: zones,
        repository: repository,
        settings:
            preferences.asData?.value ??
            const ReadingSettings(mode: ReadingMode.ebook),
      );
      return handoff == null
          ? ebook
          : Stack(
              fit: StackFit.expand,
              children: [
                ebook,
                VolumeCurtain(title: handoff.title, ready: true),
              ],
            );
    }
    // System Back leaves the reader only while its overlay is shown; with the
    // overlay hidden it reveals it first, so a stray swipe never exits.
    return ValueListenableBuilder<bool>(
      valueListenable: _controls,
      builder: (context, visible, scaffold) => PopScope(
        canPop:
            visible || opened == null || data.hasError || preferences.hasError,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _controls.value = true;
        },
        child: scaffold!,
      ),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            ReaderGestureGuard(
              zones: zones,
              reserveSideBands:
                  preferences.asData?.value.mode != ReadingMode.webtoon,
              child: _body(data, preferences, repository),
            ),
            if (handoff != null)
              VolumeCurtain(
                title: handoff.title,
                ready: !data.isLoading && !preferences.isLoading,
              ),
            ValueListenableBuilder<bool>(
              valueListenable: _controls,
              builder: (context, visible, _) =>
                  !visible && !data.hasError && !preferences.hasError
                  ? const SizedBox.shrink()
                  : Align(
                      alignment: Alignment.topCenter,
                      child: opened == null
                          ? ReaderTopBar(
                              title: context.tr('Reader'),
                              onBack: () => context.pop(),
                              actions: const [],
                            )
                          : RasterTopBar(
                              manifest: opened.manifest,
                              heading: _headingFor(opened, repository),
                              page: _page,
                              onBack: () => context.pop(),
                              onDetails: () => _details(opened),
                              onSeries: () => _parent(opened),
                            ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(
    AsyncValue<OpenReader> data,
    AsyncValue<ReadingSettings> preferences,
    ReaderRepository? repository,
  ) => data.when(
    loading: () => const ReaderLoadingView(),
    error: (error, _) => ReaderErrorView(
      message: error is ReaderFailure
          ? error.message
          : 'Unable to open this book.',
      actionLabel: 'Retry',
      onAction: () => ref.invalidate(openReaderProvider(widget.bookId)),
    ),
    data: (reader) {
      if (preferences.hasError) {
        return const ReaderErrorView(
          message: 'Unable to load reading preferences.',
        );
      }
      if (!preferences.hasValue) return const ReaderLoadingView();
      if (!identical(_locatorOwner, reader)) {
        _locatorOwner = reader;
        _currentLocator = reader.locator;
        _page.value = reader.locator.pageIndex;
      }
      return ReaderViewport(
        key: ValueKey((
          reader.manifest.key(0),
          _hold.holds(reader) ? _positionRevision - 1 : _positionRevision,
        )),
        navigation: _navigation,
        active: !_parentOpen,
        onEnd: () => _end(reader, continueReading: true),
        onStart: () => unawaited(_start(reader)),
        onLocatorChanged: (locator) {
          _currentLocator = locator;
          _page.value = locator.pageIndex;
        },
        reader: reader,
        settings: preferences.asData?.value ?? const ReadingSettings(),
        controls: _controls,
        controlsActions: ReaderActionRow(
          children: [
            ReaderQuickAction(
              label: 'Pages',
              icon: InkIcons.squaresFour,
              onPressed: () => _navigate(reader),
            ),
            ReaderQuickAction(
              label: 'Bookmarks',
              icon: InkIcons.bookmarks,
              onPressed: () => _navigate(reader, bookmarks: true),
            ),
            ReaderQuickAction(
              label: 'Settings',
              icon: InkIcons.slidersHorizontal,
              onPressed: () => _settings(reader),
            ),
            ReaderMoreAction(
              entries: [
                ReaderMenuEntry(
                  label: 'Finish volume',
                  icon: InkIcons.checkCircle,
                  onSelected: _changingChapter ? null : () => _end(reader),
                ),
                ReaderMenuEntry(
                  label: 'Reading progress',
                  icon: InkIcons.clockCounterClockwise,
                  onSelected: () => unawaited(_progress(reader)),
                ),
                ReaderMenuEntry(
                  label: 'Refresh book',
                  icon: InkIcons.arrowsClockwise,
                  onSelected: _refreshing ? null : () => unawaited(_refresh()),
                ),
              ],
            ),
          ],
        ),
        onToggleControls: _toggleControls,
        saveLocator: (locator) async {
          if (repository != null && !_hold.holds(reader)) {
            await repository.store.saveLocator(reader.manifest, locator);
          }
        },
        onToggleSpreadOffset: repository == null
            ? null
            : () => unawaited(
                _toggleSpreadOffset(repository.store, reader.manifest),
              ),
      );
    },
  );
}
