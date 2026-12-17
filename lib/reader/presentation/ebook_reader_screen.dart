import 'dart:async';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:flutter_readium/flutter_readium.dart' hide ReadiumReaderWidget;
import 'package:flutter_readium/reader_widget.dart' as native;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';

import '../../app/l10n/app_strings.dart';
import '../../app/theme/appearance_palette.dart';
import '../../app/widgets/image_enhancement.dart';
import '../../app/widgets/inkora_widgets.dart';
import '../../core/diagnostics/diagnostic_log.dart';
import '../../core/images/image_enhancement.dart';
import '../../offline/application/offline_coordinator.dart';
import '../../offline/data/download_store.dart';
import '../../offline/data/progress_store.dart';
import '../../offline/domain/progress.dart';
import '../application/reader_providers.dart';
import '../data/ebook_bookmarks.dart';
import '../data/ebook_text_search.dart';
import '../data/manifest_codec.dart';
import '../data/reader_repository.dart';
import '../domain/ebook_locator.dart';
import '../domain/gesture_zones.dart';
import '../domain/page_source.dart';
import '../domain/reader_manifest.dart';
import '../domain/reading_settings.dart';
import 'ebook_bookmarks_sheet.dart';
import 'ebook_document_loader.dart';
import 'ebook_fonts.dart';
import 'ebook_locators.dart';
import 'ebook_native_config.dart';
import 'ebook_page_frame.dart';
import 'ebook_page_numbers.dart';
import 'ebook_paper_background.dart';
import 'ebook_pdf_surface.dart';
import 'ebook_presentation.dart';
import 'ebook_reader_chrome.dart';
import 'ebook_search_sheet.dart';
import 'ebook_selection.dart';
import 'ebook_toc_sheet.dart';
import 'reader_chrome.dart';
import 'reader_gesture_guard.dart';
import 'reader_progress_hold.dart';
import 'reader_progress_writer.dart';
import 'reader_settings_sheet.dart';
import 'reader_system_ui.dart';
import 'reading_colors.dart';

/// Local native publication surface. Position events update only the footer;
/// native reflow and navigation never reconstruct the platform view.
class EbookReaderScreen extends ConsumerStatefulWidget {
  const EbookReaderScreen({
    super.key,
    required this.reader,
    required this.repository,
    required this.settings,
    this.gestureZones = const GestureZones(),
    this.onSeries,
    this.active = true,
    this.systemUi,
  });
  final OpenReader reader;
  final ReaderRepository repository;
  final ReadingSettings settings;
  final GestureZones gestureZones;
  final VoidCallback? onSeries;
  final bool active;

  /// The enclosing reader route's system-bar ownership. A standalone ebook
  /// surface acquires and releases its own.
  final ReaderSystemUiOwner? systemUi;
  @override
  ConsumerState<EbookReaderScreen> createState() => _EbookReaderScreenState();
}

class _EbookReaderScreenState extends ConsumerState<EbookReaderScreen>
    with WidgetsBindingObserver {
  final _engine = FlutterReadium();
  final _controls = ValueNotifier(false);
  final _position = ValueNotifier<(int, double)>((0, 0));
  final _pageNumbers = EbookPageNumbersController();
  StreamSubscription<Locator>? _locations;
  final _download = EbookDownloadWait();
  StreamSubscription<ReadiumError>? _errors;
  Publication? _publication;
  EbookPositionMap? _positionMap;
  final _pdfController = PdfViewerController();
  String? _pdfPath;
  Widget? _surface;
  String? _message;
  Locator? _current;
  late final ReaderProgressWriter<({ReaderLocator locator, bool rewind})>
  _progressWriter;
  Future<void> _preferences = Future.value();
  Future<void> _bookmarkWrites = Future.value();
  bool _bookmarkDecorationsReady = false;
  bool _presentationReady = false;
  bool _disableAnimations = false;
  ({
    bool animations,
    bool separator,
    ImageEnhancement imageEnhancement,
    bool tapToTurnPages,
    int dividerColor,
    bool paperTexture,
    bool pageNumbers,
  })?
  _lastPresentation;
  ImageEnhancement _imageEnhancement = ImageEnhancement.off;
  EPUBPreferences? _lastEPUBPreferences;
  bool _backgrounded = false;
  bool _rewind = false;

  /// Queued positions land before the sheet; a failed change resumes saving.
  late final _hold = ReaderProgressHold(
    recovery: ReaderProgressRecovery.resume,
    settle: () {
      _progressWriter.flush();
      return _progressWriter.idle;
    },
    onHold: () => _progressWriter.discard(),
  );
  ReaderLocator? _lastLocator;
  bool get _epub =>
      widget.reader.manifest.documentType == 'application/epub+zip';
  ReaderManifest get _manifest => widget.reader.manifest;
  late final _bookmarks = EbookBookmarks(
    widget.repository.store.database,
    _manifest.accountId,
    _manifest.bookId,
  );
  List<EbookLocator> _saved = [];
  ReaderSystemUiOwner? _ownSystemUi;

  // Readium's API owns one native publication. Serialize close/open across
  // route replacement so disposal cannot close the following book.
  static Future<void> _nativeLifecycle = Future.value();
  Future<T> _native<T>(Future<T> Function() action) {
    final result = _nativeLifecycle.then((_) => action());
    _nativeLifecycle = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _progressWriter = ReaderProgressWriter(
      save: (entry) =>
          ProgressStore(
            widget.repository.store.database,
            _manifest.accountId,
          ).save(
            _manifest,
            entry.locator,
            operation: entry.rewind
                ? ProgressOperation.rewind
                : ProgressOperation.advance,
          ),
      delay: const Duration(milliseconds: 350),
      // A jump marks only the next committed position as a rewind.
      seal: (entry) {
        final rewind = _rewind;
        _rewind = false;
        return (locator: entry.locator, rewind: rewind);
      },
      onError: () => _showError('Unable to save reading position.'),
    );
    _chromeChanged();
    _position.value = (
      widget.reader.locator.pageIndex,
      widget.reader.locator.fraction,
    );
    unawaited(_open());
  }

  // Controls overlay the publication. Changing system insets here would reflow
  // EPUB text and shift PDF geometry on every control toggle.
  // [reclaim] when this reader's route is known to be on top again.
  void _chromeChanged({bool reclaim = false}) {
    if (!widget.active) return;
    final immersive = !widget.gestureZones.showSystemBars;
    final owner = widget.systemUi ?? _ownSystemUi;
    if (owner == null) {
      _ownSystemUi = ReaderSystemUi.acquire(immersive);
    } else if (reclaim) {
      ReaderSystemUi.reacquire(owner, immersive);
    } else {
      unawaited(ReaderSystemUi.setImmersive(immersive, owner: owner));
    }
  }

  Future<void> _open() async {
    try {
      var file = await widget.repository.assets.documentFile(_manifest);
      if (!mounted) return;
      if (file == null) {
        if (widget.reader.offline) {
          throw const FormatException('Offline ebook unavailable');
        }
        final coordinator = await ref.read(offlineCoordinatorProvider.future);
        if (coordinator == null || !mounted) return;
        final id = await coordinator.downloads.enqueue(_manifest.bookId);
        final job = await coordinator.store.job(id);
        if (job?.state != DownloadState.complete) {
          await _download.until(coordinator.store, id);
        }
        if (!mounted) return;
        file = await widget.repository.assets.documentFile(_manifest);
      }
      if (file == null || !mounted) {
        throw const FormatException('Missing ebook file');
      }
      _saved = await readOptionalEbookBookmarks(_bookmarks, _manifest.bookId);
      if (_epub) {
        _positionMap = await buildEbookPositionMap(_manifest.positions);
      }
      if (!mounted) return;
      if (!_epub) {
        _pdfPath = file.path;
        _surface = _pdfSurface();
        setState(() {});
        return;
      }
      final publication = await _native(() async {
        if (!mounted) throw const FormatException('Reader closed');
        await _engine.setLogLevel(LogLevel.error);
        // Credentials never enter the document renderer or its resource loader.
        await _engine.setCustomHeaders({});
        await _engine.closePublication();
        final opened = await _engine.openPublication(file!.uri.toString());
        await _applyPreferences();
        return opened;
      });
      if (!mounted) return;
      _publication = publication;
      final restored = widget.reader.locator;
      Locator? initial;
      if (_epub && restored.documentLocator != null) {
        initial = Locator.fromJson(
          EbookLocator.decode(restored.documentLocator!).value,
        );
      } else if (_epub && restored.pageIndex > 0) {
        initial = Locator.fromJson(_manifest.positions[restored.pageIndex]);
      }
      _current = initial;
      _locations = _engine.onTextLocatorChanged.listen(_locationChanged);
      _errors = _engine.onErrorEvent.listen(
        (_) => _showError('Unable to read this ebook.'),
      );
      _surface = native.ReadiumReaderWidget(
        preloadPreviousPositionCount: 1,
        preloadNextPositionCount: 2,
        publication: publication,
        initialLocator: initial,
        shouldShowControls: _controls,
        goBackwardSemanticLabel: context.tr('Previous page'),
        goForwardSemanticLabel: context.tr('Next page'),
        toggleShowControlsSemanticLabel: context.tr('Reading controls'),
        onExternalLinkActivated: (_) {},
        fontFamilyDeclarations: ebookFontDeclarations,
        selectionActions: [
          SelectionAction(
            id: 'inkora-bookmark',
            title: context.tr('Add bookmark'),
          ),
          if (Theme.of(context).platform == TargetPlatform.android)
            SelectionAction(id: 'inkora-copy', title: context.tr('Copy')),
        ],
        allowedDefaultActions: const {DefaultSelectionAction.copy},
        onTextSelected: (_) => _controls.value = false,
        onSelectionAction: (event) {
          if (event.actionId == 'inkora-bookmark') {
            unawaited(
              _addBookmark(event.locator, selectedText: event.selectedText),
            );
          } else if (event.actionId == 'inkora-copy') {
            unawaited(
              _copySelection(
                event.selectedText ?? event.locator.text?.highlight ?? '',
              ),
            );
          }
        },
      );
      setState(() {});
    } catch (error) {
      // Closing the reader while it opens is not a failure.
      if (mounted) {
        DiagnosticLog.shared.warning(
          'reader',
          'ebook_open_failed',
          fields: {'book': _manifest.bookId},
          error: error,
        );
        setState(
          () => _message = 'Unable to open this ebook. Check the download and file permissions.',
        );
      }
    }
  }

  Widget _pdfSurface() => EbookPdfSurface(
    path: _pdfPath!,
    controller: _pdfController,
    initialPage: _position.value.$1 + 1,
    settings: widget.settings,
    bookmarks: _saved,
    onBookmark: (locator) => _addBookmark(Locator.fromJson(locator.value)!),
    onTextSelected: () => _controls.value = false,
    onPage: (page) => _locationChanged(pdfPageLocator(page)),
    onToggleControls: () => _controls.value = !_controls.value,
  );

  Future<void> _decorateBookmarks() async {
    if (!mounted || !_epub || !_bookmarkDecorationsReady) return;
    try {
      await _native(() async {
        if (!mounted) return;
        await _engine.applyDecorations('inkora-bookmarks', [
          for (var i = 0; i < _saved.length; i++)
            if (_saved[i].excerpt.isNotEmpty &&
                Locator.fromJson(_saved[i].value) != null)
              ReaderDecoration(
                id: 'bookmark-$i',
                locator: Locator.fromJson(_saved[i].value)!,
                style: const ReaderDecorationStyle(
                  style: DecorationStyle.underline,
                  tint: AppearancePalette.readerHighlight,
                ),
              ),
        ]);
      });
    } catch (_) {
      _showError('Unable to display bookmarks.');
    }
  }

  Future<void> _addBookmark(Locator locator, {String? selectedText}) async {
    try {
      final bookmark = await _selectedBookmark(locator, selectedText);
      await _clearSelection();
      await _mutateBookmarks(() => _bookmarks.add(bookmark), announce: true);
    } catch (_) {
      _showError('Unable to save bookmark.');
    }
  }

  Future<void> _clearSelection() => _native(() async {
    if (mounted && _epub) await clearEbookSelection();
  });

  Future<void> _copySelection(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    await _clearSelection();
  }

  Future<void> _mutateBookmarks(
    Future<List<EbookLocator>> Function() action, {
    bool announce = false,
  }) {
    final next = _bookmarkWrites.then((_) async {
      final before = _saved.length;
      final saved = await action();
      if (!mounted) return;
      _saved = saved;
      if (_epub) {
        await _decorateBookmarks();
      } else {
        setState(() => _surface = _pdfSurface());
      }
      if (announce && saved.length > before) _showError('Bookmark added');
    });
    _bookmarkWrites = next.catchError(
      (Object _) => _showError('Unable to save bookmark.'),
    );
    return _bookmarkWrites;
  }

  /// Runs inside [_native]: the shared engine may already serve the next book.
  Future<void> _applyPreferences() async {
    if (!mounted) return;
    if (_epub) {
      final prefs = epubPreferencesFor(widget.settings);
      if (_lastEPUBPreferences != prefs) {
        _pageNumbers.hide();
        _engine.setDefaultPreferences(prefs);
        await _engine.setEPUBPreferences(prefs);
        _lastEPUBPreferences = prefs;
        if (!mounted) return;
      }
      await _configurePresentation();
      _refreshPageNumbers();
    }
  }

  void _refreshPageNumbers() {
    final positions = _positionMap;
    if (!mounted || !_epub || positions == null || !_presentationReady) return;
    if (!widget.active ||
        _backgrounded ||
        !widget.settings.ebook.pageNumbers ||
        widget.settings.ebook.scroll ||
        ModalRoute.of(context)?.isCurrent != true) {
      _pageNumbers.hide();
      return;
    }
    _pageNumbers.refresh();
  }

  Future<void> _configurePresentation({bool force = false}) async {
    if (!mounted || !_epub) return;
    final value = (
      animations: widget.settings.pageAnimation && !_disableAnimations,
      separator:
          widget.settings.ebook.columnSeparator &&
          !widget.settings.ebook.scroll,
      imageEnhancement: _imageEnhancement,
      tapToTurnPages: widget.settings.ebook.tapToTurnPages,
      dividerColor: widget.settings.ebookInkColor.toARGB32(),
      paperTexture: widget.settings.paperTexture,
      pageNumbers: widget.settings.ebook.pageNumbers,
    );
    if (!force && _lastPresentation == value) return;
    try {
      if (await EbookPresentation.configure(
        animations: value.animations,
        separator: value.separator,
        imageEnhancement: value.imageEnhancement,
        tapToTurnPages: value.tapToTurnPages,
        dividerColor: value.dividerColor,
        paperTexture: value.paperTexture,
        pageNumbers: value.pageNumbers,
      )) {
        _lastPresentation = value;
      }
    } catch (_) {
      _showError('Unable to apply ebook settings.');
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    final enhancement = ImageEnhancementScope.levelOf(context);
    if (_disableAnimations != reduced || _imageEnhancement != enhancement) {
      _disableAnimations = reduced;
      _imageEnhancement = enhancement;
      if (_publication != null) unawaited(_configurePresentation());
    }
  }

  @override
  void didUpdateWidget(EbookReaderScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      if (_epub) unawaited(EbookPresentation.setReaderActive(widget.active));
      if (widget.active) {
        _refreshPageNumbers();
      } else {
        _pageNumbers.hide();
      }
    }
    if (oldWidget.gestureZones.showSystemBars !=
        widget.gestureZones.showSystemBars) {
      _chromeChanged();
    }
    if (oldWidget.settings != widget.settings && !_epub && _pdfPath != null) {
      setState(() => _surface = _pdfSurface());
    }
    if (oldWidget.settings != widget.settings && _publication != null) {
      _preferences = _preferences
          .then((_) => _native(_applyPreferences))
          .catchError(
            (Object _) => _showError('Unable to apply ebook settings.'),
          );
    }
  }

  void _locationChanged(Locator locator) {
    if (!mounted ||
        _backgrounded ||
        !widget.active ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (!_presentationReady) {
      _presentationReady = true;
      unawaited(_configurePresentation(force: true));
    }
    if (_epub && !_bookmarkDecorationsReady) {
      _bookmarkDecorationsReady = true;
      unawaited(_decorateBookmarks());
    }
    try {
      _current = locator;
      final raw = locatorJson(locator);
      int page;
      String? exact;
      double fraction = 0;
      if (_epub) {
        final (index, mapped) = _positionMap!.map(EbookLocator(raw));
        page = index;
        fraction = mapped.progression;
        exact = mapped.encode();
      } else {
        page = ((locator.locations?.position ?? 1) - 1).clamp(
          0,
          _manifest.pages.length - 1,
        );
      }
      final position = (page, fraction);
      _position.value = position;
      _refreshPageNumbers();
      final next = ReaderLocator(page, fraction, exact);
      final pending = _progressWriter.pending?.locator;
      if (pending?.pageIndex == page &&
          pending?.fraction == fraction &&
          pending?.documentLocator == exact) {
        return;
      }
      _lastLocator = next;
      if (_hold.active) return;
      _progressWriter.schedule((locator: next, rewind: false));
    } catch (_) {
      _showError('Unable to save reading position.');
    }
  }

  void _flush() => _progressWriter.flush();

  void _showError(String message) {
    if (mounted) notifyInk(context, message);
  }

  Future<void> _jump(Locator locator) async {
    try {
      _flush();
      _rewind = true;
      if (_epub) {
        await EbookPresentation.cancelTurn();
        if (!await _engine.goToLocator(locator)) _rewind = false;
      } else if (_pdfController.isReady) {
        final page = (locator.locations?.position ?? 1).clamp(
          1,
          _manifest.pages.length,
        );
        final bookmark = EbookLocator(locatorJson(locator));
        final rect = bookmark.pdfRectangle;
        if (rect == null) {
          await _pdfController.goToPage(
            pageNumber: page,
            duration: Duration.zero,
          );
        } else {
          final zoom = _pdfController.currentZoom;
          // Set the engine's page hint, then restore scale before the next frame.
          await _pdfController.goToPage(
            pageNumber: page,
            duration: Duration.zero,
          );
          final target = _pdfController.calcRectForRectInsidePage(
            pageNumber: page,
            rect: PdfRect(rect[0], rect[1], rect[2], rect[3]),
          );
          // goToPage fits the page; the text jump restores the captured zoom.
          await _pdfController.goToPosition(
            documentOffset: Offset(
              target.left - 24 / zoom,
              target.top - 48 / zoom,
            ),
            zoom: zoom,
          );
        }
      }
    } catch (_) {
      _rewind = false;
      _showError('Unable to navigate to this position.');
    }
  }

  Future<void> _toc() async {
    final entries = await ebookTocEntries(_publication, _pdfController);
    if (!mounted) return;
    await showEbookTocSheet(context, entries, (locator) => _jump(locator));
  }

  Future<void> _bookmarkList() => showEbookBookmarksSheet(
    context,
    bookmarks: () => _saved,
    canAdd: () => _current != null,
    onAdd: () => _addBookmark(_current!),
    onOpen: (bookmark) async {
      final locator = Locator.fromJson(bookmark.value);
      if (mounted && locator != null) await _jump(locator);
    },
    onRemove: (bookmark) => _mutateBookmarks(() => _bookmarks.remove(bookmark)),
  );

  Future<List<TextSearchResult>> _searchBook(
    String query,
    CancellationSignal cancellation,
  ) async {
    if (_epub) return _engine.searchInPublication(query);
    if (!_pdfController.isReady) return [];
    final results = <TextSearchResult>[];
    for (final page in _pdfController.document.pages) {
      if (cancellation.isCancelled) break;
      final text = await page.loadText();
      if (cancellation.isCancelled || !mounted) break;
      if (text == null) continue;
      final snippet = await ebookSearchSnippet(text.fullText, query);
      if (cancellation.isCancelled || !mounted) break;
      if (snippet == null) continue;
      results.add(
        TextSearchResult(
          chapterTitle: context.tr('Page {0}', [page.pageNumber]),
          locator: pdfPageLocator(page.pageNumber, highlight: snippet),
        ),
      );
      if (results.length >= 200) break;
    }
    return results;
  }

  Future<void> _turn(int delta) async {
    try {
      if (_epub) {
        final handled = await EbookPresentation.turn(
          delta,
          animated: widget.settings.pageAnimation && !_disableAnimations,
        );
        if (!handled) {
          await (delta < 0 ? _engine.goBackward() : _engine.goForward());
        }
      } else if (_pdfController.isReady) {
        await _pdfController.goToPage(
          duration: widget.settings.pageAnimation && !_disableAnimations
              ? const Duration(milliseconds: 220)
              : Duration.zero,
          pageNumber: (_position.value.$1 + delta + 1).clamp(
            1,
            _manifest.pages.length,
          ),
        );
      }
    } catch (_) {
      _showError('Unable to navigate to this position.');
    }
  }

  Future<void> _seek(int index) async {
    final locator = _epub
        ? Locator.fromJson(_manifest.positions[index])
        : pdfPageLocator(index + 1);
    if (locator == null) {
      _showError('Unable to navigate to this position.');
      return;
    }
    await _jump(locator);
  }

  Future<void> _search() async {
    final locator = await showInkSheet<Locator>(
      context: context,
      child: EbookSearchSheet(search: _searchBook),
    );
    if (locator != null && mounted) await _jump(locator);
  }

  Future<void> _progress() => _hold.show(
    context,
    reader: widget.reader,
    current: () => _lastLocator ?? widget.reader.locator,
    reopen: () => ref.invalidate(openReaderProvider(_manifest.bookId)),
  );

  Future<void> _settings() async {
    await showInkSheet<void>(
      context: context,
      child: ReaderSettingsSheet(
        store: widget.repository.store,
        manifest: _manifest,
        modal: true,
        showTitle: false,
        showScope: false,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Native view/keyboard focus changes can make a visible reader inactive.
    // Only an actually hidden/paused app stops accepting location events.
    _backgrounded =
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
    // The progress writer flushes itself when the app is not resumed.
    if (state != AppLifecycleState.resumed) {
      if (_backgrounded) _pageNumbers.hide();
    } else if (ModalRoute.of(context)?.isCurrent == true) {
      _chromeChanged(reclaim: true);
      _refreshPageNumbers();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressWriter.dispose();
    unawaited(_locations?.cancel());
    unawaited(_errors?.cancel());
    _download.cancel();
    _controls.dispose();
    _position.dispose();
    _pageNumbers.dispose();
    if (_epub) unawaited(_native(_engine.closePublication));
    final ownSystemUi = _ownSystemUi;
    if (ownSystemUi != null) unawaited(ReaderSystemUi.release(ownSystemUi));
    super.dispose();
  }

  String? _positionSubtitle(AppStrings strings, int index) =>
      ebookPositionSubtitle(
        strings,
        _manifest,
        epub: _epub,
        index: index,
        chapter: _current?.title,
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: _controls,
    // System Back leaves the reader only while its overlay is shown; with the
    // overlay hidden it reveals it first, so a stray swipe never exits.
    builder: (context, visible, scaffold) => PopScope(
      canPop: visible || _surface == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _controls.value = true;
      },
      child: scaffold!,
    ),
    child: _scaffold(context),
  );

  Widget _scaffold(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    body: Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: ReaderGestureGuard(
            zones: widget.gestureZones,
            child:
                (_surface == null
                    ? null
                    : _epub
                    ? EbookPaperBackground(
                        color: widget.settings.ebookPaperColor,
                        enabled: widget.settings.paperTexture,
                        child: EbookPageFrame(
                          settings: widget.settings.ebook,
                          paper: widget.settings.ebookPaperColor,
                          numbers: _pageNumbers,
                          curlVisible: _pageNumbers.curlVisible,
                          onNativeInsets: EbookPresentation.supported
                              ? (pixels) => unawaited(
                                  EbookPresentation.setPageInsets(pixels),
                                )
                              : null,
                          onGeometryChanged: () {
                            _pageNumbers.hide();
                            _refreshPageNumbers();
                          },
                          child: _surface!,
                        ),
                      )
                    : _surface) ??
                (_message == null
                    ? ReaderLoadingView(
                        message: 'Preparing ebook for offline reading…',
                        actionLabel: 'Downloads',
                        onAction: () => context.push('/downloads'),
                      )
                    : ReaderErrorView(
                        message: _message!,
                        actionLabel: 'Back',
                        onAction: () => context.pop(),
                      )),
          ),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _controls,
          builder: (context, visible, _) => visible || _surface == null
              ? Align(
                  alignment: Alignment.topCenter,
                  child: EbookTopBar(
                    manifest: _manifest,
                    position: _surface == null ? null : _position,
                    subtitle: _positionSubtitle,
                    onSeries: widget.onSeries,
                  ),
                )
              : const SizedBox.shrink(),
        ),
        ValueListenableBuilder<bool>(
          valueListenable: _controls,
          builder: (context, visible, _) => !visible || _surface == null
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.bottomCenter,
                  child: EbookControlsPanel(
                    manifest: _manifest,
                    epub: _epub,
                    position: _position,
                    chapter: () => _current?.title,
                    onTurn: _turn,
                    onSeek: _seek,
                    onContents: _toc,
                    onBookmarks: _bookmarkList,
                    onSettings: _settings,
                    onSearch: _search,
                    onProgress: () => unawaited(_progress()),
                  ),
                ),
        ),
      ],
    ),
  );
}

// Keep worker captures separate from reader state, services and platform views.
Future<EbookLocator> _selectedBookmark(Locator locator, String? selectedText) =>
    Isolate.run(
      () => EbookLocator.bookmark(
        locatorJson(locator),
        selectedText: selectedText,
      ),
    );
